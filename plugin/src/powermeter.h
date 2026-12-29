// plugin/src/powermeter.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// How much power the machine is drawing, in watts, from whatever it will
// tell an ordinary user:
//
//   battery  a discharging battery's power_now (or current x voltage): the
//            whole machine, and the best reading there is
//   psys     RAPL's platform zone: the whole machine too, where the firmware
//            has one
//   package  RAPL's CPU package zones (plus a GPU's own power sensor): the
//            processor only, so less than the wall draw
//   gpu      a GPU's power sensor alone
//
// RAPL's energy counters (/sys/class/powercap/*/energy_uj) are readable by
// root alone on most systems, since kernel 5.10; a zone that can't be read
// is left out. So on mains, with no readable RAPL, there is no reading:
// `watts` is -1 and `source` empty. A charging battery's power_now is what
// goes into it, not what the machine draws, and is given as `chargeWatts`.
//
//   parts  [{ name, watts }]: each RAPL zone and GPU sensor that reads
//
// `energy` and `energyFull` are what the machine's batteries hold and can
// hold, in watt-hours, read with the watts: the two together say how long
// is left at the draw of this moment. -1 where no battery says.
class PowerMeter : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)
    Q_PROPERTY(int interval READ interval WRITE setInterval NOTIFY intervalChanged)
    // some source exists, even if it has no reading just now
    Q_PROPERTY(bool available READ available NOTIFY updated)
    Q_PROPERTY(double watts READ watts NOTIFY updated)
    Q_PROPERTY(QString source READ source NOTIFY updated)
    Q_PROPERTY(bool hasBattery READ hasBattery NOTIFY updated)
    Q_PROPERTY(bool charging READ charging NOTIFY updated)
    Q_PROPERTY(double chargeWatts READ chargeWatts NOTIFY updated)
    Q_PROPERTY(double energy READ energy NOTIFY updated)
    Q_PROPERTY(double energyFull READ energyFull NOTIFY updated)
    Q_PROPERTY(QVariantList parts READ parts NOTIFY updated)
    // where sysfs is (a rig points it at files of its own)
    Q_PROPERTY(QString sys READ sys WRITE setSys NOTIFY sysChanged)

public:
    explicit PowerMeter(QObject *parent = nullptr);

    bool running() const { return m_timer.isActive(); }
    void setRunning(bool running);
    int interval() const { return m_timer.interval(); }
    void setInterval(int ms);

    bool available() const { return m_available; }
    double watts() const { return m_watts; }
    QString source() const { return m_source; }
    bool hasBattery() const { return m_hasBattery; }
    bool charging() const { return m_charging; }
    double chargeWatts() const { return m_chargeWatts; }
    double energy() const { return m_energy; }
    double energyFull() const { return m_energyFull; }
    QVariantList parts() const { return m_parts; }
    QString sys() const { return m_sys; }
    void setSys(const QString &sys);

    Q_INVOKABLE void refresh();

Q_SIGNALS:
    void runningChanged();
    void intervalChanged();
    void sysChanged();
    void updated();

private:
    struct Zone {
        QString path;
        QString name;
        bool top = false;
        double range = 0; // max_energy_range_uj: where the counter wraps
        double last = -1;
        double watts = -1;
    };

    void findZones();

    QTimer m_timer;
    QElapsedTimer m_clock;
    qint64 m_lastMs = -1;
    QList<Zone> m_zones;
    bool m_zonesFound = false;
    QString m_sys = QStringLiteral("/sys");

    bool m_available = false;
    double m_watts = -1;
    QString m_source;
    bool m_hasBattery = false;
    bool m_charging = false;
    double m_chargeWatts = 0;
    double m_energy = -1;
    double m_energyFull = -1;
    QVariantList m_parts;
};
