// plugin/src/procmonitor.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "procmonitor.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QVariantMap>

#include <algorithm>
#include <csignal>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

namespace {

QByteArray slurp(const QString &path, qint64 max = 4096)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return f.read(max);
}

struct Stat {
    QString name;
    char state = '?';
    qint64 ppid = 0;
    quint64 ticks = 0;
    quint64 start = 0;
    quint64 rssPages = 0;
    bool ok = false;
};

// /proc/<pid>/stat: "pid (comm) state ppid ... utime stime ... starttime
// vsize rss ...". The comm may hold spaces and brackets, so the fields are
// counted from the last ')'.
Stat readStat(qint64 pid)
{
    Stat s;
    const QByteArray raw = slurp(QStringLiteral("/proc/%1/stat").arg(pid));
    const qsizetype open = raw.indexOf('(');
    const qsizetype close = raw.lastIndexOf(')');
    if (open < 0 || close < open)
        return s;
    s.name = QString::fromUtf8(raw.mid(open + 1, close - open - 1));
    const QList<QByteArray> f = raw.mid(close + 2).split(' ');
    // f[0] is field 3 (state); utime 14, stime 15, starttime 22, rss 24
    if (f.size() < 22)
        return s;
    s.state = f[0].isEmpty() ? '?' : f[0][0];
    s.ppid = f[1].toLongLong();
    s.ticks = f[11].toULongLong() + f[12].toULongLong();
    s.start = f[19].toULongLong();
    s.rssPages = f[21].toULongLong();
    s.ok = true;
    return s;
}

// The name to show: argv[0]'s file name, where there is one. The kernel's
// comm is cut at 15 characters, is a thread's name in some programs
// ("MainThread", "Isolated Web Co") and, with Nix's wrappers, reads
// ".firefox-wrappe". Kernel threads and login shells keep their comm.
QString displayName(const QString &comm, const QByteArray &cmdline)
{
    QString name = comm;
    // (some programs, Firefox's content processes among them, rewrite their
    // arguments as one string with spaces)
    qsizetype end = cmdline.indexOf('\0');
    const qsizetype space = cmdline.indexOf(' ');
    if (end < 0 || (space >= 0 && space < end && cmdline.startsWith('/')))
        end = space < 0 ? cmdline.size() : space;
    const QByteArray argv0 = cmdline.left(end);
    QString base = QString::fromUtf8(argv0.mid(argv0.lastIndexOf('/') + 1));
    // "name: detail" titles some programs give themselves
    base = base.section(u' ', 0, 0).remove(u':');
    if (!base.isEmpty() && !argv0.startsWith('-'))
        name = base;
    if (name.startsWith(u'.')) {
        name.remove(0, 1);
        const qsizetype dash = name.lastIndexOf(QLatin1String("-wrap"));
        if (dash > 0)
            name.truncate(dash);
    }
    return name;
}

// how often the watched process is read, ms
constexpr int kWatchMs = 250;

struct Row {
    qint64 pid;
    Stat stat;
    double cpu;
    uid_t uid;
};

} // namespace

ProcessMonitor::ProcessMonitor(QObject *parent)
    : QObject(parent)
{
    m_timer.setInterval(2000);
    connect(&m_timer, &QTimer::timeout, this, &ProcessMonitor::refresh);
    m_watch.setInterval(kWatchMs);
    connect(&m_watch, &QTimer::timeout, this, &ProcessMonitor::readWatched);
    m_clock.start();
}

void ProcessMonitor::setWatched(qint64 pid)
{
    pid = pid > 0 ? pid : -1;
    if (pid == m_watched)
        return;
    m_watched = pid;
    m_watchedStart = 0;
    Q_EMIT watchedChanged();
    watchAgain();
}

// from nothing: at a new process, and after a time not running (a rate over
// that would be of the whole time away)
void ProcessMonitor::watchAgain()
{
    m_readings.clear();
    if (m_watched < 0 || !m_timer.isActive()) {
        m_watch.stop();
        return;
    }
    m_watch.start();
    readWatched();
}

