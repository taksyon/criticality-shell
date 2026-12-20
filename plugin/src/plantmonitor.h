// plugin/src/plantmonitor.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QCoreApplication>
#include <QList>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

// System instrumentation for the "core monitor": CPU load, memory, CPU
// temperature, load average and uptime, read straight from /proc and /sys
// on a timer. Everything updates together and emits `updated()` once.
//
// The shell maps these onto reactor readings (thermal power = CPU, core
// outlet = temperature, primary pressure = memory), but the values here are
// plain units: fractions 0..1, bytes, degrees Celsius, seconds.
class PlantMonitor : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int interval READ interval WRITE setInterval NOTIFY intervalChanged)
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)
    // A hwmon sensor to prefer, as "<chip name>" or "<chip name>/<label>"
    // (e.g. "coretemp/Package id 0", "k10temp/Tctl"), or an absolute path to
    // a temp*_input file. Empty: pick the CPU package sensor automatically.
    Q_PROPERTY(QString sensorHint READ sensorHint WRITE setSensorHint NOTIFY sensorHintChanged)

    Q_PROPERTY(qreal cpuUsage READ cpuUsage NOTIFY updated)
    // the shell's own process (the one this plugin is loaded in)
    Q_PROPERTY(qint64 shellPid READ shellPid CONSTANT)
    Q_PROPERTY(QList<qreal> coreUsage READ coreUsage NOTIFY updated)
    Q_PROPERTY(int coreCount READ coreCount NOTIFY updated)
    Q_PROPERTY(qreal cpuFrequency READ cpuFrequency NOTIFY updated) // MHz, average
    Q_PROPERTY(QString cpuModel READ cpuModel CONSTANT)

    Q_PROPERTY(double memTotal READ memTotal NOTIFY updated) // bytes
    Q_PROPERTY(double memUsed READ memUsed NOTIFY updated)
    Q_PROPERTY(qreal memUsage READ memUsage NOTIFY updated)
    Q_PROPERTY(double swapTotal READ swapTotal NOTIFY updated)
    Q_PROPERTY(double swapUsed READ swapUsed NOTIFY updated)
    Q_PROPERTY(qreal swapUsage READ swapUsage NOTIFY updated)

    Q_PROPERTY(bool hasTemperature READ hasTemperature NOTIFY updated)
    Q_PROPERTY(qreal temperature READ temperature NOTIFY updated) // °C
    Q_PROPERTY(QString sensor READ sensor NOTIFY updated)        // what was picked
    // The sensor's own critical limit in °C (hwmon temp*_crit: the CPU's
    // Tjmax on coretemp, where it starts to throttle). 0 when the sensor
    // doesn't report one.
    Q_PROPERTY(qreal temperatureLimit READ temperatureLimit NOTIFY updated)

    Q_PROPERTY(qreal load1 READ load1 NOTIFY updated)
    Q_PROPERTY(qreal load5 READ load5 NOTIFY updated)
    Q_PROPERTY(qreal load15 READ load15 NOTIFY updated)
    Q_PROPERTY(int processes READ processes NOTIFY updated)
    Q_PROPERTY(double uptime READ uptime NOTIFY updated) // seconds

public:
    explicit PlantMonitor(QObject *parent = nullptr);

    int interval() const { return m_timer.interval(); }
    void setInterval(int ms);
    bool running() const { return m_timer.isActive(); }
    void setRunning(bool running);
    QString sensorHint() const { return m_sensorHint; }
    void setSensorHint(const QString &hint);

    qreal cpuUsage() const { return m_cpu; }
    QList<qreal> coreUsage() const { return m_cores; }
    static qint64 shellPid() { return QCoreApplication::applicationPid(); }
    int coreCount() const { return m_cores.size(); }
    qreal cpuFrequency() const { return m_freq; }
    QString cpuModel() const { return m_model; }

    double memTotal() const { return m_memTotal; }
    double memUsed() const { return m_memUsed; }
    qreal memUsage() const { return m_memTotal > 0 ? m_memUsed / m_memTotal : 0; }
    double swapTotal() const { return m_swapTotal; }
    double swapUsed() const { return m_swapUsed; }
    qreal swapUsage() const { return m_swapTotal > 0 ? m_swapUsed / m_swapTotal : 0; }

    bool hasTemperature() const { return !m_tempPath.isEmpty(); }
    qreal temperature() const { return m_temp; }
    QString sensor() const { return m_sensorName; }
    qreal temperatureLimit() const { return m_tempLimit; }

    qreal load1() const { return m_load[0]; }
    qreal load5() const { return m_load[1]; }
    qreal load15() const { return m_load[2]; }
    int processes() const { return m_procs; }
    double uptime() const { return m_uptime; }

    // Read everything now instead of waiting for the next tick.
    Q_INVOKABLE void refresh();

Q_SIGNALS:
    void updated();
    void intervalChanged();
    void runningChanged();
    void sensorHintChanged();

private:
    struct CpuTimes {
        quint64 idle = 0;
        quint64 total = 0;
    };

    void readCpu();
    void readFrequency();
    void readMemory();
    void readTemperature();
    void readLoad();
    void readUptime();
    void pickSensor();
    void readLimit();

    QTimer m_timer;
    QString m_sensorHint;

    QList<CpuTimes> m_prevTimes; // [0] = aggregate, then one per core
    qreal m_cpu = 0;
    QList<qreal> m_cores;
    qreal m_freq = 0;
    QString m_model;

    double m_memTotal = 0, m_memUsed = 0, m_swapTotal = 0, m_swapUsed = 0;

    QString m_tempPath;
    QString m_sensorName;
    qreal m_temp = 0;
    qreal m_tempLimit = 0;

    qreal m_load[3] = {0, 0, 0};
    int m_procs = 0;
    double m_uptime = 0;
};
