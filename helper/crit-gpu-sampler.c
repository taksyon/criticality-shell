// helper/crit-gpu-sampler.c
// SPDX-License-Identifier: GPL-3.0-only
//
// crit-gpu-sampler: the performance page's privileged view of an Intel GPU.
//
// Linux keeps the xe driver's own counters (how long each engine class was
// busy) and RAPL's energy counters behind CAP_PERFMON, so the shell can't
// read them. This small program can, when it is installed with that one
// capability (the NixOS module does: nix/nixos-module.nix). The shell runs
// it only while the performance page is open; it prints one JSON line per
// interval and goes when the shell closes its pipe or dies.
//
//   crit-gpu-sampler [interval-ms]        (default 2000, at least 500)
//
//   {"cards":[{"card":"0000:00:02.0","busy":12.5,"render":12.5,"copy":0,
//              "video":3.1,"enhance":-1,"compute":0,"mhz":450}],
//    "pkg":4.82,"cores":1.10,"ram":0.40}
//
// Engine figures are percent busy, the busiest instance of each class
// (-1: no such engine); `busy` is the busiest class. They are a glance, not
// an average: see below. `mhz` is the render GT's actual clock (0 while it
// sleeps). Power is in watts over the interval, -1 where the counter isn't
// there. There is no GPU power counter on these chips: package less cores
// less memory is the rest of the chip, the GPU with the uncore, and the
// shell labels it so.
//
// An open engine counter holds its GT awake (the driver takes forcewake
// for it), so they are never left open. Each interval, a GT that is asleep
// (clock 0, in RC6) has its engines reported idle without being touched;
// an awake one has its counters opened for a BURST_MS glance and closed
// again. The page's load dial reads the GT's idle time instead (sysfs, no
// privilege): this program adds the breakdown by engine and the power.
// RAPL's energy counters stay open: they don't touch the GPU.
//
// It takes no paths and no input beyond the interval, opens only the fixed
// sysfs files and perf events below, and holds nothing else of root's. A
// card that is runtime-suspended is left alone.

#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <linux/perf_event.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define MAX_CARDS 4
#define MAX_ENGINES 64
#define MAX_GTS 4
#define CLASSES 5
#define BURST_MS 100

static const char *const classNames[CLASSES] = {"render", "copy", "video", "enhance", "compute"};
// sysfs engine directory names, by DRM_XE_ENGINE_CLASS_* number
static const char *const classDirs[CLASSES] = {"rcs", "bcs", "vcs", "vecs", "ccs"};

struct engine {
    int cls;
    int gt; // index into card.gts
    uint64_t config;
    int activeFd, totalFd; // open only during a glance
};

struct card {
    char pci[32];
    int type, cpu;
    uint64_t activeId, totalId;
    // each GT's act_freq: 0 while it sleeps
    char freqPath[MAX_GTS][1024];
    int render; // the GT with the render engine, for `mhz`
    int nGts;
    struct engine engines[MAX_ENGINES];
    int nEngines;
};

struct energy {
    int fd;
    double scale;
    uint64_t last;
};

static struct card cards[MAX_CARDS];
static int nCards;
static struct energy pkg = {-1, 0, 0}, cores = {-1, 0, 0}, ram = {-1, 0, 0};

static int readText(const char *path, char *buf, size_t size)
{
    FILE *f = fopen(path, "re");
    if (!f)
        return -1;
    size_t n = fread(buf, 1, size - 1, f);
    fclose(f);
    buf[n] = 0;
    while (n && (buf[n - 1] == '\n' || buf[n - 1] == ' '))
        buf[--n] = 0;
    return 0;
}

// "event=0x02" in a PMU's events/ directory: the number after '='
static int eventId(const char *pmuDir, const char *name, uint64_t *id)
{
    char path[512], buf[64];
    snprintf(path, sizeof path, "%s/events/%s", pmuDir, name);
    if (readText(path, buf, sizeof buf))
        return -1;
    const char *eq = strchr(buf, '=');
    if (!eq)
        return -1;
    *id = strtoull(eq + 1, NULL, 0);
    return 0;
}

static int pmuInt(const char *pmuDir, const char *file)
{
    char path[512], buf[64];
    snprintf(path, sizeof path, "%s/%s", pmuDir, file);
    if (readText(path, buf, sizeof buf))
        return -1;
    return atoi(buf); // cpumask "0" or "0-3": the first CPU
}

static int perfOpen(int type, uint64_t config, int cpu)
{
    struct perf_event_attr a;
    memset(&a, 0, sizeof a);
    a.type = type;
    a.size = sizeof a;
    a.config = config;
    return (int)syscall(SYS_perf_event_open, &a, -1, cpu, -1, PERF_FLAG_FD_CLOEXEC);
}

