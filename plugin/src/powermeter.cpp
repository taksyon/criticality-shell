// plugin/src/powermeter.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "powermeter.h"

#include <QDir>
#include <QFile>
#include <QVariantMap>

#include <algorithm>

namespace {

QByteArray slurp(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return f.read(256).trimmed();
}

// a sysfs number, or -1 when the file is missing or unreadable
double number(const QString &path)
{
    const QByteArray raw = slurp(path);
    if (raw.isEmpty())
        return -1;
    bool ok = false;
    const double v = raw.toDouble(&ok);
    return ok ? v : -1;
}

QVariantMap part(const QString &name, double watts)
{
    QVariantMap m;
    m.insert(QStringLiteral("name"), name);
    m.insert(QStringLiteral("watts"), watts);
    return m;
}

} // namespace

PowerMeter::PowerMeter(QObject *parent)
    : QObject(parent)
{
    m_timer.setInterval(2000);
    connect(&m_timer, &QTimer::timeout, this, &PowerMeter::refresh);
    m_clock.start();
}

void PowerMeter::setRunning(bool running)
{
    if (running == m_timer.isActive())
        return;
    if (running) {
        m_lastMs = -1;
        for (Zone &z : m_zones)
            z.last = -1;
        m_timer.start();
        refresh();
    } else {
        m_timer.stop();
    }
    Q_EMIT runningChanged();
}

void PowerMeter::setInterval(int ms)
{
    ms = std::max(500, ms);
    if (ms == m_timer.interval())
        return;
    m_timer.setInterval(ms);
    Q_EMIT intervalChanged();
}

void PowerMeter::setSys(const QString &sys)
{
    if (sys == m_sys)
        return;
    m_sys = sys;
    m_zonesFound = false;
    Q_EMIT sysChanged();
    refresh();
}

// The RAPL zones that can be read. "intel-rapl:0" is a package (or psys),
// "intel-rapl:0:1" a part of it (core, uncore, dram). The same counters
// come again under intel-rapl-mmio, which is left out. AMD processors use
// the same names.
void PowerMeter::findZones()
{
    m_zonesFound = true;
    m_zones.clear();
    const QDir dir(m_sys + QStringLiteral("/class/powercap"));
    const QStringList names = dir.entryList({QStringLiteral("intel-rapl:*")}, QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &n : names) {
        Zone z;
        z.path = dir.filePath(n);
        if (number(z.path + QStringLiteral("/energy_uj")) < 0)
            continue;
        z.name = QString::fromLatin1(slurp(z.path + QStringLiteral("/name")));
        z.top = n.count(u':') == 1;
        z.range = number(z.path + QStringLiteral("/max_energy_range_uj"));
        m_zones.append(z);
    }
}

void PowerMeter::refresh()
{
    if (!m_zonesFound)
        findZones();

    const qint64 now = m_clock.elapsed();
    const double dt = m_lastMs < 0 ? 0 : double(now - m_lastMs) / 1000.0;
    m_lastMs = now;

    // ---- batteries (not a mouse's or a headset's: those have scope Device)
    bool hasBattery = false, charging = false;
    double discharge = 0, charge = 0, energy = -1, energyFull = -1;
    const QDir supplies(m_sys + QStringLiteral("/class/power_supply"));
    for (const QString &n : supplies.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        const QString p = supplies.filePath(n);
        if (slurp(p + QStringLiteral("/type")) != "Battery" || slurp(p + QStringLiteral("/scope")) == "Device")
            continue;
        hasBattery = true;
        double w = number(p + QStringLiteral("/power_now")) / 1e6;
        if (w < 0) {
            const double amps = number(p + QStringLiteral("/current_now")) / 1e6;
            const double volts = number(p + QStringLiteral("/voltage_now")) / 1e6;
            w = amps >= 0 && volts >= 0 ? amps * volts : 0;
        }
        // (some batteries count charge, in ampere-hours: at the voltage of
        // the moment, as the watts above are)
        double held = number(p + QStringLiteral("/energy_now")) / 1e6;
        double full = number(p + QStringLiteral("/energy_full")) / 1e6;
        if (held < 0) {
            const double volts = number(p + QStringLiteral("/voltage_now")) / 1e6;
            const double amps = number(p + QStringLiteral("/charge_now")) / 1e6;
            const double whole = number(p + QStringLiteral("/charge_full")) / 1e6;
            held = volts > 0 && amps >= 0 ? amps * volts : -1;
            full = volts > 0 && whole > 0 ? whole * volts : -1;
        }
        if (held >= 0)
            energy = std::max(0.0, energy) + held;
        if (full > 0)
            energyFull = std::max(0.0, energyFull) + full;
        const QByteArray status = slurp(p + QStringLiteral("/status"));
        if (status == "Discharging") {
            discharge += std::abs(w);
        } else if (status == "Charging") {
            charging = true;
            charge += std::abs(w);
        }
    }

    // ---- RAPL
    QVariantList parts;
    double psys = -1, packages = -1;
    for (Zone &z : m_zones) {
        const double e = number(z.path + QStringLiteral("/energy_uj"));
        if (e >= 0 && z.last >= 0 && dt > 0) {
            double d = e - z.last;
            if (d < 0 && z.range > 0)
                d += z.range;
            z.watts = d >= 0 ? d / 1e6 / dt : -1;
        } else {
            z.watts = -1;
        }
        z.last = e;
        if (z.watts < 0)
            continue;
        parts.append(part(z.name, z.watts));
        if (!z.top)
            continue;
        if (z.name == QLatin1String("psys"))
            psys = std::max(0.0, psys) + z.watts;
        else
            packages = std::max(0.0, packages) + z.watts;
    }

    // ---- a GPU's own sensor (amdgpu, xe, i915 on discrete cards). A card
    // that is runtime-suspended is left asleep.
    double gpu = -1;
    const QDir hwmon(m_sys + QStringLiteral("/class/hwmon"));
    for (const QString &n : hwmon.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        const QString p = hwmon.filePath(n);
        const QByteArray chip = slurp(p + QStringLiteral("/name"));
        if (chip != "amdgpu" && chip != "xe" && chip != "i915")
            continue;
        if (slurp(p + QStringLiteral("/device/power/runtime_status")) == "suspended")
            continue;
        double uw = number(p + QStringLiteral("/power1_average"));
        if (uw < 0)
            uw = number(p + QStringLiteral("/power1_input"));
        if (uw < 0)
            continue;
        parts.append(part(QStringLiteral("gpu"), uw / 1e6));
        gpu = std::max(0.0, gpu) + uw / 1e6;
    }

    double watts = -1;
    QString source;
    if (discharge > 0) {
        watts = discharge;
        source = QStringLiteral("battery");
    } else if (psys >= 0) {
        watts = psys;
        source = QStringLiteral("psys");
    } else if (packages >= 0) {
        watts = packages + std::max(0.0, gpu);
        source = QStringLiteral("package");
    } else if (gpu >= 0) {
        watts = gpu;
        source = QStringLiteral("gpu");
    }

    m_hasBattery = hasBattery;
    m_charging = charging;
    m_chargeWatts = charge;
    m_energy = energy;
    m_energyFull = energyFull;
    m_watts = watts;
    m_source = source;
    m_parts = parts;
    m_available = hasBattery || !m_zones.isEmpty() || gpu >= 0;
    Q_EMIT updated();
}
