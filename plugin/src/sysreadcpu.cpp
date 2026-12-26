// plugin/src/sysreadcpu.cpp
// SPDX-License-Identifier: GPL-3.0-only
// The parameter display's CPU and memory readings (sysreader.h).
#include "sysreader.h"

#include <QDir>
#include <QFile>

#include <unistd.h>

#include <algorithm>
#include <cmath>

namespace sysread {

static const QString Wait = QStringLiteral("…");
static const QString Degrees = QStringLiteral("°C");
static const QString Cpus = QStringLiteral("/sys/devices/system/cpu/");

void Reader::cpu()
{
    Group over{.title = QStringLiteral("CPU"), .unit = QStringLiteral("%"), .top = 100};
    Group load{.key = QStringLiteral("load"), .title = QStringLiteral("LOAD"), .unit = QStringLiteral("%"), .top = 100};
    Group work{.key = QStringLiteral("work"), .title = QStringLiteral("SCHEDULER"), .unit = QStringLiteral("/s")};

    // ---- /proc/stat: where each processor's time went
    enum { User, Nice, System, Idle, Wio, Irq, Soft, Steal, Guest, GuestNice };
    QHash<int, double> busy;
    QList<int> cores;
    QHash<int, std::array<quint64, 10>> ticks;
    const QByteArray stat = slurp(path(QStringLiteral("/proc/stat")));
    for (const QByteArray &line : stat.split('\n')) {
        const QList<QByteArray> f = line.simplified().split(' ');
        if (f.size() < 2)
            continue;
        if (line.startsWith("cpu")) {
            const int core = f[0].size() == 3 ? -1 : f[0].mid(3).toInt();
            std::array<quint64, 10> now{};
            for (int i = 0; i < 10 && i + 1 < f.size(); ++i)
                now[size_t(i)] = f[i + 1].toULongLong();
            ticks.insert(core, now);
            if (core >= 0)
                cores.append(core);
            const auto was = m_ticks.constFind(core);
            if (was == m_ticks.constEnd())
                continue;
            // (the idle and I/O wait counts can step back a little; a guest's
            // time is in the user time too)
            double d[10], total = 0;
            for (int i = 0; i < 10; ++i)
                d[i] = now[size_t(i)] >= (*was)[size_t(i)] ? double(now[size_t(i)] - (*was)[size_t(i)]) : 0;
            d[User] = std::max(0.0, d[User] - d[Guest]);
            d[Nice] = std::max(0.0, d[Nice] - d[GuestNice]);
            for (double x : d)
                total += x;
            if (total <= 0)
                continue;
            const double share = 100 * (total - d[Idle] - d[Wio]) / total;
            busy.insert(core, share);
            if (core >= 0) {
                point(QStringLiteral("cpu.core.%1").arg(core), share);
                continue;
            }
            point(QStringLiteral("cpu.load"), share);
            point(QStringLiteral("cpu.system"), 100 * (d[System] + d[Irq] + d[Soft]) / total);
            point(QStringLiteral("cpu.wait"), 100 * d[Wio] / total);
            const struct {
                const char *key, *label;
                double v;
            } parts[] = {{"user", "PROGRAMS", d[User]}, {"nice", "LOW PRIORITY", d[Nice]}, {"system", "KERNEL", d[System]},
                         {"wio", "WAITING FOR I/O", d[Wio]}, {"irq", "INTERRUPTS", d[Irq]}, {"soft", "SOFT INTERRUPTS", d[Soft]},
                         {"steal", "TAKEN BY THE HOST", d[Steal]}, {"guest", "VIRTUAL MACHINES", d[Guest] + d[GuestNice]}};
            load.rows.append(Row{QStringLiteral("busy"), QStringLiteral("BUSY"), say(share, load.unit), 0, share / 100, {}});
            for (const auto &p : parts)
                load.rows.append(Row{QLatin1String(p.key), QLatin1String(p.label), say(100 * p.v / total, load.unit), 0, p.v / total, {}});
        } else if (f[0] == "intr") {
            work.add(QStringLiteral("intr"), QStringLiteral("INTERRUPTS"), rate(QStringLiteral("cpu.intr"), f[1].toULongLong(), work.unit));
        } else if (f[0] == "ctxt") {
            work.add(QStringLiteral("ctxt"), QStringLiteral("CONTEXT SWITCHES"), rate(QStringLiteral("cpu.ctxt"), f[1].toULongLong(), work.unit));
        } else if (f[0] == "softirq") {
            work.add(QStringLiteral("softirq"), QStringLiteral("SOFT INTERRUPTS"), rate(QStringLiteral("cpu.softirq"), f[1].toULongLong(), work.unit));
        } else if (f[0] == "processes") {
            work.add(QStringLiteral("forks"), QStringLiteral("PROCESSES STARTED"), rate(QStringLiteral("cpu.forks"), f[1].toULongLong(), work.unit));
        } else if (f[0] == "procs_running") {
            work.add(QStringLiteral("running"), QStringLiteral("RUNNING NOW"), QString::fromLatin1(f[1]));
        } else if (f[0] == "procs_blocked") {
            work.add(QStringLiteral("blocked"), QStringLiteral("BLOCKED ON I/O"), QString::fromLatin1(f[1]));
        }
    }
    m_ticks = ticks;
    const QString online = word(path(Cpus + QStringLiteral("online"))), present = word(path(Cpus + QStringLiteral("present")));
    if (!cores.isEmpty())
        load.tag = cores.size() == 1 ? QStringLiteral("1 PROCESSOR") : QStringLiteral("%1 PROCESSORS").arg(cores.size());
    if (cores.isEmpty())
        load.note = QStringLiteral("The kernel gives no processor counters here");
    else if (load.rows.isEmpty())
        load.add(QStringLiteral("busy"), QStringLiteral("BUSY"), Wait);
    load.traces = {{QStringLiteral("cpu.load"), QStringLiteral("busy")}, {QStringLiteral("cpu.system"), QStringLiteral("kernel")}, {QStringLiteral("cpu.wait"), QStringLiteral("I/O wait")}};
    work.traces = {{QStringLiteral("cpu.ctxt"), QStringLiteral("context switches")}, {QStringLiteral("cpu.intr"), QStringLiteral("interrupts")}};

    const QList<QByteArray> avg = slurp(path(QStringLiteral("/proc/loadavg"))).simplified().split(' ');
    if (avg.size() >= 4) {
        const QString three = QString::fromLatin1(avg[0] + " / " + avg[1] + " / " + avg[2]);
        work.add(QStringLiteral("avg"), QStringLiteral("LOAD 1, 5, 15 MIN"), three, !cores.isEmpty() && avg[0].toDouble() > 2.0 * cores.size() ? 1 : 0);
        work.add(QStringLiteral("threads"), QStringLiteral("THREADS"), QString::fromLatin1(avg[3].mid(avg[3].indexOf('/') + 1)));
        over.add(QStringLiteral("avg"), QStringLiteral("LOAD 1, 5, 15 MIN"), three);
    }
    const double up = slurp(path(QStringLiteral("/proc/uptime"))).split(' ').first().toDouble();
    if (up > 0)
        work.add(QStringLiteral("up"), QStringLiteral("UP FOR"), sayTime(up));

    // ---- clocks
    double sum = 0, fastest = 0;
    int clocks = 0;
    for (int c : std::as_const(cores)) {
        bool ok = false;
        const double mhz = number(path(Cpus + QStringLiteral("cpu%1/cpufreq/scaling_cur_freq").arg(c)), &ok) / 1000;
        if (!ok)
            continue;
        point(QStringLiteral("cpu.mhz.%1").arg(c), mhz);
        sum += mhz;
        fastest = std::max(fastest, mhz);
        ++clocks;
    }
    if (clocks > 0)
        point(QStringLiteral("cpu.mhz"), sum / clocks);

    // ---- temperatures: the processor's own sensors
    Group heat{.key = QStringLiteral("heat"), .title = QStringLiteral("TEMPERATURE"), .unit = Degrees, .top = 100};
    double hottest = qQNaN(), limit = 0;
    for (const Chip &chip : chips()) {
        static const QStringList known{QStringLiteral("coretemp"), QStringLiteral("k10temp"), QStringLiteral("zenpower"), QStringLiteral("cpu_thermal"), QStringLiteral("soc_thermal")};
        if (!known.contains(chip.name))
            continue;
        heat.tag = chip.name.toUpper();
        for (const Sensor &s : sense(chip)) {
            if (s.unit != Degrees || s.label.startsWith(QLatin1String("Core ")))
                continue;
            const double mark = s.crit > 0 ? s.crit : s.max;
            const int level = s.alarm || (mark > 0 && s.value >= mark) ? 2 : mark > 0 && s.value >= mark - 5 ? 1 : 0;
            const QString key = QStringLiteral("cpu.temp.") + chip.key + QLatin1Char('.') + s.key;
            point(key, s.value);
            heat.traces.append({key, s.label});
            heat.rows.append(Row{key, s.label.toUpper(), say(s.value, s.unit), level, mark > 0 ? std::clamp(s.value / mark, 0.0, 1.0) : -1, {}});
            if (mark > 0)
                heat.add(key + QStringLiteral(".crit"), QStringLiteral("ITS LIMIT"), say(mark, s.unit));
            if (std::isnan(hottest) || s.value > hottest) {
                hottest = s.value;
                limit = mark;
            }
        }
    }
    if (!std::isnan(hottest))
        point(QStringLiteral("cpu.temp"), hottest);
    if (heat.rows.isEmpty())
        heat.note = QStringLiteral("No processor temperature sensor on this machine");

    Group stall = pressure(QStringLiteral("cpu"));

    // ---- the plate on the overview
    over.tag = load.tag;
    over.note = load.note;
    over.traces = load.traces;
    if (!load.rows.isEmpty())
        over.rows.prepend(load.rows.first());
    if (clocks > 0)
        over.add(QStringLiteral("mhz"), QStringLiteral("CLOCK, MEAN"), say(sum / clocks, QStringLiteral("MHz")));
    if (!std::isnan(hottest))
        over.add(QStringLiteral("temp"), QStringLiteral("HOTTEST"), say(hottest, heat.unit), limit > 0 && hottest >= limit - 5 ? 1 : 0);
    if (!stall.rows.isEmpty())
        over.add(QStringLiteral("psi"), QStringLiteral("STALLED"), stall.rows.first().text, stall.rows.first().level);
    head(over);
    if (!m_full)
        return;

    put(load);
    if (cores.isEmpty())
        return;
    if (!online.isEmpty())
        work.add(QStringLiteral("online"), QStringLiteral("ONLINE"), online + (present.isEmpty() || present == online ? QString() : QStringLiteral(" of ") + present));
    cpuDetail(cores, busy);

    // ---- frequency and who sets it
    Group clock{.key = QStringLiteral("clock"), .title = QStringLiteral("CLOCK AND POLICY"), .unit = QStringLiteral("MHz")};
    const QString first = path(Cpus + QStringLiteral("cpu%1/cpufreq/").arg(cores.first()));
    if (clocks == 0) {
        clock.note = QStringLiteral("No frequency scaling on this processor");
    } else {
        clock.tag = word(first + QStringLiteral("scaling_driver")).toUpper();
        clock.traces = {{QStringLiteral("cpu.mhz"), QStringLiteral("mean")}};
        clock.add(QStringLiteral("mean"), QStringLiteral("MEAN"), say(sum / clocks, clock.unit));
        clock.add(QStringLiteral("fastest"), QStringLiteral("FASTEST CORE"), say(fastest, clock.unit));
    }
    const auto said = [&](const QString &key, const QString &label, const QString &file) {
        const QString w = word(file);
        if (!w.isEmpty() && w != QLatin1String("<unknown>"))
            clock.add(key, label, w);
    };
    // (how many processors have each, where they differ)
    const auto poll = [&](const QString &key, const QString &label, const QString &file) {
        QMap<QString, int> have;
        for (int c : cores) {
            const QString w = word(path(Cpus + QStringLiteral("cpu%1/cpufreq/").arg(c) + file));
            if (!w.isEmpty())
                ++have[w];
        }
        QStringList out;
        for (auto it = have.cbegin(); it != have.cend(); ++it)
            out.append(have.size() == 1 ? it.key() : QStringLiteral("%1 on %2").arg(it.key()).arg(it.value()));
        if (!out.isEmpty())
            clock.add(key, label, out.join(QStringLiteral(", ")));
    };
    poll(QStringLiteral("governor"), QStringLiteral("GOVERNOR"), QStringLiteral("scaling_governor"));
    poll(QStringLiteral("epp"), QStringLiteral("ENERGY PREFERENCE"), QStringLiteral("energy_performance_preference"));
    said(QStringLiteral("profile"), QStringLiteral("PLATFORM PROFILE"), path(QStringLiteral("/sys/firmware/acpi/platform_profile")));
    const QString noTurbo = word(path(Cpus + QStringLiteral("intel_pstate/no_turbo"))), boost = word(path(Cpus + QStringLiteral("cpufreq/boost")));
    if (!noTurbo.isEmpty() || !boost.isEmpty())
        clock.add(QStringLiteral("turbo"), QStringLiteral("TURBO"), (noTurbo.isEmpty() ? boost == QLatin1String("1") : noTurbo == QLatin1String("0")) ? QStringLiteral("allowed") : QStringLiteral("off"));
    said(QStringLiteral("pstate"), QStringLiteral("P-STATE DRIVER"), path(Cpus + QStringLiteral("intel_pstate/status")));
    said(QStringLiteral("amdpstate"), QStringLiteral("P-STATE DRIVER"), path(Cpus + QStringLiteral("amd_pstate/status")));
    const QString maxPct = word(path(Cpus + QStringLiteral("intel_pstate/max_perf_pct")));
    if (!maxPct.isEmpty() && maxPct != QLatin1String("100"))
        clock.add(QStringLiteral("maxpct"), QStringLiteral("HELD TO"), maxPct + QStringLiteral(" %"), 1);
    const QString smt = word(path(Cpus + QStringLiteral("smt/control")));
    if (!smt.isEmpty())
        clock.add(QStringLiteral("smt"), QStringLiteral("HYPER-THREADING"), smt == QLatin1String("notsupported") || smt == QLatin1String("notimplemented") ? QStringLiteral("not on this processor") : smt);
    put(clock);
    put(heat);
    put(work);
    put(stall);

    // ---- what it is
    Group what{.key = QStringLiteral("what"), .title = QStringLiteral("PROCESSOR")};
    int count = 0;
    QSet<QByteArray> packages, whole;
    QByteArray package;
    QHash<QByteArray, QByteArray> facts;
    for (const QByteArray &line : slurp(path(QStringLiteral("/proc/cpuinfo"))).split('\n')) {
        const int colon = line.indexOf(':');
        if (colon < 0)
            continue;
        const QByteArray k = line.left(colon).trimmed(), v = line.mid(colon + 1).trimmed();
        if (k == "processor")
            ++count;
        else if (k == "physical id")
            packages.insert(package = v);
        else if (k == "core id")
            whole.insert(package + '/' + v);
        else if (!facts.contains(k))
            facts.insert(k, v);
    }
    if (facts.contains("model name"))
        what.add(QStringLiteral("model"), QStringLiteral("MODEL"), QString::fromUtf8(facts.value("model name")));
    if (!whole.isEmpty())
        what.add(QStringLiteral("cores"), QStringLiteral("SOCKETS, CORES, THREADS"), QStringLiteral("%1 / %2 / %3").arg(packages.size()).arg(whole.size()).arg(count));
    if (facts.contains("microcode"))
        what.add(QStringLiteral("microcode"), QStringLiteral("MICROCODE"), QString::fromUtf8(facts.value("microcode")));
    const QString cache = path(Cpus + QStringLiteral("cpu%1/cache/").arg(cores.first()));
    for (const QString &d : dirs(cache, QStringLiteral("index*"))) {
        const QString level = word(cache + d + QStringLiteral("/level")), type = word(cache + d + QStringLiteral("/type"));
        const QString size = word(cache + d + QStringLiteral("/size"));
        if (size.isEmpty())
            continue;
        what.add(d, QStringLiteral("L%1 %2").arg(level, type == QLatin1String("Unified") ? QStringLiteral("CACHE") : type.toUpper()),
                 QStringLiteral("%1, shared by %2").arg(size, word(cache + d + QStringLiteral("/shared_cpu_list"))));
    }
    if (what.rows.isEmpty())
        what.note = QStringLiteral("The kernel does not name this processor");
    put(what);
}

// Each processor, the time it slept, how often it was held back for heat,
// and who interrupts it: read only while the CPU tab is on show.
void Reader::cpuDetail(const QList<int> &cores, const QHash<int, double> &load)
{
    // ---- each one
    QSet<int> big, small;
    for (int c : cpuList(word(path(QStringLiteral("/sys/devices/cpu_core/cpus")))))
        big.insert(c);
    for (int c : cpuList(word(path(QStringLiteral("/sys/devices/cpu_atom/cpus")))) + cpuList(word(path(QStringLiteral("/sys/devices/cpu_lowpower/cpus")))))
        small.insert(c);
    QHash<QString, double> temps; // "package/core"
    for (const Chip &chip : chips()) {
        if (chip.name != QLatin1String("coretemp"))
            continue;
        QString package = QStringLiteral("0");
        const QList<Sensor> all = sense(chip);
        for (const Sensor &s : all)
            if (s.label.startsWith(QLatin1String("Package id ")))
                package = s.label.mid(11);
        for (const Sensor &s : all)
            if (s.label.startsWith(QLatin1String("Core ")))
                temps.insert(package + QLatin1Char('/') + s.label.mid(5), s.value);
    }

    Group each{.key = QStringLiteral("cores"), .title = QStringLiteral("EACH PROCESSOR"), .tag = QStringLiteral("BY LOAD OVER TIME"), .unit = QStringLiteral("%"), .top = 100, .heat = true};
    each.heads = {QStringLiteral("CPU"), QStringLiteral("LOAD"), QStringLiteral("CLOCK")};
    const bool kinds = !small.isEmpty() && !big.isEmpty();
    bool clocks = false;
    for (int c : cores)
        clocks = clocks || QFile::exists(path(Cpus + QStringLiteral("cpu%1/cpufreq/scaling_cur_freq").arg(c)));
    if (!clocks)
        each.heads.removeLast();
    else
        each.heads.append(QStringLiteral("HIGHEST"));
    if (!temps.isEmpty())
        each.heads.append(QStringLiteral("TEMP"));

    // ---- idle states, summed over them all
    struct State {
        QString name;
        double time = 0, entries = 0;
        bool known = false;
        QString latency;
    };
    QMap<int, State> states;
    double span = 0;
    int slept = 0;

    // ---- throttling: a core's count is on each of its threads
    QHash<QString, std::array<quint64, 2>> coreHot, packageHot;

    for (int c : cores) {
        const QString dir = path(Cpus + QStringLiteral("cpu%1/").arg(c));
        const QString core = word(dir + QStringLiteral("topology/core_id")), package = word(dir + QStringLiteral("topology/physical_package_id"));
        const QString place = package + QLatin1Char('/') + core;
        Row row{.key = QString::number(c)};
        row.cells.append(QString::number(c) + (kinds ? big.contains(c) ? QStringLiteral(" P") : QStringLiteral(" E") : QString()));
        const auto l = load.constFind(c);
        row.cells.append(l == load.constEnd() ? Wait : say(*l, QStringLiteral("%")));
        row.fill = l == load.constEnd() ? -1 : *l / 100;
        if (clocks) {
            bool ok = false;
            const double mhz = number(dir + QStringLiteral("cpufreq/scaling_cur_freq"), &ok) / 1000;
            row.cells.append(ok ? say(mhz, QStringLiteral("MHz")) : QStringLiteral("none"));
            const double most = number(dir + QStringLiteral("cpufreq/scaling_max_freq"), &ok) / 1000;
            row.cells.append(ok ? say(most, QStringLiteral("MHz")) : QStringLiteral("none"));
        }
        if (!temps.isEmpty())
            row.cells.append(temps.contains(place) ? say(temps.value(place), Degrees) : QStringLiteral("none"));
        each.rows.append(row);
        each.traces.append({QStringLiteral("cpu.core.%1").arg(c), QString::number(c)});

        bool counted = false;
        for (const QString &d : dirs(dir + QStringLiteral("cpuidle"), QStringLiteral("state*"))) {
            const QString s = dir + QStringLiteral("cpuidle/") + d;
            const QByteArray time = slurp(s + QStringLiteral("/time")).trimmed();
            if (time.isEmpty())
                continue;
            State &st = states[d.mid(5).toInt()];
            if (st.name.isEmpty()) {
                st.name = word(s + QStringLiteral("/name"));
                st.latency = word(s + QStringLiteral("/latency"));
            }
            double moved = 0, seconds = 0, n = 0, t = 0;
            const bool known = delta(QStringLiteral("idle.%1.%2.t").arg(c).arg(d), time.toULongLong(), moved, seconds);
            delta(QStringLiteral("idle.%1.%2.n").arg(c).arg(d), slurp(s + QStringLiteral("/usage")).trimmed().toULongLong(), n, t);
            if (known) {
                st.known = true;
                st.time += moved / 1e6;
                st.entries += n;
                if (!counted)
                    span += seconds;
                counted = true;
            }
        }
        slept += counted;

        const QByteArray hot = slurp(dir + QStringLiteral("thermal_throttle/core_throttle_count")).trimmed();
        if (!hot.isEmpty()) {
            auto &a = coreHot[place];
            a[0] = std::max(a[0], hot.toULongLong());
            a[1] = std::max(a[1], slurp(dir + QStringLiteral("thermal_throttle/core_throttle_total_time_ms")).trimmed().toULongLong());
            auto &p = packageHot[package];
            p[0] = std::max(p[0], slurp(dir + QStringLiteral("thermal_throttle/package_throttle_count")).trimmed().toULongLong());
            p[1] = std::max(p[1], slurp(dir + QStringLiteral("thermal_throttle/package_throttle_total_time_ms")).trimmed().toULongLong());
        }
    }
    put(each);

    Group idle{.key = QStringLiteral("idle"), .title = QStringLiteral("IDLE STATES"), .tag = QStringLiteral("SHARE OF ALL PROCESSORS' TIME")};
    idle.heads = {QStringLiteral("STATE"), QStringLiteral("SHARE"), QStringLiteral("ENTERED"), QStringLiteral("WAKES IN")};
    double asleepFor = 0;
    for (auto it = states.cbegin(); it != states.cend(); ++it) {
        const double share = it->known && span > 0 ? std::min(100.0, 100 * it->time / span) : qQNaN();
        if (!std::isnan(share))
            asleepFor += share;
        idle.rows.append(Row{QString::number(it.key()), it->name, {}, 0, std::isnan(share) ? -1 : share / 100,
                             {it->name, say(share, QStringLiteral("%")), it->known && slept > 0 ? say(it->entries * slept / span, QStringLiteral("/s")) : Wait, it->latency + QStringLiteral(" µs")}});
    }
    if (span > 0) {
        const double awake = std::max(0.0, 100 - asleepFor);
        idle.rows.prepend(Row{QStringLiteral("c0"), QStringLiteral("AWAKE"), {}, 0, awake / 100, {QStringLiteral("AWAKE"), say(awake, QStringLiteral("%")), QString(), QString()}});
    }
    if (states.isEmpty())
        idle.note = QStringLiteral("The kernel does not manage idle states here");
    put(idle);

    Group hold{.key = QStringLiteral("throttle"), .title = QStringLiteral("HELD BACK FOR HEAT")};
    if (coreHot.isEmpty()) {
        hold.note = QStringLiteral("This processor does not count its throttling");
    } else {
        const auto one = [&](const QString &key, const QString &label, const QHash<QString, std::array<quint64, 2>> &from) {
            quint64 n = 0, ms = 0;
            for (const auto &a : from) {
                n += a[0];
                ms += a[1];
            }
            double moved = 0, seconds = 0;
            const bool known = delta(QStringLiteral("throttle.") + key, ms, moved, seconds);
            const double share = known ? std::min(100.0, moved / 10 / seconds / std::max<qsizetype>(1, from.size())) : qQNaN();
            hold.rows.append(Row{key, label + QStringLiteral(", NOW"), known ? say(share, QStringLiteral("%")) + QStringLiteral(" of the time") : Wait, share > 0 ? 1 : 0, known ? share / 100 : -1, {}});
            hold.add(key + QStringLiteral(".n"), label + QStringLiteral(", SINCE BOOT"), n == 0 ? sayTimes(0) : QStringLiteral("%1, %2").arg(sayTimes(double(n)), ms < 1000 ? QStringLiteral("%1 ms").arg(ms) : sayTime(double(ms) / 1000)));
        };
        one(QStringLiteral("core"), QStringLiteral("CORES"), coreHot);
        one(QStringLiteral("package"), QStringLiteral("PACKAGE"), packageHot);
    }
    put(hold);

    // ---- who interrupts: the busiest lines of /proc/interrupts
    struct Line {
        QString name, id;
        double rate = 0;
        quint64 total = 0;
    };
    QList<Line> lines;
    bool settled = false;
    for (const QByteArray &raw : slurp(path(QStringLiteral("/proc/interrupts"))).split('\n')) {
        const int colon = raw.indexOf(':');
        if (colon < 0)
            continue;
        const QList<QByteArray> f = raw.mid(colon + 1).simplified().split(' ');
        Line l;
        l.id = QString::fromLatin1(raw.left(colon).trimmed());
        int i = 0;
        for (; i < f.size() && i < cores.size(); ++i) {
            bool ok = false;
            const quint64 v = f[i].toULongLong(&ok);
            if (!ok)
                break;
            l.total += v;
        }
        QStringList rest;
        for (; i < f.size(); ++i)
            rest.append(QString::fromUtf8(f[i]));
        // (a numbered line: its controller and its pin first, then who)
        const bool numbered = !l.id.isEmpty() && l.id[0].isDigit();
        l.name = numbered && rest.size() > 2 ? rest.mid(2).join(QLatin1Char(' ')) : rest.join(QLatin1Char(' '));
        if (l.total == 0)
            continue;
        double moved = 0, seconds = 0;
        // (each processor's count is of 32 bits)
        if (delta(QStringLiteral("irq.") + l.id, l.total, moved, seconds, Bits32)) {
            l.rate = moved / seconds;
            settled = true;
        }
        lines.append(l);
    }
    Group irq{.key = QStringLiteral("irq"), .title = QStringLiteral("INTERRUPTS"), .tag = QStringLiteral("THE BUSIEST")};
    irq.heads = {QStringLiteral("LINE"), QStringLiteral("SOURCE"), QStringLiteral("RATE"), QStringLiteral("SINCE BOOT")};
    std::stable_sort(lines.begin(), lines.end(), [&](const Line &a, const Line &b) { return settled && a.rate != b.rate ? a.rate > b.rate : a.total > b.total; });
    for (int i = 0; i < std::min<qsizetype>(12, lines.size()); ++i)
        irq.rows.append(Row{QString::number(i), lines[i].name, {}, 0, -1, {lines[i].id, lines[i].name, settled ? say(lines[i].rate, QStringLiteral("/s")) : Wait, say(double(lines[i].total), {})}});
    if (lines.isEmpty())
        irq.note = QStringLiteral("The kernel lists no interrupts here");
    put(irq);
}

void Reader::memory()
{
    const auto mem = table(slurp(path(QStringLiteral("/proc/meminfo"))));
    const auto vm = table(slurp(path(QStringLiteral("/proc/vmstat"))));
    const auto kb = [&](const char *name) { return double(mem.value(name)) * 1024; };
    const double total = kb("MemTotal"), avail = mem.contains("MemAvailable") ? kb("MemAvailable") : kb("MemFree") + kb("Buffers") + kb("Cached");
    const double swapTotal = kb("SwapTotal"), swapUsed = swapTotal - kb("SwapFree");
    const QString B = QStringLiteral("B");

    Group use{.key = QStringLiteral("use"), .title = QStringLiteral("MEMORY"), .unit = QStringLiteral("%"), .top = 100};
    if (total <= 0) {
        use.note = QStringLiteral("The kernel gives no memory figures here");
        put(use);
        head(use);
        return;
    }
    use.tag = say(total, B);
    const double used = total - avail;
    point(QStringLiteral("mem.used"), 100 * used / total);
    use.traces.append({QStringLiteral("mem.used"), QStringLiteral("in use")});
    const auto part = [&](Group &g, const QString &key, const QString &label, double v, int level = 0) {
        g.rows.append(Row{key, label, say(v, B), level, std::clamp(v / total, 0.0, 1.0), {}});
    };
    part(use, QStringLiteral("used"), QStringLiteral("IN USE"), used, avail < total * 0.05 ? 2 : avail < total * 0.1 ? 1 : 0);
    part(use, QStringLiteral("avail"), QStringLiteral("AVAILABLE"), avail);
    part(use, QStringLiteral("free"), QStringLiteral("FREE"), kb("MemFree"));
    part(use, QStringLiteral("cache"), QStringLiteral("FILE CACHE"), kb("Cached") + kb("Buffers") + kb("SReclaimable") - kb("Shmem"));
    if (swapTotal > 0) {
        point(QStringLiteral("mem.swap"), 100 * swapUsed / swapTotal);
        use.traces.append({QStringLiteral("mem.swap"), QStringLiteral("swap")});
    }

    Group over = use;
    over.rows.removeAt(2);
    if (swapTotal > 0)
        over.rows.append(Row{QStringLiteral("swap"), QStringLiteral("SWAP"), say(swapUsed, B), 0, swapUsed / swapTotal, {}});
    else
        over.add(QStringLiteral("swap"), QStringLiteral("SWAP"), QStringLiteral("none"));

    // ---- faults and the work of finding room
    Group fault{.key = QStringLiteral("faults"), .title = QStringLiteral("FAULTS AND RECLAIM"), .unit = QStringLiteral("/s")};
    const auto page = double(sysconf(_SC_PAGESIZE));
    const auto count = [&](const char *name, const QString &label, const QString &unit = QStringLiteral("/s"), double scale = 1) {
        if (vm.contains(name))
            fault.add(QLatin1String(name), label, rate(QStringLiteral("vm.") + QLatin1String(name), vm.value(name), unit, scale));
    };
    count("pgfault", QStringLiteral("PAGE FAULTS"));
    count("pgmajfault", QStringLiteral("FROM DISK (MAJOR)"));
    count("pgpgin", QStringLiteral("READ IN"), QStringLiteral("B/s"), 1024);
    count("pgpgout", QStringLiteral("WRITTEN OUT"), QStringLiteral("B/s"), 1024);
    count("pswpin", QStringLiteral("SWAPPED IN"), QStringLiteral("B/s"), page);
    count("pswpout", QStringLiteral("SWAPPED OUT"), QStringLiteral("B/s"), page);
    const Group stall = pressure(QStringLiteral("memory"));
    if (!stall.rows.isEmpty())
        over.add(QStringLiteral("psi"), QStringLiteral("STALLED"), stall.rows.first().text, stall.rows.first().level);
    head(over);
    if (!m_full)
        return;
    count("pgscan_kswapd", QStringLiteral("PAGES SCANNED, BEHIND"));
    count("pgscan_direct", QStringLiteral("PAGES SCANNED, WAITED FOR"));
    count("pgsteal_direct", QStringLiteral("RECLAIMED, WAITED FOR"));
    count("workingset_refault_file", QStringLiteral("CACHE READ BACK"));
    count("compact_stall", QStringLiteral("COMPACTION STALLS"));
    count("thp_fault_alloc", QStringLiteral("HUGE PAGES GIVEN"));
    if (vm.contains("oom_kill"))
        fault.add(QStringLiteral("oom"), QStringLiteral("KILLED FOR MEMORY"), QStringLiteral("%1 since boot").arg(vm.value("oom_kill")), vm.value("oom_kill") > 0 ? 1 : 0);
    fault.traces = {{QStringLiteral("vm.pgfault"), QStringLiteral("faults")}, {QStringLiteral("vm.pgmajfault"), QStringLiteral("from disk")}};
    if (vm.isEmpty())
        fault.note = QStringLiteral("The kernel gives no paging counters here");
    put(use);

    Group where{.key = QStringLiteral("where"), .title = QStringLiteral("WHAT HOLDS IT")};
    const struct {
        const char *name, *label;
    } parts[] = {{"AnonPages", "PROGRAMS' OWN"}, {"Mapped", "FILES MAPPED"}, {"Shmem", "SHARED AND TMPFS"}, {"SReclaimable", "KERNEL, RECLAIMABLE"},
                 {"SUnreclaim", "KERNEL, KEPT"}, {"KernelStack", "KERNEL STACKS"}, {"PageTables", "PAGE TABLES"}, {"Percpu", "PER PROCESSOR"},
                 {"VmallocUsed", "VMALLOC"}, {"GPUActive", "GRAPHICS, IN USE"}, {"GPUReclaim", "GRAPHICS, SPARE"}, {"Mlocked", "LOCKED"},
                 {"Unevictable", "NOT EVICTABLE"}, {"AnonHugePages", "IN HUGE PAGES"}, {"Hugetlb", "HUGE PAGES SET ASIDE"}, {"Dirty", "TO BE WRITTEN"}, {"Writeback", "BEING WRITTEN"}};
    for (const auto &p : parts)
        if (mem.contains(p.name))
            part(where, QLatin1String(p.name), QLatin1String(p.label), kb(p.name));
    if (mem.contains("Committed_AS"))
        where.add(QStringLiteral("commit"), QStringLiteral("PROMISED"), say(kb("Committed_AS"), B) + QStringLiteral(" of ") + say(kb("CommitLimit"), B));
    if (mem.value("HardwareCorrupted") > 0)
        where.add(QStringLiteral("bad"), QStringLiteral("CORRUPTED"), say(kb("HardwareCorrupted"), B), 2);
    put(where);
    put(fault);
    put(stall);

    // ---- swap, and memory compressed instead of written
    Group swap{.key = QStringLiteral("swap"), .title = QStringLiteral("SWAP"), .tag = swapTotal > 0 ? say(swapUsed, B) + QStringLiteral(" USED") : QString()};
    swap.heads = {QStringLiteral("AREA"), QStringLiteral("KIND"), QStringLiteral("SIZE"), QStringLiteral("USED"), QStringLiteral("PRIORITY")};
    const QList<QByteArray> areas = slurp(path(QStringLiteral("/proc/swaps"))).split('\n');
    for (int i = 1; i < areas.size(); ++i) {
        const QList<QByteArray> f = areas[i].simplified().split(' ');
        if (f.size() < 5)
            continue;
        const double size = f[2].toDouble() * 1024, held = f[3].toDouble() * 1024;
        const QString name = QString::fromUtf8(f[0]);
        swap.rows.append(Row{name, name, {}, 0, size > 0 ? held / size : -1, {name.section(QLatin1Char('/'), -1), QString::fromLatin1(f[1]), say(size, B), say(held, B), QString::fromLatin1(f[4])}});
    }
    if (swap.rows.isEmpty())
        swap.note = QStringLiteral("No swap on this machine");
    put(swap);

    Group zram{.key = QStringLiteral("zram"), .title = QStringLiteral("COMPRESSED MEMORY")};
    for (const QString &d : dirs(path(QStringLiteral("/sys/block")), QStringLiteral("zram*"))) {
        const QString dir = path(QStringLiteral("/sys/block/")) + d;
        const QList<QByteArray> f = slurp(dir + QStringLiteral("/mm_stat")).simplified().split(' ');
        const double disk = number(dir + QStringLiteral("/disksize"));
        if (f.size() < 5 || !(disk > 0))
            continue;
        const double held = f[0].toDouble(), packed = f[1].toDouble(), took = f[2].toDouble();
        zram.add(d, d.toUpper(), QStringLiteral("%1 in %2 of memory, of %3").arg(say(held, B), say(took, B), say(disk, B)));
        if (packed > 0)
            zram.add(d + QStringLiteral(".ratio"), QStringLiteral("PACKED"), QStringLiteral("%1 to 1").arg(held / packed, 0, 'f', 2));
        const QString algo = word(dir + QStringLiteral("/comp_algorithm"));
        const int a = algo.indexOf(QLatin1Char('[')), b = algo.indexOf(QLatin1Char(']'));
        if (!algo.isEmpty())
            zram.add(d + QStringLiteral(".algo"), QStringLiteral("BY"), a >= 0 && b > a ? algo.mid(a + 1, b - a - 1) : algo);
    }
    const QString zswap = word(path(QStringLiteral("/sys/module/zswap/parameters/enabled")));
    if (zswap == QLatin1String("Y") || mem.value("Zswapped") > 0) {
        zram.add(QStringLiteral("zswap"), QStringLiteral("ZSWAP"), QStringLiteral("%1 in %2 of memory").arg(say(kb("Zswapped"), B), say(kb("Zswap"), B)));
    }
    if (zram.rows.isEmpty())
        zram.note = QStringLiteral("Neither zram nor zswap is in use");
    put(zram);

    // ---- the settings that steer it, the nodes and the error counts
    Group tune{.key = QStringLiteral("tune"), .title = QStringLiteral("HOW IT IS RUN")};
    const auto said = [&](const QString &key, const QString &label, const QString &file, const QString &unit = {}) {
        QString w = word(path(file));
        const int a = w.indexOf(QLatin1Char('[')), b = w.indexOf(QLatin1Char(']'));
        if (a >= 0 && b > a)
            w = w.mid(a + 1, b - a - 1);
        if (!w.isEmpty())
            tune.add(key, label, w + unit);
    };
    said(QStringLiteral("swappiness"), QStringLiteral("SWAPPINESS"), QStringLiteral("/proc/sys/vm/swappiness"));
    said(QStringLiteral("thp"), QStringLiteral("HUGE PAGES"), QStringLiteral("/sys/kernel/mm/transparent_hugepage/enabled"));
    said(QStringLiteral("dirty"), QStringLiteral("WRITE BEHIND FROM"), QStringLiteral("/proc/sys/vm/dirty_background_ratio"), QStringLiteral(" %"));
    said(QStringLiteral("dirtymax"), QStringLiteral("WRITERS HELD AT"), QStringLiteral("/proc/sys/vm/dirty_ratio"), QStringLiteral(" %"));
    const QString promises = word(path(QStringLiteral("/proc/sys/vm/overcommit_memory")));
    if (!promises.isEmpty())
        tune.add(QStringLiteral("overcommit"), QStringLiteral("PROMISES MORE THAN IT HAS"), promises == QLatin1String("0") ? QStringLiteral("within reason") : promises == QLatin1String("1") ? QStringLiteral("always") : QStringLiteral("never"));
    const QString lru = word(path(QStringLiteral("/sys/kernel/mm/lru_gen/enabled")));
    if (!lru.isEmpty())
        tune.add(QStringLiteral("lru"), QStringLiteral("MULTI-GEN LRU"), lru == QLatin1String("0x0000") ? QStringLiteral("off") : QStringLiteral("on"));
    const QStringList nodes = dirs(path(QStringLiteral("/sys/devices/system/node")), QStringLiteral("node*"));
    if (nodes.size() > 1) {
        for (const QString &n : nodes) {
            // ("Node 0 MemTotal: 123 kB")
            const auto t = table(slurp(path(QStringLiteral("/sys/devices/system/node/")) + n + QStringLiteral("/meminfo")).replace("Node " + n.mid(4).toLatin1() + ' ', ""));
            tune.add(n, n.toUpper(), QStringLiteral("%1 free of %2").arg(say(double(t.value("MemFree")) * 1024, B), say(double(t.value("MemTotal")) * 1024, B)));
        }
    }
    const QString edac = path(QStringLiteral("/sys/devices/system/edac/mc/"));
    const QStringList controllers = dirs(edac, QStringLiteral("mc*"));
    for (const QString &mc : controllers) {
        const quint64 mended = slurp(edac + mc + QStringLiteral("/ce_count")).trimmed().toULongLong(), lost = slurp(edac + mc + QStringLiteral("/ue_count")).trimmed().toULongLong();
        tune.add(mc, QStringLiteral("ERRORS, ") + mc.toUpper(), QStringLiteral("%1 corrected, %2 not").arg(mended).arg(lost), lost > 0 ? 2 : mended > 0 ? 1 : 0);
    }
    if (controllers.isEmpty())
        tune.add(QStringLiteral("ecc"), QStringLiteral("ERROR CORRECTION"), QStringLiteral("not reported"));
    put(tune);
}

} // namespace sysread
