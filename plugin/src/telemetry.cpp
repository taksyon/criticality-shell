// plugin/src/telemetry.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "telemetry.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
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
        m_samplerFailed = false;
        m_gtIdle.clear();
        m_timer.start();
        refresh();
    } else {
        m_timer.stop();
        stopSampler();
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

void Telemetry::setHelpersOnly(bool only)
{
    if (only == m_helpersOnly)
        return;
    m_helpersOnly = only;
    Q_EMIT sourceChanged();
}

void Telemetry::setTree(const QString &tree)
{
    if (tree == m_tree)
        return;
    m_tree = tree;
    m_nvidia.clear();
    m_nvidiaAsked.clear();
    m_gpus.clear();
    Q_EMIT sourceChanged();
}

void Telemetry::refresh()
{
    if (!m_helpersOnly) {
        sampleNetwork();
        sampleDisks();
    }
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
    const QString base = m_tree + QStringLiteral("/sys/bus/pci/devices");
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
            if (!asleep && !m_helpersOnly) {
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
                // (for the parameter display, which asks for more: a card
                // that may sleep still gets the room to)
                const bool rests = m_helpersOnly && readFile(dir + QStringLiteral("/power/control")) == "auto";
                const int every = rests ? qMax(10000, m_nvidiaInterval) : m_nvidiaInterval;
                if (now - m_nvidiaAsked.value(id, -every) >= every)
                    queryNvidia(id);
                gpu[QStringLiteral("busy")] = known.busy;
                gpu[QStringLiteral("temp")] = known.temp;
                gpu[QStringLiteral("vramUsed")] = known.vramUsed;
                gpu[QStringLiteral("vramTotal")] = known.vramTotal;
                gpu[QStringLiteral("memBusy")] = known.memBusy;
                gpu[QStringLiteral("mhz")] = known.mhz;
                gpu[QStringLiteral("memMhz")] = known.memMhz;
                gpu[QStringLiteral("watts")] = known.watts;
                gpu[QStringLiteral("fan")] = known.fan;
            }
        } else if (vendorId == "0x8086") {
            // i915 / xe publish no utilisation in sysfs; the sampler reads
            // the driver's own counters, given the capability
            gpu[QStringLiteral("vendor")] = QStringLiteral("intel");
            gpu[QStringLiteral("name")] = QStringLiteral("INTEL");
            if (!asleep) {
                // Load: the share of the interval the busiest GT was awake,
                // from its idle time (sysfs, no privilege, and reading it
                // doesn't wake the GT). Awake isn't quite working, so it
                // reads a little high, but it never keeps the GPU up.
                double busy = -1;
                const auto tiles = m_helpersOnly ? QStringList() : QDir(dir).entryList({QStringLiteral("tile*")}, QDir::Dirs);
                for (const auto &tile : tiles) {
                    const auto gts = QDir(dir + QLatin1Char('/') + tile).entryList({QStringLiteral("gt*")}, QDir::Dirs);
                    for (const auto &gt : gts) {
                        const QString path = dir + QLatin1Char('/') + tile + QLatin1Char('/') + gt + QStringLiteral("/gtidle/idle_residency_ms");
                        const double idle = readNumber(path);
                        if (idle < 0)
                            continue;
                        const auto last = m_gtIdle.value(path, {-1, -1});
                        m_gtIdle[path] = {idle, double(now)};
                        const double span = now - last.second;
                        if (last.first < 0 || span <= 0 || idle < last.first)
                            continue;
                        busy = qMax(busy, qBound(0.0, 100.0 * (1.0 - (idle - last.first) / span), 100.0));
                    }
                }
                gpu[QStringLiteral("busy")] = busy;
                // the first sample has nothing to compare with
                gpu[QStringLiteral("sampling")] = busy < 0;

                // the breakdown by engine, the clock and the power: from
                // crit-gpu-sampler, given the capability
                startSampler();
                // a reading more than three intervals old is no reading
                const bool fresh = m_sampledAt >= 0 && now - m_sampledAt <= 3 * qMax(500, m_timer.interval());
                const auto cards = m_sampled.value(QStringLiteral("cards")).toList();
                for (const auto &v : cards) {
                    const auto card = v.toMap();
                    if (!fresh || card.value(QStringLiteral("card")).toString() != id)
                        continue;
                    gpu[QStringLiteral("mhz")] = card.value(QStringLiteral("mhz")).toDouble();
                    QVariantMap engines;
                    for (const auto *k : {"render", "copy", "video", "enhance", "compute"})
                        engines[QLatin1String(k)] = card.value(QLatin1String(k), -1.0).toDouble();
                    gpu[QStringLiteral("engines")] = engines;
                    const double pkg = m_sampled.value(QStringLiteral("pkg"), -1.0).toDouble();
                    const double cores = m_sampled.value(QStringLiteral("cores"), -1.0).toDouble();
                    const double ram = m_sampled.value(QStringLiteral("ram"), -1.0).toDouble();
                    gpu[QStringLiteral("offCoreWatts")] = pkg >= 0 && cores >= 0 ? qMax(0.0, pkg - cores - qMax(0.0, ram)) : -1.0;
                }
            }
        } else {
            gpu[QStringLiteral("vendor")] = QString::fromUtf8(vendorId);
            gpu[QStringLiteral("name")] = QStringLiteral("GPU");
        }
        m_gpus << gpu;
    }
}