static uint64_t readCount(int fd)
{
    uint64_t v = 0;
    if (fd < 0 || read(fd, &v, sizeof v) != sizeof v)
        return 0;
    return v;
}

// One xe card: every engine of every class on every GT, as far as the
// driver will open them (fused-off instances just fail to open).
static void addXeCard(const char *pmuName)
{
    if (nCards >= MAX_CARDS)
        return;
    char pmuDir[300];
    snprintf(pmuDir, sizeof pmuDir, "/sys/bus/event_source/devices/%s", pmuName);

    // xe_0000_00_02.0 -> 0000:00:02.0
    struct card *c = &cards[nCards];
    memset(c, 0, sizeof *c);
    snprintf(c->pci, sizeof c->pci, "%s", pmuName + 3);
    for (int i = 0, seen = 0; c->pci[i] && seen < 2; i++)
        if (c->pci[i] == '_') {
            c->pci[i] = ':';
            seen++;
        }

    // a card asleep now stays asleep: opening a counter would wake it
    char path[512], buf[64];
    snprintf(path, sizeof path, "/sys/bus/pci/devices/%s/power/runtime_status", c->pci);
    if (!readText(path, buf, sizeof buf) && strncmp(buf, "suspend", 7) == 0)
        return;

    c->type = pmuInt(pmuDir, "type");
    c->cpu = pmuInt(pmuDir, "cpumask");
    c->render = -1;
    if (c->type < 0 || c->cpu < 0 || eventId(pmuDir, "engine-active-ticks", &c->activeId) || eventId(pmuDir, "engine-total-ticks", &c->totalId))
        return;

    char devDir[256];
    snprintf(devDir, sizeof devDir, "/sys/bus/pci/devices/%s", c->pci);
    DIR *dev = opendir(devDir);
    if (!dev)
        return;
    struct dirent *tile;
    while ((tile = readdir(dev))) {
        if (strncmp(tile->d_name, "tile", 4) != 0)
            continue;
        char tileDir[512];
        snprintf(tileDir, sizeof tileDir, "%s/%s", devDir, tile->d_name);
        DIR *td = opendir(tileDir);
        if (!td)
            continue;
        struct dirent *gtd;
        while ((gtd = readdir(td))) {
            if (strncmp(gtd->d_name, "gt", 2) != 0)
                continue;
            if (c->nGts >= MAX_GTS)
                continue;
            const uint64_t gt = strtoull(gtd->d_name + 2, NULL, 10);
            const int g = c->nGts++;
            snprintf(c->freqPath[g], sizeof c->freqPath[g], "%s/%s/freq0/act_freq", tileDir, gtd->d_name);
            for (int cls = 0; cls < CLASSES; cls++) {
                char eng[1024];
                snprintf(eng, sizeof eng, "%s/%s/engines/%s", tileDir, gtd->d_name, classDirs[cls]);
                if (access(eng, F_OK))
                    continue;
                if (cls == 0 && c->render < 0)
                    c->render = g;
                // which instances there are: the driver opens only those
                // (this once, at start, wakes the GT for a moment)
                for (uint64_t inst = 0; inst < 16 && c->nEngines < MAX_ENGINES; inst++) {
                    const uint64_t cfg = (gt << 60) | ((uint64_t)cls << 20) | (inst << 12);
                    const int a = perfOpen(c->type, cfg | c->activeId, c->cpu);
                    if (a < 0)
                        continue;
                    close(a);
                    c->engines[c->nEngines++] = (struct engine){cls, g, cfg, -1, -1};
                }
            }
        }
        closedir(td);
    }
    closedir(dev);
    if (c->nEngines)
        nCards++;
}

static void openEnergy(struct energy *e, const char *name)
{
    const char *dir = "/sys/bus/event_source/devices/power";
    uint64_t id;
    char path[512], buf[64];
    if (eventId(dir, name, &id))
        return;
    snprintf(path, sizeof path, "%s/events/%s.scale", dir, name);
    if (readText(path, buf, sizeof buf))
        return;
    e->scale = strtod(buf, NULL);
    e->fd = perfOpen(pmuInt(dir, "type"), id, pmuInt(dir, "cpumask"));
    e->last = readCount(e->fd);
}

static double watts(struct energy *e, double seconds)
{
    if (e->fd < 0 || seconds <= 0)
        return -1;
    const uint64_t now = readCount(e->fd);
    const double w = (double)(now - e->last) * e->scale / seconds;
    e->last = now;
    return w;
}

