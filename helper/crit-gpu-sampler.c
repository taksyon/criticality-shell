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
// Engine figures are percent busy over the interval, the busiest instance
// of each class's share (-1: no such engine). `busy` is the busiest class.
// `mhz` is the render GT's actual clock (0 while it sleeps). Power is in
// watts over the interval, -1 where the counter isn't there. There is no
// GPU power counter on these chips: package less cores less memory is the
// rest of the chip, the GPU with the uncore, and the shell labels it so.
//
// It takes no paths and no input beyond the interval, opens only the fixed
// sysfs files and perf events below, and holds nothing else of root's.
// Note that an open engine counter holds the GPU awake (the driver takes a
// runtime-PM and forcewake reference for it), which is why the shell runs
// this only while the page is shown, and why a card that is asleep when it
// starts is left alone.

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
#define CLASSES 5

static const char *const classNames[CLASSES] = {"render", "copy", "video", "enhance", "compute"};
// sysfs engine directory names, by DRM_XE_ENGINE_CLASS_* number
static const char *const classDirs[CLASSES] = {"rcs", "bcs", "vcs", "vecs", "ccs"};

struct engine {
    int cls;
    int activeFd, totalFd;
    uint64_t active, total;
};

struct card {
    char pci[32];
    char freqPath[1024];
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

    const int type = pmuInt(pmuDir, "type");
    const int cpu = pmuInt(pmuDir, "cpumask");
    uint64_t activeId, totalId;
    if (type < 0 || cpu < 0 || eventId(pmuDir, "engine-active-ticks", &activeId) || eventId(pmuDir, "engine-total-ticks", &totalId))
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
            const uint64_t gt = strtoull(gtd->d_name + 2, NULL, 10);
            for (int cls = 0; cls < CLASSES; cls++) {
                char eng[1024];
                snprintf(eng, sizeof eng, "%s/%s/engines/%s", tileDir, gtd->d_name, classDirs[cls]);
                if (access(eng, F_OK))
                    continue;
                if (cls == 0 && !c->freqPath[0])
                    snprintf(c->freqPath, sizeof c->freqPath, "%s/%s/freq0/act_freq", tileDir, gtd->d_name);
                for (uint64_t inst = 0; inst < 16 && c->nEngines < MAX_ENGINES; inst++) {
                    const uint64_t cfg = (gt << 60) | ((uint64_t)cls << 20) | (inst << 12);
                    const int a = perfOpen(type, cfg | activeId, cpu);
                    if (a < 0)
                        continue;
                    const int t = perfOpen(type, cfg | totalId, cpu);
                    if (t < 0) {
                        close(a);
                        continue;
                    }
                    c->engines[c->nEngines++] = (struct engine){cls, a, t, readCount(a), readCount(t)};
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
        const struct timespec ts = {wait / 1000, (wait % 1000) * 1000000L};
        nanosleep(&ts, NULL);
        wait = interval;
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
                struct engine *g = &c->engines[e];
                const uint64_t a = readCount(g->activeFd), tt = readCount(g->totalFd);
                const uint64_t da = a - g->active, dt = tt - g->total;
                g->active = a;
                g->total = tt;
                double p = dt ? 100.0 * (double)da / (double)dt : 0;
                p = p < 0 ? 0 : p > 100 ? 100 : p;
                if (p > share[g->cls])
                    share[g->cls] = p;
            }
            double busy = -1;
            for (int k = 0; k < CLASSES; k++)
                if (share[k] > busy)
                    busy = share[k];
            char mhz[32] = "0";
            if (c->freqPath[0])
                readText(c->freqPath, mhz, sizeof mhz);
            printf("%s{\"card\":\"%s\",\"busy\":%.1f", i ? "," : "", c->pci, busy);
            for (int k = 0; k < CLASSES; k++)
                printf(",\"%s\":%.1f", classNames[k], share[k]);
            printf(",\"mhz\":%d}", atoi(mhz));
        }
        printf("],\"pkg\":%.2f,\"cores\":%.2f,\"ram\":%.2f}\n", watts(&pkg, span), watts(&cores, span), watts(&ram, span));
        if (fflush(stdout) == EOF)
            return 0; // the shell has gone
    }
}
