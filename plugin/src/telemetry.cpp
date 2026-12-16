// SPDX-License-Identifier: GPL-3.0-only
#include "telemetry.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSet>
#include <QStandardPaths>
#include <QVariantMap>

#include <sys/statvfs.h>

#include <algorithm>

namespace {
QByteArray readFile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return f.readAll().trimmed();
}

double readNumber(const QString &path, double fallback = -1)
{
    bool ok = false;
    const double v = readFile(path).toDouble(&ok);
    return ok ? v : fallback;
}

// filesystems worth a gauge; the rest are virtual or pseudo
const QSet<QString> RealFs = {
    QStringLiteral("ext2"), QStringLiteral("ext3"), QStringLiteral("ext4"),
    QStringLiteral("btrfs"), QStringLiteral("xfs"), QStringLiteral("f2fs"),
    QStringLiteral("zfs"), QStringLiteral("bcachefs"), QStringLiteral("vfat"),
    QStringLiteral("exfat"), QStringLiteral("ntfs"), QStringLiteral("ntfs3"),
};

// /proc/mounts escapes spaces and the like as octal (\040)
QString unescapeMount(const QByteArray &s)
{
    QByteArray out;
    for (int i = 0; i < s.size(); ++i) {
        if (s[i] == '\\' && i + 3 < s.size()) {
            bool ok = false;
            const int c = s.mid(i + 1, 3).toInt(&ok, 8);
            if (ok) {
                out += char(c);
                i += 3;
                continue;
            }
        }
        out += s[i];
    }
    return QString::fromUtf8(out);
}
} // namespace

Telemetry::Telemetry(QObject *parent)
    : QObject(parent)
{
    m_clock.start();
    m_timer.setInterval(2000);
    connect(&m_timer, &QTimer::timeout, this, &Telemetry::refresh);
}

void Telemetry::setRunning(bool running)
{
    if (running == m_timer.isActive())
        return;
    if (running) {
        m_lastNetMs = -1; // a stale baseline would give a bogus first rate
        refresh();
        m_timer.start();
    } else {
        m_timer.stop();
    }
    Q_EMIT runningChanged();
}

void Telemetry::setInterval(int ms)
{
    ms = qMax(250, ms);
    if (ms == m_timer.interval())
        return;
    m_timer.setInterval(ms);
    Q_EMIT intervalChanged();
}

void Telemetry::setNvidiaInterval(int ms)
{
    ms = qMax(1000, ms);
    if (ms == m_nvidiaInterval)
        return;
    m_nvidiaInterval = ms;
    Q_EMIT intervalChanged();
}

void Telemetry::refresh()
{
    sampleNetwork();
    sampleDisks();
    sampleGpus();
    Q_EMIT updated();
}

void Telemetry::sampleNetwork()
{
    QFile f(QStringLiteral("/proc/net/dev"));
    if (!f.open(QIODevice::ReadOnly))
        return;

    double rx = 0, tx = 0;
    const auto lines = f.readAll().split('\n');
    for (const auto &raw : lines) {
        const int colon = raw.indexOf(':');
        if (colon < 0)
            continue;
        const QString iface = QString::fromUtf8(raw.left(colon).trimmed());
        // physical interfaces only: they have a backing device
        if (!QFileInfo::exists(QStringLiteral("/sys/class/net/%1/device").arg(iface)))
            continue;
        const auto fields = raw.mid(colon + 1).simplified().split(' ');
        if (fields.size() < 9)
            continue;
        rx += fields[0].toDouble();
        tx += fields[8].toDouble();
    }

    const qint64 now = m_clock.elapsed();
    if (m_lastNetMs >= 0 && now > m_lastNetMs) {
        const double dt = (now - m_lastNetMs) / 1000.0;
        // counters reset (interface replugged): skip a sample, don't go negative
        m_rxRate = rx >= m_lastRx ? (rx - m_lastRx) / dt : 0;
        m_txRate = tx >= m_lastTx ? (tx - m_lastTx) / dt : 0;
    }
    m_lastNetMs = now;
    m_lastRx = rx;
    m_lastTx = tx;
    m_rxTotal = rx;
    m_txTotal = tx;
}

