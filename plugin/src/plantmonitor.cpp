// plugin/src/plantmonitor.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "plantmonitor.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>

namespace {

QByteArray readFile(const QString &path, qint64 max = 64 * 1024)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    // /proc files report size 0, so read() rather than relying on size()
    return f.read(max);
}

QString readLine(const QString &path)
{
    return QString::fromUtf8(readFile(path, 4096)).trimmed();
}

// Sensors that measure the CPU package, best first. Matched against the
// hwmon chip `name`, and optionally the temp*_label.
struct SensorRule {
    const char *chip;
    const char *label; // nullptr: any (first temp input)
};
constexpr SensorRule CpuSensors[] = {
    {"coretemp", "Package id 0"}, // Intel
    {"k10temp", "Tctl"},          // AMD
    {"k10temp", "Tdie"},
    {"zenpower", "Tdie"},
    {"zenpower", nullptr},
    {"k10temp", nullptr},
    {"coretemp", nullptr},
    {"cpu_thermal", nullptr}, // ARM SoCs
    {"soc_thermal", nullptr},
    {"thinkpad", "CPU"},
    {"acpitz", nullptr},
};

} // namespace

PlantMonitor::PlantMonitor(QObject *parent)
    : QObject(parent)
{
    // CPU model name, once
    const auto cpuinfo = QString::fromUtf8(readFile(QStringLiteral("/proc/cpuinfo"), 16 * 1024));
    static const QRegularExpression modelRe(QStringLiteral("^model name\\s*:\\s*(.+)$"),
                                            QRegularExpression::MultilineOption);
    if (const auto m = modelRe.match(cpuinfo); m.hasMatch())
        m_model = m.captured(1).simplified();

    pickSensor();
    readLimit();

    m_timer.setInterval(2000);
    connect(&m_timer, &QTimer::timeout, this, &PlantMonitor::refresh);
    m_timer.start();
    refresh();
}

void PlantMonitor::setInterval(int ms)
{
    ms = std::max(100, ms);
    if (ms == m_timer.interval())
        return;
    m_timer.setInterval(ms);
    Q_EMIT intervalChanged();
}

void PlantMonitor::setRunning(bool running)
{
    if (running == m_timer.isActive())
        return;
    if (running) {
        m_timer.start();
        refresh();
    } else {
        m_timer.stop();
    }
    Q_EMIT runningChanged();
}

void PlantMonitor::setSensorHint(const QString &hint)
{
    if (hint == m_sensorHint)
        return;
    m_sensorHint = hint;
    Q_EMIT sensorHintChanged();
    pickSensor();
    readLimit();
    readTemperature();
    Q_EMIT updated();
}

void PlantMonitor::refresh()
{
    readCpu();
    readFrequency();
    readMemory();
    readTemperature();
    readLoad();
    readUptime();
    Q_EMIT updated();
}

void PlantMonitor::readCpu()
{
    const auto lines = readFile(QStringLiteral("/proc/stat")).split('\n');
    QList<CpuTimes> now;
    for (const auto &line : lines) {
        if (!line.startsWith("cpu"))
            break; // the cpu lines come first
        const auto fields = line.simplified().split(' ');
        if (fields.size() < 5)
            continue;
        CpuTimes t;
        // user nice system idle iowait irq softirq steal (guest is in user)
        for (int i = 1; i < std::min<qsizetype>(fields.size(), 9); ++i)
            t.total += fields[i].toULongLong();
        t.idle = fields[4].toULongLong() + (fields.size() > 5 ? fields[5].toULongLong() : 0);
        now << t;
    }
    if (now.isEmpty())
        return;

    auto usage = [](const CpuTimes &a, const CpuTimes &b) -> qreal {
        const auto dt = b.total - a.total;
        if (b.total <= a.total || dt == 0)
            return 0;
        return std::clamp(1.0 - qreal(b.idle - a.idle) / qreal(dt), 0.0, 1.0);
    };

    if (m_prevTimes.size() == now.size()) {
        m_cpu = usage(m_prevTimes[0], now[0]);
        m_cores.resize(now.size() - 1);
        for (int i = 1; i < now.size(); ++i)
            m_cores[i - 1] = usage(m_prevTimes[i], now[i]);
    } else {
        // first sample (or a core went offline): no delta yet
        m_cores = QList<qreal>(now.size() - 1, 0.0);
    }
    m_prevTimes = now;
}

void PlantMonitor::readFrequency()
{
    // scaling_cur_freq is cheap and per core; average whatever exists
    qreal sum = 0;
    int n = 0;
    for (int i = 0; i < std::max<qsizetype>(1, m_cores.size()); ++i) {
        const auto v = readLine(QStringLiteral("/sys/devices/system/cpu/cpu%1/cpufreq/scaling_cur_freq").arg(i));
        if (v.isEmpty())
            break;
        sum += v.toDouble() / 1000.0; // kHz -> MHz
        ++n;
    }
    m_freq = n ? sum / n : 0;
}