static void sleepMs(int ms)
{
    if (ms <= 0)
        return;
    const struct timespec ts = {ms / 1000, (ms % 1000) * 1000000L};
    nanosleep(&ts, NULL);
}

static int cardSuspended(const struct card *c)
{
    char path[512], buf[64];
    snprintf(path, sizeof path, "/sys/bus/pci/devices/%.31s/power/runtime_status", c->pci);
    return !readText(path, buf, sizeof buf) && strncmp(buf, "suspend", 7) == 0;
}

static double nowSeconds(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

int main(int argc, char **argv)
{
    // goes with the shell
    prctl(PR_SET_PDEATHSIG, SIGTERM);
    if (getppid() == 1)
        return 0;

    int interval = argc > 1 ? atoi(argv[1]) : 2000;
    // no faster: RAPL read quickly is a side channel (PLATYPUS)
    if (interval < 500)
        interval = 500;

    DIR *pmus = opendir("/sys/bus/event_source/devices");
    if (pmus) {
        struct dirent *d;
        while ((d = readdir(pmus)))
            if (strncmp(d->d_name, "xe_", 3) == 0)
                addXeCard(d->d_name);
        closedir(pmus);
    }
    openEnergy(&pkg, "energy-pkg");
    openEnergy(&cores, "energy-cores");
    openEnergy(&ram, "energy-ram");

    if (!nCards && pkg.fd < 0) {
        // nothing to read: no xe card, or no CAP_PERFMON
        fprintf(stderr, "crit-gpu-sampler: no counters (%s)\n", strerror(errno));
        return 1;
    }

    double last = nowSeconds();
    // the first line soon, so the page has a reading by its next sample;
    // the rest one interval apart
    int wait = 250;
    for (;;) {
        sleepMs(wait - BURST_MS);
        wait = interval;

        // each GT's clock first: an asleep GT's engines are idle, and are
        // left asleep; an awake one's counters open for the glance
        int mhz[MAX_CARDS][MAX_GTS];
        int glancing = 0;
        for (int i = 0; i < nCards; i++) {
            struct card *c = &cards[i];
            const int asleep = cardSuspended(c);
            for (int g = 0; g < c->nGts; g++) {
                char buf[32] = "0";
                if (!asleep)
                    readText(c->freqPath[g], buf, sizeof buf);
                mhz[i][g] = atoi(buf);
            }
            for (int e = 0; e < c->nEngines; e++) {
                struct engine *n = &c->engines[e];
                if (mhz[i][n->gt] <= 0)
                    continue;
                n->activeFd = perfOpen(c->type, n->config | c->activeId, c->cpu);
                n->totalFd = n->activeFd < 0 ? -1 : perfOpen(c->type, n->config | c->totalId, c->cpu);
                glancing = 1;
            }
        }
        sleepMs(glancing ? BURST_MS : 0);

        const double t = nowSeconds();
        const double span = t - last;
        last = t;

        printf("{\"cards\":[");
        for (int i = 0; i < nCards; i++) {
            struct card *c = &cards[i];
            double share[CLASSES];
            for (int k = 0; k < CLASSES; k++)
                share[k] = -1;
            for (int e = 0; e < c->nEngines; e++) {
                struct engine *n = &c->engines[e];
                double p = 0; // asleep: idle
                if (n->activeFd >= 0 && n->totalFd >= 0) {
                    // counted from when they opened
                    const uint64_t a = readCount(n->activeFd), tt = readCount(n->totalFd);
                    p = tt ? 100.0 * (double)a / (double)tt : 0;
                    p = p < 0 ? 0 : p > 100 ? 100 : p;
                }
                if (n->activeFd >= 0)
                    close(n->activeFd);
                if (n->totalFd >= 0)
                    close(n->totalFd);
                n->activeFd = n->totalFd = -1;
                if (p > share[n->cls])
                    share[n->cls] = p;
            }
            double busy = -1;
            for (int k = 0; k < CLASSES; k++)
                if (share[k] > busy)
                    busy = share[k];
            printf("%s{\"card\":\"%s\",\"busy\":%.1f", i ? "," : "", c->pci, busy);
            for (int k = 0; k < CLASSES; k++)
                printf(",\"%s\":%.1f", classNames[k], share[k]);
            printf(",\"mhz\":%d}", c->render >= 0 ? mhz[i][c->render] : 0);
        }
        printf("],\"pkg\":%.2f,\"cores\":%.2f,\"ram\":%.2f}\n", watts(&pkg, span), watts(&cores, span), watts(&ram, span));
        if (fflush(stdout) == EOF)
            return 0; // the shell has gone
    }
}