void Telemetry::sampleDisks()
{
    QFile f(QStringLiteral("/proc/self/mounts"));
    if (!f.open(QIODevice::ReadOnly))
        return;

    // one entry per device, under its shortest mount point (btrfs subvolumes
    // and bind mounts all share the device)
    QHash<QString, QVariantMap> byDevice;
    const auto lines = f.readAll().split('\n');
    for (const auto &line : lines) {
        const auto parts = line.split(' ');
        if (parts.size() < 3)
            continue;
        const QString device = unescapeMount(parts[0]);
        const QString mount = unescapeMount(parts[1]);
        const QString fs = QString::fromUtf8(parts[2]);
        if (!device.startsWith(QLatin1String("/dev/")) || !RealFs.contains(fs))
            continue;
        if (byDevice.contains(device) && byDevice[device][QStringLiteral("mount")].toString().size() <= mount.size())
            continue;

        struct statvfs st;
        if (statvfs(mount.toLocal8Bit().constData(), &st) != 0 || st.f_blocks == 0)
            continue;
        const double size = double(st.f_blocks) * st.f_frsize;
        const double used = double(st.f_blocks - st.f_bfree) * st.f_frsize;
        byDevice[device] = QVariantMap{
            {QStringLiteral("mount"), mount},
            {QStringLiteral("device"), device},
            {QStringLiteral("fs"), fs},
            {QStringLiteral("size"), size},
            {QStringLiteral("used"), used},
        };
    }

    QList<QVariantMap> list = byDevice.values();
    std::sort(list.begin(), list.end(), [](const QVariantMap &a, const QVariantMap &b) {
        return a[QStringLiteral("mount")].toString() < b[QStringLiteral("mount")].toString();
    });
    m_disks.clear();
    for (const auto &m : list)
        m_disks << m;
}

void Telemetry::sampleGpus()
{
    const QString base = QStringLiteral("/sys/bus/pci/devices");
    const auto devices = QDir(base).entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System);

    m_gpus.clear();
    const qint64 now = m_clock.elapsed();
    for (const auto &id : devices) {
        const QString dir = base + QLatin1Char('/') + id;
        const QByteArray cls = readFile(dir + QStringLiteral("/class"));
        // VGA (0x0300), 3D (0x0302) and other display controllers (0x0380)
        if (!cls.startsWith("0x0300") && !cls.startsWith("0x0302") && !cls.startsWith("0x0380"))
            continue;

        const QByteArray vendorId = readFile(dir + QStringLiteral("/vendor"));
        const QString status = QString::fromUtf8(readFile(dir + QStringLiteral("/power/runtime_status")));
        const bool asleep = status == QLatin1String("suspended") || status == QLatin1String("suspending");

        QVariantMap gpu{
            {QStringLiteral("id"), id},
            {QStringLiteral("boot"), readFile(dir + QStringLiteral("/boot_vga")).trimmed() == "1"},
            {QStringLiteral("state"), asleep ? QStringLiteral("standby") : QStringLiteral("active")},
            {QStringLiteral("busy"), -1.0},
            {QStringLiteral("temp"), -1.0},
            {QStringLiteral("vramUsed"), 0.0},
            {QStringLiteral("vramTotal"), 0.0},
        };

        if (vendorId == "0x1002") {
            gpu[QStringLiteral("vendor")] = QStringLiteral("amd");
            gpu[QStringLiteral("name")] = QStringLiteral("RADEON");
            if (!asleep) {
                gpu[QStringLiteral("busy")] = readNumber(dir + QStringLiteral("/gpu_busy_percent"));
                gpu[QStringLiteral("vramUsed")] = readNumber(dir + QStringLiteral("/mem_info_vram_used"), 0);
                gpu[QStringLiteral("vramTotal")] = readNumber(dir + QStringLiteral("/mem_info_vram_total"), 0);
                const auto hw = QDir(dir + QStringLiteral("/hwmon")).entryList({QStringLiteral("hwmon*")}, QDir::Dirs);
                if (!hw.isEmpty()) {
                    const double milli = readNumber(dir + QStringLiteral("/hwmon/") + hw.first() + QStringLiteral("/temp1_input"));
                    if (milli >= 0)
                        gpu[QStringLiteral("temp")] = milli / 1000.0;
                }
            }
        } else if (vendorId == "0x10de") {
            gpu[QStringLiteral("vendor")] = QStringLiteral("nvidia");
            const auto known = m_nvidia.value(id);
            gpu[QStringLiteral("name")] = known.name.isEmpty() ? QStringLiteral("NVIDIA") : known.name;
            if (!asleep) {
                if (now - m_nvidiaAsked.value(id, -m_nvidiaInterval) >= m_nvidiaInterval)
                    queryNvidia(id);
                gpu[QStringLiteral("busy")] = known.busy;
                gpu[QStringLiteral("temp")] = known.temp;
                gpu[QStringLiteral("vramUsed")] = known.vramUsed;
                gpu[QStringLiteral("vramTotal")] = known.vramTotal;
            }
        } else if (vendorId == "0x8086") {
            // i915 / xe publish no utilisation in sysfs
            gpu[QStringLiteral("vendor")] = QStringLiteral("intel");
            gpu[QStringLiteral("name")] = QStringLiteral("INTEL");
        } else {
            gpu[QStringLiteral("vendor")] = QString::fromUtf8(vendorId);
            gpu[QStringLiteral("name")] = QStringLiteral("GPU");
        }
        m_gpus << gpu;
    }
}