void PlantMonitor::readMemory()
{
    const auto lines = readFile(QStringLiteral("/proc/meminfo")).split('\n');
    double total = 0, avail = 0, swapTotal = 0, swapFree = 0;
    for (const auto &line : lines) {
        const auto fields = line.simplified().split(' ');
        if (fields.size() < 2)
            continue;
        const double kib = fields[1].toDouble() * 1024.0;
        if (fields[0] == "MemTotal:")
            total = kib;
        else if (fields[0] == "MemAvailable:")
            avail = kib;
        else if (fields[0] == "SwapTotal:")
            swapTotal = kib;
        else if (fields[0] == "SwapFree:")
            swapFree = kib;
    }
    m_memTotal = total;
    m_memUsed = std::max(0.0, total - avail);
    m_swapTotal = swapTotal;
    m_swapUsed = std::max(0.0, swapTotal - swapFree);
}

void PlantMonitor::pickSensor()
{
    m_tempPath.clear();
    m_sensorName.clear();

    // an explicit path wins
    if (m_sensorHint.startsWith(QLatin1Char('/'))) {
        if (QFileInfo::exists(m_sensorHint)) {
            m_tempPath = m_sensorHint;
            m_sensorName = m_sensorHint;
        }
        return;
    }

    struct Input {
        QString chip, label, path;
    };
    QList<Input> inputs;
    const QDir hwmon(QStringLiteral("/sys/class/hwmon"));
    for (const auto &dev : hwmon.entryList(QDir::Dirs | QDir::System | QDir::NoDotAndDotDot, QDir::Name)) {
        const auto base = hwmon.filePath(dev);
        const auto chip = readLine(base + QStringLiteral("/name"));
        const QDir d(base);
        auto temps = d.entryList({QStringLiteral("temp*_input")}, QDir::Files | QDir::System);
        // temp1, temp2, ... temp10 in numeric order
        std::sort(temps.begin(), temps.end(), [](const QString &a, const QString &b) {
            return a.mid(4).toInt() < b.mid(4).toInt();
        });
        for (const auto &t : temps) {
            const auto stem = t.left(t.size() - 6); // strip "_input"
            inputs << Input{chip, readLine(base + QLatin1Char('/') + stem + QStringLiteral("_label")),
                            base + QLatin1Char('/') + t};
        }
    }

    auto match = [&](const QString &chip, const QString &label) -> bool {
        for (const auto &in : inputs) {
            if (in.chip != chip || (!label.isEmpty() && in.label != label))
                continue;
            m_tempPath = in.path;
            m_sensorName = in.label.isEmpty() ? chip : chip + QLatin1Char('/') + in.label;
            return true;
        }
        return false;
    };

    if (!m_sensorHint.isEmpty()) {
        const auto slash = m_sensorHint.indexOf(QLatin1Char('/'));
        const auto chip = slash < 0 ? m_sensorHint : m_sensorHint.left(slash);
        const auto label = slash < 0 ? QString() : m_sensorHint.mid(slash + 1);
        if (match(chip, label))
            return;
    }
    for (const auto &rule : CpuSensors)
        if (match(QString::fromLatin1(rule.chip), rule.label ? QString::fromLatin1(rule.label) : QString()))
            return;

    // no hwmon CPU chip: try the thermal zones
    const QDir thermal(QStringLiteral("/sys/class/thermal"));
    for (const auto &zone : thermal.entryList({QStringLiteral("thermal_zone*")}, QDir::Dirs | QDir::System)) {
        const auto type = readLine(thermal.filePath(zone) + QStringLiteral("/type"));
        if (type == QLatin1String("x86_pkg_temp") || type.contains(QLatin1String("cpu"), Qt::CaseInsensitive)) {
            m_tempPath = thermal.filePath(zone) + QStringLiteral("/temp");
            m_sensorName = type;
            return;
        }
    }
}

// Only temp*_crit: temp*_max is not a limit everywhere (k10temp reports a
// fixed 70 °C there).
void PlantMonitor::readLimit()
{
    m_tempLimit = 0;
    const QLatin1String suffix("_input");
    if (!m_tempPath.endsWith(suffix))
        return;
    bool ok = false;
    const auto milli = readLine(m_tempPath.chopped(suffix.size()) + QStringLiteral("_crit")).toDouble(&ok);
    // ignore the nonsense some chips report
    if (ok && milli >= 60000 && milli <= 125000)
        m_tempLimit = milli / 1000.0;
}

void PlantMonitor::readTemperature()
{
    if (m_tempPath.isEmpty())
        return;
    bool ok = false;
    const auto milli = readLine(m_tempPath).toDouble(&ok);
    if (ok)
        m_temp = milli / 1000.0;
}

void PlantMonitor::readLoad()
{
    // "0.52 0.58 0.59 2/1234 56789"
    const auto f = readLine(QStringLiteral("/proc/loadavg")).split(QLatin1Char(' '));
    if (f.size() < 4)
        return;
    for (int i = 0; i < 3; ++i)
        m_load[i] = f[i].toDouble();
    m_procs = f[3].section(QLatin1Char('/'), 1).toInt();
}

void PlantMonitor::readUptime()
{
    m_uptime = readLine(QStringLiteral("/proc/uptime")).section(QLatin1Char(' '), 0, 0).toDouble();
}