void ProcessMonitor::readWatched()
{
    static const double hz = double(::sysconf(_SC_CLK_TCK));
    static const double page = double(::sysconf(_SC_PAGESIZE));

    const Stat s = readStat(m_watched);
    // gone, or its number taken by another since
    if (!s.ok || (m_watchedStart != 0 && s.start != m_watchedStart)) {
        m_watch.stop();
        return;
    }
    m_watchedStart = s.start;
    const qint64 now = m_clock.elapsed();
    m_readings.append(Reading{now, s.ticks});
    // (one from just over a second ago is kept, to reckon from)
    while (m_readings.size() > 2 && now - m_readings.at(1).ms >= 1000)
        m_readings.removeFirst();
    const Reading &from = m_readings.first();
    if (now <= from.ms)
        return;
    const double cpu = double(s.ticks - std::min(s.ticks, from.ticks)) / hz / (double(now - from.ms) / 1000.0);
    Q_EMIT watchedRead(cpu * 100, double(s.rssPages) * page);
}

void ProcessMonitor::setRunning(bool running)
{
    if (running == m_timer.isActive())
        return;
    if (running) {
        // The processes window comes back from a moment hidden with its
        // last sample kept, so its first rates are the average over the
        // moment away, not 0. After longer than a few samples that average
        // says nothing of now (ten minutes of a build, shown as the load
        // of this second): the sample is let go and a fresh pair is taken.
        const bool stale = m_lastMs >= 0 && m_clock.elapsed() - m_lastMs > 3 * qint64(m_timer.interval());
        if (!m_everything || stale) {
            m_seen.clear();
            m_lastMs = -1;
        }
        const bool first = m_lastMs < 0;
        m_timer.start();
        refresh();
        // the first sample has nothing to take a rate from
        if (first)
            QTimer::singleShot(500, this, [this] {
                if (m_timer.isActive())
                    refresh();
            });
    } else {
        m_timer.stop();
    }
    watchAgain();
    Q_EMIT runningChanged();
}

void ProcessMonitor::setInterval(int ms)
{
    ms = std::max(500, ms);
    if (ms == m_timer.interval())
        return;
    m_timer.setInterval(ms);
    Q_EMIT intervalChanged();
}

void ProcessMonitor::setLimit(int limit)
{
    limit = std::clamp(limit, 1, 64);
    if (limit == m_limit)
        return;
    m_limit = limit;
    Q_EMIT limitChanged();
    if (m_timer.isActive())
        refresh();
}

void ProcessMonitor::setSortBy(const QString &key)
{
    const QString k = key == QLatin1String("mem") ? QStringLiteral("mem") : QStringLiteral("cpu");
    if (k == m_sortBy)
        return;
    m_sortBy = k;
    Q_EMIT sortByChanged();
    if (m_timer.isActive())
        refresh();
}

void ProcessMonitor::setEverything(bool everything)
{
    if (everything == m_everything)
        return;
    m_everything = everything;
    Q_EMIT everythingChanged();
    if (m_timer.isActive())
        refresh();
}