// crit-gpu-sampler (helper/) prints a JSON line every interval while it
// runs. It is started on the first sample that finds an awake Intel card
// and stopped with the page; it holds the card awake while it runs. One
// that can't run (no capability, not installed) isn't tried again until
// the page opens again.
void Telemetry::startSampler()
{
    if (m_sampler || m_samplerFailed || !m_tree.isEmpty())
        return;
    QString exe = QStringLiteral("/run/wrappers/bin/crit-gpu-sampler");
    if (!QFileInfo(exe).isExecutable())
        exe = QStandardPaths::findExecutable(QStringLiteral("crit-gpu-sampler"));
    if (exe.isEmpty()) {
        m_samplerFailed = true;
        return;
    }
    m_sampler = new QProcess(this);
    m_sampler->setProcessChannelMode(QProcess::SeparateChannels);
    m_sampler->setStandardErrorFile(QProcess::nullDevice());
    connect(m_sampler, &QProcess::readyReadStandardOutput, this, [this] {
        while (m_sampler && m_sampler->canReadLine()) {
            const auto doc = QJsonDocument::fromJson(m_sampler->readLine());
            if (doc.isObject()) {
                m_sampled = doc.object().toVariantMap();
                m_sampledAt = m_clock.elapsed();
            }
        }
    });
    const auto gone = [this] {
        if (!m_sampler)
            return;
        m_samplerFailed = true;
        m_sampler->deleteLater();
        m_sampler = nullptr;
    };
    connect(m_sampler, &QProcess::finished, this, gone);
    connect(m_sampler, &QProcess::errorOccurred, this, [gone](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            gone();
    });
    m_sampler->start(exe, {QString::number(qMax(500, m_timer.interval()))});
}

void Telemetry::stopSampler()
{
    m_sampled.clear();
    m_sampledAt = -1;
    if (!m_sampler)
        return;
    QProcess *p = m_sampler;
    m_sampler = nullptr;
    p->disconnect(this);
    connect(p, &QProcess::finished, p, &QObject::deleteLater);
    p->kill();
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
        // the fields asked for below, in their order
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
        // ("[N/A]" for what this card does not tell)
        double *const more[] = {&r.memBusy, &r.mhz, &r.memMhz, &r.watts, &r.fan};
        for (int i = 0; i < 5 && 5 + i < f.size(); ++i) {
            const double v = f[5 + i].trimmed().toDouble(&ok);
            *more[i] = ok ? v : -1;
        }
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
        QStringLiteral("--query-gpu=name,utilization.gpu,temperature.gpu,memory.used,memory.total,utilization.memory,clocks.gr,clocks.mem,power.draw,fan.speed"),
        QStringLiteral("--format=csv,noheader,nounits"),
    });
}