void Telemetry::queryNvidia(const QString &busId)
{
    if (m_nvidiaProc)
        return; // one query at a time
    const QString exe = QStandardPaths::findExecutable(QStringLiteral("nvidia-smi"));
    if (exe.isEmpty())
        return;

    m_nvidiaAsked[busId] = m_clock.elapsed();
    m_nvidiaProc = new QProcess(this);
    connect(m_nvidiaProc, &QProcess::finished, this, [this, busId](int code, QProcess::ExitStatus) {
        const QByteArray out = m_nvidiaProc->readAllStandardOutput().trimmed();
        m_nvidiaProc->deleteLater();
        m_nvidiaProc = nullptr;
        if (code != 0 || out.isEmpty())
            return;
        // name, utilization.gpu, temperature.gpu, memory.used, memory.total
        const auto f = out.split('\n').first().split(',');
        if (f.size() < 5)
            return;
        NvidiaReading r;
        r.name = QString::fromUtf8(f[0].trimmed()).toUpper().remove(QStringLiteral("NVIDIA ")).remove(QStringLiteral("GEFORCE "));
        bool ok = false;
        r.busy = f[1].trimmed().toDouble(&ok);
        if (!ok)
            r.busy = -1;
        r.temp = f[2].trimmed().toDouble(&ok);
        if (!ok)
            r.temp = -1;
        r.vramUsed = f[3].trimmed().toDouble() * 1024 * 1024;
        r.vramTotal = f[4].trimmed().toDouble() * 1024 * 1024;
        m_nvidia[busId] = r;
    });
    // didn't start at all: `finished` won't come, so let the next query run
    connect(m_nvidiaProc, &QProcess::errorOccurred, this, [this](QProcess::ProcessError err) {
        if (err != QProcess::FailedToStart || !m_nvidiaProc)
            return;
        m_nvidiaProc->deleteLater();
        m_nvidiaProc = nullptr;
    });
    m_nvidiaProc->start(exe, {
        QStringLiteral("--id=") + busId,
        QStringLiteral("--query-gpu=name,utilization.gpu,temperature.gpu,memory.used,memory.total"),
        QStringLiteral("--format=csv,noheader,nounits"),
    });
}