void ProcessMonitor::refresh()
{
    static const double hz = double(::sysconf(_SC_CLK_TCK));
    static const double page = double(::sysconf(_SC_PAGESIZE));
    static const uid_t me = ::getuid();

    const qint64 now = m_clock.elapsed();
    const double dt = m_lastMs < 0 ? 0 : double(now - m_lastMs) / 1000.0;
    m_lastMs = now;

    std::vector<Row> rows;
    QHash<qint64, Seen> seen;
    const QStringList dirs = QDir(QStringLiteral("/proc")).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &d : dirs) {
        bool isPid = false;
        const qint64 pid = d.toLongLong(&isPid);
        if (!isPid)
            continue;
        Stat s = readStat(pid);
        if (!s.ok)
            continue;
        double cpu = 0;
        const auto before = m_seen.constFind(pid);
        if (dt > 0 && before != m_seen.constEnd() && before->start == s.start && s.ticks >= before->ticks)
            cpu = double(s.ticks - before->ticks) / hz / dt;
        seen.insert(pid, Seen{s.ticks, s.start});
        struct stat st;
        const QByteArray dir = "/proc/" + d.toLatin1();
        const uid_t uid = ::stat(dir.constData(), &st) == 0 ? st.st_uid : uid_t(-1);
        rows.push_back(Row{pid, std::move(s), cpu, uid});
    }
    m_seen = seen;
    m_total = int(rows.size());

    if (m_everything) {
        const QString kPid = QStringLiteral("pid"), kPpid = QStringLiteral("ppid"), kName = QStringLiteral("name"),
                      kState = QStringLiteral("state"), kCpu = QStringLiteral("cpu"), kMem = QStringLiteral("mem"),
                      kUid = QStringLiteral("uid"), kOwn = QStringLiteral("own");
        const qint64 self = QCoreApplication::applicationPid();
        QVariantList all;
        all.reserve(qsizetype(rows.size()));
        for (const Row &r : rows) {
            QVariantMap m;
            m.insert(kPid, r.pid);
            m.insert(kPpid, r.stat.ppid);
            m.insert(kName, r.stat.name);
            m.insert(kState, QString(QChar::fromLatin1(r.stat.state)));
            m.insert(kCpu, r.cpu * 100);
            m.insert(kMem, double(r.stat.rssPages) * page);
            m.insert(kUid, r.uid == uid_t(-1) ? -1 : qint64(r.uid));
            m.insert(kOwn, r.uid == me && r.pid != self);
            all.append(m);
        }
        m_channels = all;
        Q_EMIT updated();
        return;
    }

    const bool byMem = m_sortBy == QLatin1String("mem");
    const auto heavier = [byMem](const Row &a, const Row &b) {
        if (byMem && a.stat.rssPages != b.stat.rssPages)
            return a.stat.rssPages > b.stat.rssPages;
        if (a.cpu != b.cpu)
            return a.cpu > b.cpu;
        if (a.stat.rssPages != b.stat.rssPages)
            return a.stat.rssPages > b.stat.rssPages;
        return a.pid < b.pid;
    };
    const size_t n = std::min(rows.size(), size_t(m_limit));
    std::partial_sort(rows.begin(), rows.begin() + n, rows.end(), heavier);

    QVariantList out;
    out.reserve(qsizetype(n));
    for (size_t i = 0; i < n; ++i) {
        const Row &r = rows[i];
        // the command line, for the few on show
        QByteArray cmd = slurp(QStringLiteral("/proc/%1/cmdline").arg(r.pid), 512);
        const QString name = displayName(r.stat.name, cmd);
        while (cmd.endsWith('\0'))
            cmd.chop(1);
        cmd.replace('\0', ' ');
        QVariantMap m;
        m.insert(QStringLiteral("pid"), r.pid);
        m.insert(QStringLiteral("name"), name);
        m.insert(QStringLiteral("command"), QString::fromUtf8(cmd));
        m.insert(QStringLiteral("cpu"), r.cpu);
        m.insert(QStringLiteral("mem"), double(r.stat.rssPages) * page);
        m.insert(QStringLiteral("own"), r.uid == me && r.pid != QCoreApplication::applicationPid());
        m.insert(QStringLiteral("state"), QString(QChar::fromLatin1(r.stat.state)));
        out.append(m);
    }
    m_channels = out;
    Q_EMIT updated();
}

bool ProcessMonitor::signalProcess(qint64 pid, bool force)
{
    if (pid <= 1 || pid == QCoreApplication::applicationPid())
        return false;
    // the process sampled under this pid, not one that took the number since
    const auto known = m_seen.constFind(pid);
    const Stat s = readStat(pid);
    if (known == m_seen.constEnd() || !s.ok || s.start != known->start)
        return false;
    struct stat st;
    const QByteArray dir = "/proc/" + QByteArray::number(pid);
    if (::stat(dir.constData(), &st) != 0 || st.st_uid != ::getuid())
        return false;
    return ::kill(pid_t(pid), force ? SIGKILL : SIGTERM) == 0;
}
