// plugin/src/sysreader.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "sysreader.h"

#include <QDir>
#include <QElapsedTimer>
#include <QFile>

#include <cerrno>
#include <cmath>
#include <ctime>
#include <fcntl.h>
#include <unistd.h>

namespace sysread {

namespace {

QString scaled(double v, double step, const char *const *units, int count)
{
    int i = 0;
    while (std::abs(v) >= step && i < count - 1) {
        v /= step;
        ++i;
    }
    const int digits = i == 0 ? (std::abs(v) < 10 && v != std::floor(v) ? 1 : 0) : std::abs(v) >= 100 ? 0 : std::abs(v) >= 10 ? 1 : 2;
    return QString::number(v, 'f', digits) + QLatin1String(units[i]);
}

} // namespace

QString say(double v, const QString &unit)
{
    static const char *const Bytes[] = {" B", " KiB", " MiB", " GiB", " TiB", " PiB"};
    static const char *const Counts[] = {"", " k", " M", " G", " T"};
    if (std::isnan(v))
        return QStringLiteral("…");
    if (unit == QLatin1String("RPM") && v == 0)
        return QStringLiteral("stopped");
    if (unit == QLatin1String("B") || unit == QLatin1String("B/s"))
        return scaled(v, 1024, Bytes, 6) + (unit.size() > 1 ? QStringLiteral("/s") : QString());
    if (unit == QLatin1String("/s"))
        return scaled(v, 1000, Counts, 5) + QStringLiteral("/s");
    if (unit.isEmpty())
        return scaled(v, 1000, Counts, 5);
    int digits = 1;
    if (unit == QLatin1String("MHz") || unit == QLatin1String("RPM"))
        digits = 0;
    else if (unit == QLatin1String("V") || unit == QLatin1String("A"))
        digits = 3;
    else if (unit == QLatin1String("W") || unit == QLatin1String("ms"))
        digits = std::abs(v) < 10 ? 2 : 1;
    return QString::number(v, 'f', digits) + QLatin1Char(' ') + unit;
}

QString sayTime(double s)
{
    const qint64 t = qint64(s);
    if (t < 60)
        return QStringLiteral("%1 s").arg(t);
    if (t < 3600)
        return QStringLiteral("%1 min").arg(t / 60);
    if (t < 86400)
        return QStringLiteral("%1 h %2 min").arg(t / 3600).arg(t % 3600 / 60);
    return QStringLiteral("%1 d %2 h").arg(t / 86400).arg(t % 86400 / 3600);
}

QString sayTimes(double n)
{
    return n <= 0 ? QStringLiteral("never") : n == 1 ? QStringLiteral("once") : QString::number(n, 'f', 0) + QStringLiteral(" times");
}

Reader::Reader(const QString &root)
    : m_root(root)
{
    while (m_root.endsWith(QLatin1Char('/')))
        m_root.chop(1);
}

const QStringList &Reader::sections()
{
    static const QStringList all{QStringLiteral("cpu"), QStringLiteral("memory"), QStringLiteral("gpu"), QStringLiteral("disks"),
                                 QStringLiteral("network"), QStringLiteral("power"), QStringLiteral("sensors")};
    return all;
}

// ---- files ------------------------------------------------------------------

// The whole of a small file, or nothing: gone, refused, or a device that
// went between the listing and the read. Never waits on a pipe.
QByteArray Reader::slurp(const QString &path)
{
    const int fd = ::open(QFile::encodeName(path).constData(), O_RDONLY | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0)
        return {};
    QByteArray out;
    char buf[8192];
    while (out.size() < 4 * 1024 * 1024) {
        const ssize_t n = ::read(fd, buf, sizeof buf);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            break;
        out.append(buf, n);
    }
    ::close(fd);
    return out;
}

double Reader::number(const QString &path, bool *ok)
{
    bool good = false;
    const double v = slurp(path).trimmed().toDouble(&good);
    if (ok)
        *ok = good;
    return good ? v : qQNaN();
}

QString Reader::word(const QString &path)
{
    return QString::fromUtf8(slurp(path)).trimmed();
}

QStringList Reader::dirs(const QString &path, const QString &filter)
{
    const QDir d(path);
    const auto what = QDir::Dirs | QDir::NoDotAndDotDot | QDir::System;
    return filter.isEmpty() ? d.entryList(what) : d.entryList({filter}, what);
}

// "Name: 123 kB" and "name 123" lines, by name
QHash<QByteArray, quint64> Reader::table(const QByteArray &text)
{
    QHash<QByteArray, quint64> out;
    for (const QByteArray &line : text.split('\n')) {
        const QList<QByteArray> f = line.simplified().split(' ');
        if (f.size() < 2)
            continue;
        QByteArray name = f[0];
        if (name.endsWith(':'))
            name.chop(1);
        bool ok = false;
        const quint64 v = f[1].toULongLong(&ok);
        if (ok)
            out.insert(name, v);
    }
    return out;
}

QHash<QString, QString> Reader::uevent(const QString &path)
{
    QHash<QString, QString> out;
    for (const QByteArray &line : slurp(path).split('\n')) {
        const int eq = line.indexOf('=');
        if (eq > 0)
            out.insert(QString::fromUtf8(line.left(eq)).remove(QStringLiteral("POWER_SUPPLY_")), QString::fromUtf8(line.mid(eq + 1)).trimmed());
    }
    return out;
}

// "0-3,8" as the kernel writes a set of processors
QList<int> Reader::cpuList(const QString &list)
{
    QList<int> out;
    for (const QString &part : list.split(QLatin1Char(','), Qt::SkipEmptyParts)) {
        const QStringList ends = part.split(QLatin1Char('-'));
        const int a = ends.first().toInt(), b = ends.last().toInt();
        for (int i = a; i <= b && out.size() < 8192; ++i)
            out.append(i);
    }
    return out;
}

double Reader::clock() const
{
    if (!m_root.isEmpty())
        return slurp(path(QStringLiteral("/proc/uptime"))).split(' ').first().toDouble();
    timespec t{};
    clock_gettime(CLOCK_MONOTONIC, &t);
    return double(t.tv_sec) + double(t.tv_nsec) / 1e9;
}

// ---- counters ---------------------------------------------------------------

bool Reader::delta(const QString &key, quint64 value, double &moved, double &seconds, double range)
{
    const auto it = m_counts.constFind(key);
    const bool known = it != m_counts.constEnd();
    const Count was = known ? *it : Count{};
    m_counts.insert(key, Count{value, m_now, m_section, m_round});
    seconds = m_now - was.at;
    if (!known || seconds <= 0)
        return false;
    if (value >= was.value) {
        moved = double(value - was.value);
        return true;
    }
    if (range > 0) {
        moved = double(value) + range - double(was.value);
        return moved >= 0 && moved < range / 2;
    }
    // Come round at 32 bits (the milliseconds of a disk's counters do), or
    // started again from nothing: a device plugged back in, a driver
    // loaded anew. The second has no rate this once.
    if (was.value <= 0xffffffffULL && was.value - value > 0x80000000ULL) {
        moved = double(value + 0x100000000ULL - was.value);
        return true;
    }
    return false;
}

QString Reader::rate(const QString &key, quint64 value, const QString &unit, double scale)
{
    double moved = 0, seconds = 0;
    if (!delta(key, value, moved, seconds))
        return QStringLiteral("…");
    const double r = moved * scale / seconds;
    point(key, r);
    return say(r, unit);
}

void Reader::put(const Group &g)
{
    if (m_full)
        m_report->groups[m_section].append(g);
}

// Pressure stall: the share of the time that something waited for this
// (SOME), or that everything did (FULL), as the kernel averages it.
Group Reader::pressure(const QString &what)
{
    Group g{.key = QStringLiteral("pressure"), .title = QStringLiteral("PRESSURE STALL"), .tag = what.toUpper(), .unit = QStringLiteral("%")};
    const QByteArray text = slurp(path(QStringLiteral("/proc/pressure/") + what));
    if (text.isEmpty()) {
        g.note = QStringLiteral("This kernel keeps no pressure figures");
        return g;
    }
    for (const QByteArray &line : text.split('\n')) {
        const QList<QByteArray> f = line.simplified().split(' ');
        // (the whole machine is never all stalled for the CPU: that line
        // is there and always nothing)
        if (f.size() < 5 || (f[0] == "full" && what == QLatin1String("cpu")))
            continue;
        const QString kind = QString::fromLatin1(f[0]);
        const QString name = kind == QLatin1String("some") ? QStringLiteral("SOME WAITING") : QStringLiteral("ALL WAITING");
        const QString key = QStringLiteral("psi.%1.%2").arg(what, kind);
        double moved = 0, seconds = 0;
        const quint64 total = f[4].mid(f[4].indexOf('=') + 1).toULongLong();
        const bool known = delta(key, total, moved, seconds);
        const double now = known ? qBound(0.0, moved / 1e4 / seconds, 100.0) : qQNaN();
        if (known)
            point(key, now);
        g.traces.append({key, name.toLower()});
        g.rows.append(Row{kind, name, say(now, QStringLiteral("%")), now >= 40 ? 1 : 0, known ? now / 100 : -1, {}});
        QStringList avg;
        for (int i = 1; i <= 3; ++i)
            avg.append(QString::fromLatin1(f[i].mid(f[i].indexOf('=') + 1)));
        g.add(kind + QStringLiteral(".avg"), QStringLiteral("10 S, 60 S, 300 S"), avg.join(QStringLiteral(" / ")) + QStringLiteral(" %"));
    }
    return g;
}

// ---- one read ---------------------------------------------------------------

Report Reader::read(const QString &tab, const QStringList &due, const QVariantList &helpers)
{
    QElapsedTimer took;
    took.start();
    Report report;
    m_report = &report;
    m_now = clock();
    m_tab = tab;
    report.at = m_now;
    m_helpers.clear();
    for (const QVariant &v : helpers) {
        const QVariantMap m = v.toMap();
        m_helpers.insert(m.value(QStringLiteral("id")).toString(), m);
    }

    using Section = void (Reader::*)();
    static const Section each[] = {&Reader::cpu, &Reader::memory, &Reader::gpu, &Reader::disks, &Reader::network, &Reader::power, &Reader::sensors};
    for (int i = 0; i < sections().size(); ++i) {
        const QString &name = sections()[i];
        if (!due.contains(name))
            continue;
        m_section = name;
        m_full = tab == name;
        m_keep.clear();
        ++m_round;
        if (m_full)
            report.groups.insert(name, {});
        (this->*each[i])();
        // what was not read this time (a disk pulled out) is forgotten, so
        // that its counters, when it is back, are not held to the old ones
        m_counts.removeIf([this](QHash<QString, Count>::iterator it) {
            if (it->section != m_section || it->round == m_round)
                return false;
            for (const QString &p : std::as_const(m_keep))
                if (it.key().startsWith(p))
                    return false;
            return true;
        });
    }
    if (tab == QLatin1String("overview")) {
        QList<Group> all;
        for (const QString &name : sections()) {
            const auto it = m_heads.constFind(name);
            if (it == m_heads.constEnd())
                continue;
            Group g = *it;
            g.key = name;
            g.tab = name;
            all.append(g);
        }
        report.groups.insert(tab, all);
    }
    m_report = nullptr;
    report.cost = double(took.nsecsElapsed()) / 1e6;
    return report;
}

void Reader::errands(const QString &tab)
{
    if (tab == QLatin1String("disks") && (m_smartAt < 0 || m_now - m_smartAt >= 300)) {
        m_smartAt = m_now;
        smart();
    }
}

} // namespace sysread
