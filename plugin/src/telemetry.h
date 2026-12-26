// plugin/src/telemetry.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// The plant's auxiliary instrumentation, for the dashboard: network
// throughput, filesystems and GPUs. Polls only while `running`.
//
//   rxRate / txRate  bytes per second over the physical network interfaces
//                    (virtual ones, VPN tunnels and bridges, would count the
//                    same traffic twice)
//   disks            [{ mount, device, fs, size, used }] for real filesystems,
//                    one entry per device
//   gpus             [{ id, boot, vendor, name, state, busy, temp, vramUsed,
//                    vramTotal }]; busy / temp are -1 when unknown. `boot`
//                    is the one the firmware brought the screen up on. `state`
//                    is "active" or "standby": a runtime-suspended GPU isn't
//                    read at all, since reading would wake it (and a laptop's
//                    dGPU would stay up, draining the battery). NVIDIA cards
//                    are queried through nvidia-smi, at most every
//                    `nvidiaInterval` ms, so the card can still suspend
//                    between queries. An Intel (xe) card's busy is the share
//                    of the interval its busiest GT was awake (sysfs idle
//                    time). With crit-gpu-sampler (helper/, CAP_PERFMON)
//                    running, it also has `engines` (render,
//                    copy, video, enhance, compute: percent busy, -1 for
//                    none), `mhz`, and `offCoreWatts` (the chip's package
//                    less its cores and memory: the GPU with the uncore;
//                    -1 unknown). `sampling` is true until there are two
//                    idle readings to compare. An awake NVIDIA card has
//                    also what nvidia-smi says of its `memBusy` (percent),
//                    `mhz`, `memMhz`, `watts` and `fan` (percent), -1 for
//                    what the card does not tell.
//   helpersOnly      only what nvidia-smi and crit-gpu-sampler say, for the
//                    parameter display (services/Sysmon.qml),
//                    which reads the rest by itself: no network, no disks,
//                    and nothing of a card in sysfs but whether it is awake
//   tree             where /sys is, for a check that brings its own
class Telemetry : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)
    Q_PROPERTY(int interval READ interval WRITE setInterval NOTIFY intervalChanged)
    Q_PROPERTY(int nvidiaInterval READ nvidiaInterval WRITE setNvidiaInterval NOTIFY intervalChanged)
    Q_PROPERTY(bool helpersOnly READ helpersOnly WRITE setHelpersOnly NOTIFY sourceChanged)
    Q_PROPERTY(QString tree READ tree WRITE setTree NOTIFY sourceChanged)
    Q_PROPERTY(double rxRate READ rxRate NOTIFY updated)
    Q_PROPERTY(double txRate READ txRate NOTIFY updated)
    Q_PROPERTY(double rxTotal READ rxTotal NOTIFY updated)
    Q_PROPERTY(double txTotal READ txTotal NOTIFY updated)
    Q_PROPERTY(QVariantList disks READ disks NOTIFY updated)
    Q_PROPERTY(QVariantList gpus READ gpus NOTIFY updated)

public:
    explicit Telemetry(QObject *parent = nullptr);

    bool running() const { return m_timer.isActive(); }
    void setRunning(bool running);
    int interval() const { return m_timer.interval(); }
    void setInterval(int ms);
    int nvidiaInterval() const { return m_nvidiaInterval; }
    void setNvidiaInterval(int ms);

    bool helpersOnly() const { return m_helpersOnly; }
    void setHelpersOnly(bool only);
    QString tree() const { return m_tree; }
    void setTree(const QString &tree);

    double rxRate() const { return m_rxRate; }
    double txRate() const { return m_txRate; }
    double rxTotal() const { return m_rxTotal; }
    double txTotal() const { return m_txTotal; }
    QVariantList disks() const { return m_disks; }
    QVariantList gpus() const { return m_gpus; }

    // sample now, without waiting for the timer
    Q_INVOKABLE void refresh();

Q_SIGNALS:
    void runningChanged();
    void intervalChanged();
    void sourceChanged();
    void updated();

private:
    void sampleNetwork();
    void sampleDisks();
    void sampleGpus();
    void queryNvidia(const QString &busId);
    void startSampler();
    void stopSampler();

    struct NvidiaReading {
        QString name;
        double busy = -1;
        double temp = -1;
        double vramUsed = 0;
        double vramTotal = 0;
        double memBusy = -1;
        double mhz = -1;
        double memMhz = -1;
        double watts = -1;
        double fan = -1;
    };

    bool m_helpersOnly = false;
    QString m_tree;
    QTimer m_timer;
    QElapsedTimer m_clock;
    qint64 m_lastNetMs = -1;
    double m_lastRx = 0;
    double m_lastTx = 0;
    double m_rxRate = 0;
    double m_txRate = 0;
    double m_rxTotal = 0;
    double m_txTotal = 0;
    QVariantList m_disks;
    QVariantList m_gpus;

    int m_nvidiaInterval = 10000;
    QHash<QString, NvidiaReading> m_nvidia;  // by PCI bus id
    QHash<QString, qint64> m_nvidiaAsked;    // when each was last queried
    QProcess *m_nvidiaProc = nullptr;

    // crit-gpu-sampler, while running: its last line, and when it came
    QProcess *m_sampler = nullptr;
    bool m_samplerFailed = false;
    QVariantMap m_sampled;
    qint64 m_sampledAt = -1;
    // each Intel GT's idle_residency_ms and when it was read
    QHash<QString, QPair<double, double>> m_gtIdle;
};
