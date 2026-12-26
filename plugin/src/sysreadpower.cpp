// plugin/src/sysreadpower.cpp
// SPDX-License-Identifier: GPL-3.0-only
// The parameter display's power and sensor readings (sysreader.h), and the
// hwmon chips the other tabs take their temperatures from.
#include "sysreader.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>

#include <algorithm>
#include <cmath>

namespace sysread {

static const QString Wait = QStringLiteral("…");
static const QString Degrees = QStringLiteral("°C");
// a card that may sleep by itself is left this long between two reads
// (amdgpu goes to sleep after five seconds untouched)
static constexpr double RestSeconds = 10;

// ---- devices that sleep ------------------------------------------------------

bool Reader::asleep(const QString &device)
{
    const QByteArray s = slurp(device + QStringLiteral("/power/runtime_status")).trimmed();
    return s == "suspended" || s == "suspending";
}

// A graphics card the kernel may put to sleep, other than the one the
// screen came up on (which is awake while there is a picture).
bool Reader::rests(const QString &device)
{
    const QByteArray cls = slurp(device + QStringLiteral("/class"));
    return cls.startsWith("0x03") && slurp(device + QStringLiteral("/power/control")).trimmed() == "auto" && slurp(device + QStringLiteral("/power/runtime_status")).trimmed() == "active"
        && slurp(device + QStringLiteral("/boot_vga")).trimmed() != "1";
}

bool Reader::due(const QString &device)
{
    if (!rests(device))
        return true;
    const double last = m_touched.value(device, -RestSeconds);
    // (the same read: the GPU's and the sensors' go together)
    if (last == m_now)
        return true;
    if (m_now - last < RestSeconds)
        return false;
    m_touched.insert(device, m_now);
    return true;
}

// ---- hwmon ------------------------------------------------------------------

const QList<Reader::Chip> &Reader::chips()
{
    if (m_chipsAt == m_now)
        return m_chips;
    m_chipsAt = m_now;
    m_chips.clear();
    const QString base = path(QStringLiteral("/sys/class/hwmon/"));
    QStringList all = dirs(base);
    std::sort(all.begin(), all.end(), [](const QString &a, const QString &b) { return a.size() != b.size() ? a.size() < b.size() : a < b; });
    QSet<QString> used;
    for (const QString &d : std::as_const(all)) {
        Chip c;
        c.dir = base + d;
        c.name = word(c.dir + QStringLiteral("/name"));
        if (c.name.isEmpty())
            continue;
        c.device = QFileInfo(c.dir + QStringLiteral("/device")).canonicalFilePath();
        c.key = c.name + QLatin1Char('@') + (c.device.isEmpty() ? d : QFileInfo(c.device).fileName());
        if (used.contains(c.key))
            c.key += QLatin1Char('@') + d;
        used.insert(c.key);
        if (!c.device.isEmpty()) {
            c.asleep = asleep(c.device);
            c.rests = !c.asleep && rests(c.device);
        }
        m_chips.append(c);
    }
    return m_chips;
}

QList<Reader::Sensor> Reader::sense(const Chip &chip)
{
    if (chip.asleep)
        return {};
    if (chip.rests && !due(chip.device))
        return m_chipKept.value(chip.key);
    static const struct {
        const char *stem, *unit, *name;
        double scale;
    } kinds[] = {{"temp", "°C", "temp", 1e-3}, {"fan", "RPM", "fan", 1}, {"in", "V", "volts", 1e-3}, {"curr", "A", "current", 1e-3},
                 {"power", "W", "power", 1e-6}, {"freq", "MHz", "clock", 1e-6}, {"humidity", "%", "humidity", 1e-3}, {"energy", "J", "energy", 1e-6}};
    const bool supply = chip.device.contains(QLatin1String("/power_supply/"));
    QList<Sensor> out;
    QStringList files = QDir(chip.dir).entryList({QStringLiteral("*_input"), QStringLiteral("power*_average")}, QDir::Files | QDir::System);
    std::sort(files.begin(), files.end(), [](const QString &a, const QString &b) { return a.size() != b.size() ? a.size() < b.size() : a < b; });
    for (const auto &kind : kinds) {
        for (const QString &file : std::as_const(files)) {
            const QString stem = file.section(QLatin1Char('_'), 0, 0);
            const QString kindName = QString::fromLatin1(kind.stem);
            if (!stem.startsWith(kindName) || stem.size() <= kindName.size() || !stem[kindName.size()].isDigit())
                continue;
            // (a card with both gives the one meter twice)
            if (file.endsWith(QLatin1String("_average")) && files.contains(stem + QStringLiteral("_input")))
                continue;
            bool ok = false;
            const double raw = number(chip.dir + QLatin1Char('/') + file, &ok);
            Sensor s;
            s.value = raw * kind.scale;
            // (absolute zero is how a sensor that is not wired up reads, and
            // no volts or amps how a USB-C supply that does not measure them)
            if (!ok || (kindName == QLatin1String("temp") && s.value <= -100) || (raw == 0 && supply && (kindName == QLatin1String("in") || kindName == QLatin1String("curr"))))
                continue;
            s.key = stem;
            s.unit = QString::fromUtf8(kind.unit);
            s.label = word(chip.dir + QLatin1Char('/') + stem + QStringLiteral("_label"));
            if (s.label.isEmpty())
                s.label = QLatin1String(kind.name) + QLatin1Char(' ') + stem.mid(kindName.size());
            const auto mark = [&](const char *what) {
                const double v = number(chip.dir + QLatin1Char('/') + stem + QLatin1String(what)) * kind.scale;
                // (nothing, or the largest number the chip can hold: none set)
                return std::isnan(v) || v <= 0 || v > 1e6 || (kindName == QLatin1String("temp") && v > 200) ? 0.0 : v;
            };
            s.max = mark("_max");
            s.crit = mark("_crit");
            for (const char *a : {"_alarm", "_crit_alarm", "_max_alarm", "_fault"})
                s.alarm = s.alarm || slurp(chip.dir + QLatin1Char('/') + stem + QLatin1String(a)).trimmed() == "1";
            out.append(s);
        }
    }
    if (chip.rests)
        m_chipKept.insert(chip.key, out);
    return out;
}

void Reader::sensors()
{
    Group over{.title = QStringLiteral("SENSORS"), .unit = Degrees, .top = 100};
    double hottest = qQNaN();
    QString hotName;
    int count = 0, alarms = 0;
    QStringList fans, silent;
    for (const Chip &chip : chips()) {
        Group g{.key = chip.key, .title = chip.name.toUpper(), .tag = chip.device.isEmpty() ? QString() : QFileInfo(chip.device).fileName()};
        g.heads = {QStringLiteral("SENSOR"), QStringLiteral("NOW"), QStringLiteral("LOWEST"), QStringLiteral("HIGHEST"), QStringLiteral("LIMIT")};
        if (chip.asleep) {
            g.note = QStringLiteral("Asleep. It is not read, as reading would wake it");
            put(g);
            continue;
        }
        const QList<Sensor> all = sense(chip);
        if (all.isEmpty()) {
            silent.append(chip.name);
            continue;
        }
        for (const Sensor &s : all) {
            ++count;
            const QString key = QStringLiteral("hw.") + chip.key + QLatin1Char('.') + s.key;
            if (!m_seen.contains(key))
                m_seen.insert(key, {s.value, s.value});
            auto &seen = m_seen[key];
            seen = {std::min(seen.first, s.value), std::max(seen.second, s.value)};
            const double limit = s.crit > 0 ? s.crit : s.max;
            const bool heat = s.unit == Degrees;
            const int level = s.alarm || (heat && s.crit > 0 && s.value >= s.crit) ? 2 : heat && s.max > 0 && s.value >= s.max ? 1 : 0;
            alarms += level == 2;
            g.rows.append(Row{s.key, s.label, {}, level, limit > 0 ? std::clamp(s.value / limit, 0.0, 1.0) : -1,
                              {s.label, say(s.value, s.unit), say(seen.first, s.unit), say(seen.second, s.unit), limit > 0 ? say(limit, s.unit) : QStringLiteral("none given")}});
            if (heat) {
                point(key, s.value);
                if (g.traces.size() < 6)
                    g.traces.append({key, s.label});
                if (std::isnan(hottest) || s.value > hottest) {
                    hottest = s.value;
                    hotName = chip.name + QLatin1Char(' ') + s.label;
                }
            } else if (s.unit == QLatin1String("RPM")) {
                fans.append(say(s.value, s.unit));
            }
        }
        if (!g.traces.isEmpty()) {
            g.unit = Degrees;
            g.top = 100;
        }
        put(g);
    }

    if (!std::isnan(hottest)) {
        point(QStringLiteral("hw.hottest"), hottest);
        over.traces = {{QStringLiteral("hw.hottest"), QStringLiteral("hottest")}};
        over.add(QStringLiteral("hot"), QStringLiteral("HOTTEST"), say(hottest, over.unit));
        over.add(QStringLiteral("where"), QStringLiteral("WHERE"), hotName);
    }
    if (!fans.isEmpty())
        over.add(QStringLiteral("fans"), QStringLiteral("FANS"), fans.join(QStringLiteral(", ")));
    if (count > 0)
        over.add(QStringLiteral("alarms"), QStringLiteral("ALARMS"), alarms == 0 ? QStringLiteral("none") : QString::number(alarms), alarms > 0 ? 2 : 0);
    over.tag = QStringLiteral("%1 READINGS").arg(count);
    if (count == 0) {
        over.tag.clear();
        over.note = QStringLiteral("No sensor on this machine");
        if (chips().isEmpty())
            put(Group{.key = QStringLiteral("none"), .title = QStringLiteral("SENSORS"), .note = over.note});
    }
    head(over);
    if (!m_full)
        return;

    // ---- the kernel's thermal zones, and what it cools them with
    const QString base = path(QStringLiteral("/sys/class/thermal/"));
    Group zones{.key = QStringLiteral("zones"), .title = QStringLiteral("THERMAL ZONES"), .tag = QStringLiteral("AS THE KERNEL COOLS THEM")};
    zones.heads = {QStringLiteral("ZONE"), QStringLiteral("NOW"), QStringLiteral("CRITICAL AT")};
    for (const QString &z : dirs(base, QStringLiteral("thermal_zone*"))) {
        bool ok = false;
        const double t = number(base + z + QStringLiteral("/temp"), &ok) / 1000;
        if (!ok || t <= -100)
            continue;
        double end = 0;
        for (int i = 0; i < 16; ++i) {
            const QString trip = word(base + z + QStringLiteral("/trip_point_%1_type").arg(i));
            if (trip.isEmpty())
                break;
            if (trip == QLatin1String("critical"))
                end = number(base + z + QStringLiteral("/trip_point_%1_temp").arg(i)) / 1000;
        }
        const QString type = word(base + z + QStringLiteral("/type"));
        zones.rows.append(Row{z, type, {}, end > 0 && t >= end ? 1 : 0, end > 0 ? std::clamp(t / end, 0.0, 1.0) : -1, {type, say(t, Degrees), end > 0 ? say(end, Degrees) : QStringLiteral("none given")}});
    }
    if (zones.rows.isEmpty())
        zones.note = QStringLiteral("The kernel has no thermal zones here");
    put(zones);
    // (one for each processor, often: those of a kind in one row, by the
    // one furthest up)
    Group cool{.key = QStringLiteral("cooling"), .title = QStringLiteral("COOLING"), .tag = QStringLiteral("STEPS TAKEN")};
    cool.heads = {QStringLiteral("DEVICE"), QStringLiteral("HOW MANY"), QStringLiteral("STEP"), QStringLiteral("OF")};
    struct Kind {
        int count = 0;
        double now = 0, top = 0;
    };
    QMap<QString, Kind> kinds;
    for (const QString &z : dirs(base, QStringLiteral("cooling_device*"))) {
        bool ok = false, most = false;
        const double now = number(base + z + QStringLiteral("/cur_state"), &ok), top = number(base + z + QStringLiteral("/max_state"), &most);
        if (!ok || !most)
            continue;
        Kind &k = kinds[word(base + z + QStringLiteral("/type"))];
        ++k.count;
        k.now = std::max(k.now, now);
        k.top = std::max(k.top, top);
    }
    for (auto it = kinds.cbegin(); it != kinds.cend(); ++it)
        cool.rows.append(Row{it.key(), it.key(), {}, 0, it->top > 0 ? std::clamp(it->now / it->top, 0.0, 1.0) : -1,
                             {it.key(), QString::number(it->count), it->now > 0 ? QString::number(it->now) : QStringLiteral("none"), QString::number(it->top)}});
    if (!cool.rows.isEmpty())
        put(cool);
    if (!silent.isEmpty())
        put(Group{.key = QStringLiteral("silent"), .title = QStringLiteral("SILENT CHIPS"), .note = silent.join(QStringLiteral(", ")) + (silent.size() == 1 ? QStringLiteral(" gives no reading") : QStringLiteral(" give no reading"))});
}

// ---- power ------------------------------------------------------------------

void Reader::power()
{
    static const QString W = QStringLiteral("W"), V = QStringLiteral("V"), A = QStringLiteral("A");
    Group over{.title = QStringLiteral("POWER"), .unit = W};
    Group feeds{.key = QStringLiteral("supplies"), .title = QStringLiteral("SUPPLIES")};
    feeds.heads = {QStringLiteral("NAME"), QStringLiteral("KIND"), QStringLiteral("STATE"), QStringLiteral("VOLTS"), QStringLiteral("AMPS")};
    Group small{.key = QStringLiteral("devices"), .title = QStringLiteral("OTHER BATTERIES")};
    double draw = 0, charge = 0;
    int batteries = 0;
    bool plugged = false, drawing = false;

    const QString base = path(QStringLiteral("/sys/class/power_supply/"));
    for (const QString &name : dirs(base)) {
        const auto u = uevent(base + name + QStringLiteral("/uevent"));
        const auto num = [&](const char *k) {
            bool ok = false;
            const double v = u.value(QLatin1String(k)).toDouble(&ok);
            return ok ? v / 1e6 : qQNaN();
        };
        const QString type = u.value(QStringLiteral("TYPE"));
        if (type.isEmpty())
            continue;
        if (type != QLatin1String("Battery")) {
            const bool on = u.value(QStringLiteral("ONLINE")) == QLatin1String("1");
            plugged = plugged || on;
            QString kind = u.value(QStringLiteral("USB_TYPE"));
            const int a = kind.indexOf(QLatin1Char('[')), b = kind.indexOf(QLatin1Char(']'));
            kind = a >= 0 && b > a ? QStringLiteral("USB ") + kind.mid(a + 1, b - a - 1) : type;
            const double v = num("VOLTAGE_NOW"), c = num("CURRENT_NOW");
            feeds.rows.append(Row{name, name, {}, 0, -1, {QString(name).remove(QStringLiteral("ucsi-source-psy-")), kind, on ? QStringLiteral("feeding") : QStringLiteral("nothing"), v > 0 ? say(v, V) : QStringLiteral("not told"), c > 0 ? say(c, A) : QStringLiteral("not told")}});
            continue;
        }
        const QString state = u.value(QStringLiteral("STATUS"));
        if (u.value(QStringLiteral("SCOPE")) == QLatin1String("Device")) {
            const QString model = u.value(QStringLiteral("MODEL_NAME"), name);
            small.add(name, model.toUpper(), u.contains(QStringLiteral("CAPACITY")) ? u.value(QStringLiteral("CAPACITY")) + QStringLiteral(" %") : u.value(QStringLiteral("CAPACITY_LEVEL"), QStringLiteral("not told")).toLower());
            continue;
        }
        ++batteries;
        const double volts = num("VOLTAGE_NOW");
        double watts = std::abs(num("POWER_NOW"));
        if (std::isnan(watts))
            watts = std::abs(num("CURRENT_NOW")) * volts;
        const bool out = state == QLatin1String("Discharging"), in = state == QLatin1String("Charging");
        const QString key = QStringLiteral("power.") + name;
        if (!std::isnan(watts)) {
            point(key, watts);
            draw += out ? watts : 0;
            charge += in ? watts : 0;
            drawing = drawing || out;
        }
        const double percent = u.value(QStringLiteral("CAPACITY"), QStringLiteral("-1")).toDouble();
        if (percent >= 0) {
            point(key + QStringLiteral(".level"), percent);
            over.rows.append(Row{name, name, say(percent, QStringLiteral("%")) + QStringLiteral(", ") + state.toLower(), out && percent <= 10 ? 2 : out && percent <= 20 ? 1 : 0, percent / 100, {}});
        }
        if (!m_full)
            continue;

        Group g{.key = name, .title = name, .tag = state.toUpper(), .unit = W};
        g.traces = {{key, out ? QStringLiteral("draw") : in ? QStringLiteral("going in") : QStringLiteral("power")}};
        g.add(QStringLiteral("watts"), out ? QStringLiteral("THE MACHINE DRAWS") : in ? QStringLiteral("CHARGING AT") : QStringLiteral("POWER"), std::isnan(watts) ? QStringLiteral("not told") : say(watts, W));
        if (percent >= 0)
            g.rows.append(Row{QStringLiteral("level"), QStringLiteral("CHARGE"), say(percent, QStringLiteral("%")), out && percent <= 10 ? 2 : out && percent <= 20 ? 1 : 0, percent / 100, {}});
        if (!std::isnan(volts))
            g.add(QStringLiteral("volts"), QStringLiteral("VOLTAGE"), say(volts, V));
        if (!std::isnan(num("CURRENT_NOW")))
            g.add(QStringLiteral("amps"), QStringLiteral("CURRENT"), say(std::abs(num("CURRENT_NOW")), A));
        // (in Wh, or in Ah where that is what the battery counts)
        const bool energy = u.contains(QStringLiteral("ENERGY_FULL"));
        const QString unit = energy ? QStringLiteral(" Wh") : QStringLiteral(" Ah");
        const double now = energy ? num("ENERGY_NOW") : num("CHARGE_NOW"), full = energy ? num("ENERGY_FULL") : num("CHARGE_FULL"), design = energy ? num("ENERGY_FULL_DESIGN") : num("CHARGE_FULL_DESIGN");
        const double flow = energy ? watts : std::abs(num("CURRENT_NOW"));
        if (now >= 0 && full > 0)
            g.add(QStringLiteral("held"), QStringLiteral("HOLDS"), QStringLiteral("%1 of %2%3").arg(now, 0, 'f', 2).arg(full, 0, 'f', 2).arg(unit));
        if (full > 0 && design > 0)
            g.rows.append(Row{QStringLiteral("health"), QStringLiteral("OF ITS NEW SIZE"), say(100 * full / design, QStringLiteral("%")), full < design * 0.7 ? 1 : 0, std::min(1.0, full / design), {}});
        if (flow > 0.01 && now >= 0 && full > 0 && (out || in))
            g.add(QStringLiteral("left"), out ? QStringLiteral("EMPTY IN") : QStringLiteral("FULL IN"), sayTime(3600 * (out ? now : std::max(0.0, full - now)) / flow));
        for (const auto &[k, label] : {std::pair{"CYCLE_COUNT", "CYCLES"}, std::pair{"CHARGE_TYPES", "CHARGING"}, std::pair{"TECHNOLOGY", "CHEMISTRY"}, std::pair{"MANUFACTURER", "MAKER"}, std::pair{"MODEL_NAME", "MODEL"}})
            if (!u.value(QLatin1String(k)).isEmpty() && u.value(QLatin1String(k)) != QLatin1String("0"))
                g.add(QLatin1String(k), QLatin1String(label), u.value(QLatin1String(k)));
        const double temp = u.value(QStringLiteral("TEMP"), QStringLiteral("nan")).toDouble() / 10;
        if (!std::isnan(temp) && temp > -40)
            g.add(QStringLiteral("temp"), QStringLiteral("TEMPERATURE"), say(temp, Degrees));
        const QString from = word(base + name + QStringLiteral("/charge_control_start_threshold")), to = word(base + name + QStringLiteral("/charge_control_end_threshold"));
        if (!to.isEmpty())
            g.add(QStringLiteral("limit"), QStringLiteral("CHARGES BETWEEN"), (from.isEmpty() ? QStringLiteral("0") : from) + QStringLiteral(" and ") + to + QStringLiteral(" %"));
        put(g);
    }
    if (batteries == 0)
        put(Group{.key = QStringLiteral("nobattery"), .title = QStringLiteral("BATTERY"), .note = QStringLiteral("No battery in this machine")});

    // ---- RAPL: the processor's own energy counters, root's alone on most
    // systems since kernel 5.10
    Group rapl{.key = QStringLiteral("rapl"), .title = QStringLiteral("PROCESSOR POWER"), .tag = QStringLiteral("RAPL"), .unit = W};
    const QString caps = path(QStringLiteral("/sys/class/powercap/"));
    double package = 0;
    int zones = 0, shut = 0;
    bool measured = false;
    for (const QString &z : dirs(caps, QStringLiteral("intel-rapl:*"))) {
        const QString d = caps + z;
        const QString name = word(d + QStringLiteral("/name"));
        const bool top = z.count(QLatin1Char(':')) == 1;
        ++zones;
        const QByteArray e = slurp(d + QStringLiteral("/energy_uj")).trimmed();
        if (e.isEmpty()) {
            ++shut;
        } else {
            double moved = 0, seconds = 0;
            const bool known = delta(QStringLiteral("rapl.") + z, e.toULongLong(), moved, seconds, number(d + QStringLiteral("/max_energy_range_uj")));
            const double watts = known ? moved / 1e6 / seconds : qQNaN();
            const QString key = QStringLiteral("power.rapl.") + z;
            if (known) {
                point(key, watts);
                if (top && name != QLatin1String("psys"))
                    package += watts;
                measured = true;
            }
            rapl.add(z, name.toUpper(), say(watts, W));
            rapl.traces.append({key, name});
        }
        if (!top)
            continue;
        for (int i = 0; i < 4; ++i) {
            const QString c = d + QStringLiteral("/constraint_%1_").arg(i);
            const double limit = number(c + QStringLiteral("power_limit_uw")) / 1e6;
            if (limit > 0)
                rapl.add(z + QStringLiteral(".limit%1").arg(i), name.toUpper() + QStringLiteral(", ") + word(c + QStringLiteral("name")).replace(QLatin1Char('_'), QLatin1Char(' ')).toUpper() + QStringLiteral(" LIMIT"), say(limit, W));
        }
    }
    if (zones == 0)
        rapl.note = QStringLiteral("This processor has no energy counters the kernel knows");
    else if (shut == zones)
        rapl.note = QStringLiteral("The energy counters are open to root alone here");

    // ---- the overview's
    if (drawing) {
        point(QStringLiteral("power.draw"), draw);
        over.rows.prepend(Row{QStringLiteral("draw"), QStringLiteral("THE MACHINE DRAWS"), say(draw, W), 0, -1, {}});
        over.traces = {{QStringLiteral("power.draw"), QStringLiteral("draw")}};
    } else if (measured) {
        point(QStringLiteral("power.package"), package);
        over.rows.prepend(Row{QStringLiteral("package"), QStringLiteral("PROCESSOR"), say(package, W), 0, -1, {}});
        over.traces = {{QStringLiteral("power.package"), QStringLiteral("processor")}};
    } else if (charge > 0) {
        point(QStringLiteral("power.charge"), charge);
        over.rows.prepend(Row{QStringLiteral("charge"), QStringLiteral("CHARGING AT"), say(charge, W), 0, -1, {}});
        over.traces = {{QStringLiteral("power.charge"), QStringLiteral("going in")}};
    }
    over.tag = plugged ? QStringLiteral("ON SUPPLY") : batteries > 0 ? QStringLiteral("ON BATTERY") : QString();
    if (over.rows.isEmpty())
        over.note = QStringLiteral("Nothing here measures power");
    head(over);
    if (!m_full)
        return;
    put(rapl);
    if (feeds.rows.isEmpty())
        feeds.note = QStringLiteral("The kernel names no power supply here");
    put(feeds);
    if (!small.rows.isEmpty())
        put(small);

    const QString s = path(QStringLiteral("/sys/power/suspend_stats/"));
    const QString slept = word(s + QStringLiteral("success"));
    Group sleep{.key = QStringLiteral("sleep"), .title = QStringLiteral("SLEEP")};
    if (slept.isEmpty()) {
        sleep.note = QStringLiteral("The kernel keeps no record of sleep here");
    } else {
        const QString failed = word(s + QStringLiteral("fail"));
        sleep.add(QStringLiteral("slept"), QStringLiteral("SLEPT"), sayTimes(slept.toDouble()));
        sleep.add(QStringLiteral("failed"), QStringLiteral("FAILED TO"), sayTimes(failed.toDouble()), failed.toInt() > 0 ? 1 : 0);
        const QString by = word(s + QStringLiteral("last_failed_dev"));
        if (failed.toInt() > 0 && !by.isEmpty())
            sleep.add(QStringLiteral("by"), QStringLiteral("LAST STOPPED BY"), by.simplified());
        const double deep = number(s + QStringLiteral("last_hw_sleep")) / 1e6;
        if (!std::isnan(deep) && slept != QLatin1String("0"))
            sleep.add(QStringLiteral("deep"), QStringLiteral("LAST DEEP SLEEP"), sayTime(deep));
        const QString mode = word(path(QStringLiteral("/sys/power/mem_sleep")));
        if (!mode.isEmpty())
            sleep.add(QStringLiteral("mode"), QStringLiteral("KIND OF SLEEP"), mode.section(QLatin1Char('['), 1).section(QLatin1Char(']'), 0, 0));
    }
    put(sleep);
}

} // namespace sysread
