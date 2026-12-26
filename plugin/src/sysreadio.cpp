// plugin/src/sysreadio.cpp
// SPDX-License-Identifier: GPL-3.0-only
// The parameter display's GPU, disk and network readings (sysreader.h).
#include "childprocess.h"
#include "sysreader.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>

#include <algorithm>
#include <cmath>
#include <tuple>

namespace sysread {

static const QString Wait = QStringLiteral("…");
static const QString Degrees = QStringLiteral("°C");

static QString linkName(const QString &path)
{
    return QFileInfo(QFileInfo(path).symLinkTarget()).fileName();
}

// why an Intel GPU is held back, in words (xe's reason_*)
static QString heldBy(const QString &reason)
{
    static const QHash<QString, QString> words{
        {QStringLiteral("pl1"), QStringLiteral("long-term power limit")},     {QStringLiteral("pl2"), QStringLiteral("short-term power limit")},
        {QStringLiteral("pl4"), QStringLiteral("peak power limit")},          {QStringLiteral("thermal"), QStringLiteral("heat")},
        {QStringLiteral("prochot"), QStringLiteral("processor hot")},         {QStringLiteral("ratl"), QStringLiteral("average heat")},
        {QStringLiteral("vr_thermalert"), QStringLiteral("regulator's heat")}, {QStringLiteral("vr_tdc"), QStringLiteral("regulator's current")}};
    return words.value(reason, reason);
}

// ---- GPUs -------------------------------------------------------------------

// Of a card asleep only its power state is read, which the kernel answers
// itself: anything more would wake it.
void Reader::gpu()
{
    static const QString Hertz = QStringLiteral("MHz"), Pct = QStringLiteral("%"), B = QStringLiteral("B");
    Group over{.title = QStringLiteral("GPU"), .unit = Pct, .top = 100};
    const QString base = path(QStringLiteral("/sys/bus/pci/devices/"));
    int cards = 0;
    for (const QString &id : dirs(base)) {
        const QString dir = base + id;
        const QByteArray cls = slurp(dir + QStringLiteral("/class"));
        if (!cls.startsWith("0x0300") && !cls.startsWith("0x0302") && !cls.startsWith("0x0380"))
            continue;
        ++cards;
        const QByteArray vendor = slurp(dir + QStringLiteral("/vendor")).trimmed();
        const bool amd = vendor == "0x1002", nvidia = vendor == "0x10de", intel = vendor == "0x8086";
        const QString device = QFileInfo(dir).canonicalFilePath();
        const QString key = QStringLiteral("gpu.") + id;
        const QString busyKey = key + QStringLiteral(".busy");
        const QString name = amd ? QStringLiteral("RADEON") : nvidia ? QStringLiteral("NVIDIA") : intel ? QStringLiteral("INTEL") : QStringLiteral("GPU");
        Group g{.key = key, .title = name + QStringLiteral(" · ") + id, .unit = Pct, .top = 100};
        const QString driver = linkName(dir + QStringLiteral("/driver"));
        g.tag = driver.isEmpty() ? QStringLiteral("NO DRIVER") : driver.toUpper();
        Group clocks{.key = key + QStringLiteral(".clocks"), .title = QStringLiteral("CLOCKS"), .tag = id, .unit = Hertz};
        Group parts{.key = key + QStringLiteral(".parts"), .title = QStringLiteral("ENGINES"), .tag = id, .unit = Pct, .top = 100};
        Group facts{.key = key + QStringLiteral(".facts"), .title = QStringLiteral("SENSORS AND LINK"), .tag = id, .unit = Degrees, .top = 100};

        if (asleep(dir)) {
            g.note = QStringLiteral("Asleep. It is not read, as reading would wake it");
            over.add(id, name, QStringLiteral("asleep"));
            m_cards.remove(id);
            put(g);
            continue;
        }
        // (what nvidia-smi has said since is shown at once: it is had
        // without another look at the card)
        const QVariantMap told = m_helpers.value(id);
        const bool news = nvidia && m_told.value(id) != told;
        m_told.insert(id, told);
        if (!due(device) && !news) {
            // read a moment ago, and it may want to sleep: as it was then
            m_keep.insert(key);
            const auto kept = m_cards.constFind(id);
            if (kept != m_cards.constEnd()) {
                over.add(id, name, kept->second);
                over.traces.append({busyKey, name.toLower()});
                for (const Group &was : kept->first)
                    put(was);
            }
            continue;
        }

        double busy = qQNaN();
        // a clock: in the chart too, unless it is only a limit
        const auto clock = [&](const QString &row, const QString &label, double mhz, bool limit = false) {
            if (std::isnan(mhz))
                return;
            const QString k = key + QLatin1Char('.') + row;
            // (a part powered down has no clock)
            clocks.add(row, label, mhz > 0 ? say(mhz, Hertz) : QStringLiteral("asleep"));
            if (limit)
                return;
            point(k, mhz);
            clocks.traces.append({k, label.toLower()});
        };
        const auto filled = [&](const QString &row, const QString &label, double held, double all) {
            if (all > 0) {
                g.rows.append(Row{row, label, say(held, B) + QStringLiteral(" of ") + say(all, B), held > all * 0.95 ? 1 : 0, held / all, {}});
                point(key + QLatin1Char('.') + row, 100 * held / all);
                g.traces.append({key + QLatin1Char('.') + row, label.toLower()});
            }
        };
        const auto share = [&](const QString &row, const QString &label, double v) {
            g.rows.append(Row{row, label, say(v, Pct), 0, std::isnan(v) ? -1 : std::clamp(v / 100, 0.0, 1.0), {}});
        };

        if (amd) {
            bool ok = false;
            const double v = number(dir + QStringLiteral("/gpu_busy_percent"), &ok);
            if (ok)
                share(QStringLiteral("busy"), QStringLiteral("BUSY"), busy = v);
            const double m = number(dir + QStringLiteral("/mem_busy_percent"), &ok);
            if (ok)
                share(QStringLiteral("membusy"), QStringLiteral("MEMORY BUSY"), m);
            filled(QStringLiteral("vram"), QStringLiteral("ITS MEMORY"), number(dir + QStringLiteral("/mem_info_vram_used")), number(dir + QStringLiteral("/mem_info_vram_total")));
            filled(QStringLiteral("gtt"), QStringLiteral("OF THE MACHINE'S"), number(dir + QStringLiteral("/mem_info_gtt_used")), number(dir + QStringLiteral("/mem_info_gtt_total")));
            // ("1: 1200Mhz *": the step it is on)
            for (const auto &[file, label] : {std::pair{"pp_dpm_sclk", "CORE CLOCK"}, std::pair{"pp_dpm_mclk", "MEMORY CLOCK"}, std::pair{"pp_dpm_fclk", "FABRIC CLOCK"}}) {
                for (const QByteArray &line : slurp(dir + QLatin1Char('/') + QLatin1String(file)).split('\n'))
                    if (line.trimmed().endsWith('*'))
                        clock(QLatin1String(file), QLatin1String(label), line.mid(line.indexOf(':') + 1).simplified().split('M').first().toDouble());
            }
            const QString level = word(dir + QStringLiteral("/power_dpm_force_performance_level"));
            if (!level.isEmpty())
                clocks.add(QStringLiteral("level"), QStringLiteral("SET BY"), level);
        } else if (intel) {
            // xe: each GT's clock and the time it slept
            for (const QString &tile : dirs(dir, QStringLiteral("tile*"))) {
                for (const QString &gt : dirs(dir + QLatin1Char('/') + tile, QStringLiteral("gt*"))) {
                    const QString d = dir + QLatin1Char('/') + tile + QLatin1Char('/') + gt;
                    const QString row = tile + gt, label = gt.toUpper();
                    const QByteArray idle = slurp(d + QStringLiteral("/gtidle/idle_residency_ms")).trimmed();
                    if (!idle.isEmpty()) {
                        double moved = 0, seconds = 0;
                        const double v = delta(key + QLatin1Char('.') + row, idle.toULongLong(), moved, seconds) ? std::clamp(100 - moved / 10 / seconds, 0.0, 100.0) : qQNaN();
                        share(row, label + QStringLiteral(" AWAKE"), v);
                        if (!std::isnan(v)) {
                            busy = std::isnan(busy) ? v : std::max(busy, v);
                            point(key + QLatin1Char('.') + row + QStringLiteral(".awake"), v);
                        }
                    }
                    // (not cur_freq, which holds the GT awake to answer)
                    clock(row + QStringLiteral(".mhz"), label, number(d + QStringLiteral("/freq0/act_freq")));
                    clock(row + QStringLiteral(".max"), label + QStringLiteral(" UP TO"), number(d + QStringLiteral("/freq0/max_freq")), true);
                    const QString held = word(d + QStringLiteral("/freq0/throttle/status"));
                    if (!held.isEmpty()) {
                        QStringList why;
                        if (held != QLatin1String("0"))
                            for (const QString &f : QDir(d + QStringLiteral("/freq0/throttle")).entryList({QStringLiteral("reason_*")}, QDir::Files))
                                if (word(d + QStringLiteral("/freq0/throttle/") + f) == QLatin1String("1"))
                                    why.append(heldBy(f.mid(7)));
                        g.add(row + QStringLiteral(".held"), label + QStringLiteral(" HELD BACK"), held == QLatin1String("0") ? QStringLiteral("no") : why.isEmpty() ? QStringLiteral("yes") : why.join(QStringLiteral(", ")), held == QLatin1String("0") ? 0 : 1);
                    }
                }
            }
            // i915: the same facts under the card
            for (const QString &card : dirs(dir + QStringLiteral("/drm"), QStringLiteral("card*"))) {
                for (const QString &gt : dirs(dir + QStringLiteral("/drm/") + card + QStringLiteral("/gt"), QStringLiteral("gt*"))) {
                    const QString d = dir + QStringLiteral("/drm/") + card + QStringLiteral("/gt/") + gt;
                    const QByteArray idle = slurp(d + QStringLiteral("/rc6_residency_ms")).trimmed();
                    if (!idle.isEmpty()) {
                        double moved = 0, seconds = 0;
                        const double v = delta(key + QLatin1Char('.') + gt, idle.toULongLong(), moved, seconds, Bits32) ? std::clamp(100 - moved / 10 / seconds, 0.0, 100.0) : qQNaN();
                        share(gt, gt.toUpper() + QStringLiteral(" AWAKE"), v);
                        if (!std::isnan(v))
                            busy = std::isnan(busy) ? v : std::max(busy, v);
                    }
                    clock(gt + QStringLiteral(".mhz"), gt.toUpper(), number(d + QStringLiteral("/rps_act_freq_mhz")));
                    clock(gt + QStringLiteral(".max"), gt.toUpper() + QStringLiteral(" UP TO"), number(d + QStringLiteral("/rps_max_freq_mhz")), true);
                }
            }
        }

        // ---- what a program of the driver's says (Telemetry runs them)
        const auto from = [&](const char *k) {
            bool ok = false;
            const double v = told.value(QLatin1String(k), -1.0).toDouble(&ok);
            return ok && v >= 0 ? v : qQNaN();
        };
        if (nvidia) {
            if (std::isnan(from("busy"))) {
                g.add(QStringLiteral("state"), QStringLiteral("STATE"), QStringLiteral("awake"));
                g.note = driver == QLatin1String("nvidia") ? QStringLiteral("nvidia-smi has said nothing of it yet") : QStringLiteral("Only NVIDIA's own driver tells more of it");
            } else {
                share(QStringLiteral("busy"), QStringLiteral("BUSY"), busy = from("busy"));
                if (!std::isnan(from("memBusy")))
                    share(QStringLiteral("membusy"), QStringLiteral("MEMORY BUSY"), from("memBusy"));
                filled(QStringLiteral("vram"), QStringLiteral("ITS MEMORY"), from("vramUsed"), from("vramTotal"));
                g.title = told.value(QStringLiteral("name")).toString() + QStringLiteral(" · ") + id;
                clock(QStringLiteral("mhz"), QStringLiteral("CORE CLOCK"), from("mhz"));
                clock(QStringLiteral("memmhz"), QStringLiteral("MEMORY CLOCK"), from("memMhz"));
                if (!std::isnan(from("temp"))) {
                    facts.add(QStringLiteral("temp"), QStringLiteral("TEMPERATURE"), say(from("temp"), Degrees));
                    point(key + QStringLiteral(".temp"), from("temp"));
                    facts.traces.append({key + QStringLiteral(".temp"), QStringLiteral("temperature")});
                }
                if (!std::isnan(from("watts")))
                    facts.add(QStringLiteral("watts"), QStringLiteral("POWER"), say(from("watts"), QStringLiteral("W")));
                if (!std::isnan(from("fan")))
                    facts.add(QStringLiteral("fan"), QStringLiteral("FAN"), say(from("fan"), Pct));
            }
        } else if (intel) {
            const QVariantMap engines = told.value(QStringLiteral("engines")).toMap();
            for (const auto &[k, label] : {std::pair{"render", "RENDER"}, std::pair{"compute", "COMPUTE"}, std::pair{"copy", "COPY"}, std::pair{"video", "VIDEO"}, std::pair{"enhance", "VIDEO ENHANCE"}}) {
                const double v = engines.value(QLatin1String(k), -1.0).toDouble();
                if (v < 0)
                    continue;
                const QString ek = key + QStringLiteral(".engine.") + QLatin1String(k);
                point(ek, v);
                parts.traces.append({ek, QString::fromLatin1(label).toLower()});
                parts.rows.append(Row{QLatin1String(k), QLatin1String(label), say(v, Pct), 0, std::clamp(v / 100, 0.0, 1.0), {}});
            }
            if (!std::isnan(from("offCoreWatts")))
                facts.add(QStringLiteral("watts"), QStringLiteral("POWER, WITH THE UNCORE"), say(from("offCoreWatts"), QStringLiteral("W")));
        }

        // ---- its own sensors, and its place on the bus
        for (const Chip &chip : chips()) {
            if (chip.device != device || chip.asleep)
                continue;
            for (const Sensor &s : sense(chip)) {
                const int level = s.alarm || (s.crit > 0 && s.value >= s.crit) ? 2 : s.max > 0 && s.value >= s.max ? 1 : 0;
                facts.add(QStringLiteral("hw.") + s.key, s.label.toUpper(), say(s.value, s.unit), level);
                if (s.unit == Degrees) {
                    point(key + QStringLiteral(".hw.") + s.key, s.value);
                    facts.traces.append({key + QStringLiteral(".hw.") + s.key, s.label});
                }
            }
        }
        const QString speed = word(dir + QStringLiteral("/current_link_speed")), width = word(dir + QStringLiteral("/current_link_width"));
        if (!speed.isEmpty() && !speed.startsWith(QLatin1String("Unknown")) && width != QLatin1String("0") && width != QLatin1String("255"))
            facts.add(QStringLiteral("link"), QStringLiteral("PCIE LINK"), speed.section(QLatin1Char(' '), 0, 1) + QStringLiteral(", ") + width + QStringLiteral(" lanes"));
        if (rests(device))
            g.add(QStringLiteral("rest"), QStringLiteral("READ EVERY"), QStringLiteral("10 s, so that it can sleep"));

        if (!std::isnan(busy))
            point(busyKey, busy);
        g.traces.prepend({busyKey, QStringLiteral("busy")});
        const QString said = std::isnan(busy) ? QStringLiteral("awake") : say(busy, Pct);
        over.rows.append(Row{id, name, said, 0, std::isnan(busy) ? -1 : busy / 100, {}});
        over.traces.append({busyKey, name.toLower()});
        QList<Group> all{g};
        for (const Group *more : {&clocks, &parts, &facts})
            if (!more->rows.isEmpty())
                all.append(*more);
        m_cards.insert(id, {all, said});
        for (const Group &one : std::as_const(all))
            put(one);
    }
    if (cards == 0) {
        over.note = QStringLiteral("No graphics card on the PCI bus");
        put(Group{.key = QStringLiteral("none"), .title = QStringLiteral("GPU"), .note = over.note});
    } else {
        over.tag = cards == 1 ? QStringLiteral("1 CARD") : QStringLiteral("%1 CARDS").arg(cards);
    }
    head(over);
}

// ---- disks ------------------------------------------------------------------

void Reader::disks()
{
    static const QString Bs = QStringLiteral("B/s"), Ps = QStringLiteral("/s"), Ms = QStringLiteral("ms");
    const QString base = path(QStringLiteral("/sys/block/"));
    Group over{.title = QStringLiteral("DISKS"), .unit = Bs};
    Group rest{.key = QStringLiteral("virtual"), .title = QStringLiteral("MAPPED AND VIRTUAL"), .tag = QStringLiteral("COUNTED AGAIN IN THE DISK UNDER THEM")};
    rest.heads = {QStringLiteral("DEVICE"), QStringLiteral("NAME"), QStringLiteral("READ"), QStringLiteral("WRITTEN"), QStringLiteral("BUSY")};
    double readAll = 0, writeAll = 0, busiest = 0;
    bool settled = false;
    int count = 0;
    QStringList names;
    QString busyName;

    for (const QString &dev : dirs(base)) {
        const QString dir = base + dev;
        if (dev.startsWith(QLatin1String("ram")) || dev.startsWith(QLatin1String("zram")))
            continue;
        const double sectors = number(dir + QStringLiteral("/size"));
        const QList<QByteArray> f = slurp(dir + QStringLiteral("/stat")).simplified().split(' ');
        // (no size: an empty card reader or loop device; no counters: it
        // went as it was being read)
        if (!(sectors > 0) || f.size() < 11)
            continue;
        const auto n = [&](int i) { return i < f.size() ? f[i].toULongLong() : 0; };
        const QString key = QStringLiteral("disk.") + dev + QLatin1Char('.');
        struct Moved {
            double by = 0, seconds = 0;
            bool known = false;
        };
        QHash<int, Moved> d;
        // The milliseconds are of 32 bits and come round, the rest are not:
        // one of those gone back says that all of them started again.
        bool again = false;
        for (int i : {0, 1, 2, 4, 5, 6, 11, 13, 15, /* ms */ 3, 7, 9, 10, 16}) {
            if (i >= f.size())
                continue;
            const bool ms = i == 3 || i == 7 || i == 9 || i == 10 || i == 16;
            Moved m;
            m.known = delta(key + QString::number(i), n(i), m.by, m.seconds, ms && !again ? Bits32 : 0);
            again = again || !m.known;
            d.insert(i, m);
        }
        const auto per = [&](int i, double scale = 1) { const Moved m = d.value(i); return m.known ? m.by * scale / m.seconds : qQNaN(); };
        // how long one of them took: the time spent over how many there were
        const auto each = [&](int time, int ops, const char *trace) {
            const Moved t = d.value(time), o = d.value(ops);
            const bool any = t.known && o.known && o.by > 0;
            point(key + QLatin1String(trace), any ? t.by / o.by : qQNaN());
            return !t.known || !o.known ? Wait : any ? say(t.by / o.by, Ms) : QStringLiteral("none made");
        };
        const double read = per(2, 512), written = per(6, 512), busy = std::min(per(9, 0.1), 100.0);
        const bool physical = QFileInfo::exists(dir + QStringLiteral("/device"));
        if (!physical) {
            const QString name = word(dir + QStringLiteral("/dm/name")), level = word(dir + QStringLiteral("/md/level")), file = word(dir + QStringLiteral("/loop/backing_file"));
            rest.rows.append(Row{dev, dev, {}, 0, std::isnan(busy) ? -1 : busy / 100,
                                 {dev, !name.isEmpty() ? name : !level.isEmpty() ? level : file.section(QLatin1Char('/'), -1), say(read, Bs), say(written, Bs), say(busy, QStringLiteral("%"))}});
            continue;
        }
        ++count;
        names.append(dev);
        if (!std::isnan(read) && !std::isnan(written)) {
            point(key + QStringLiteral("read"), read);
            point(key + QStringLiteral("write"), written);
            readAll += read;
            writeAll += written;
            settled = true;
        }
        if (!std::isnan(busy)) {
            point(key + QStringLiteral("busy"), busy);
            if (busy >= busiest) {
                busiest = busy;
                busyName = dev;
            }
        }
        if (!m_full)
            continue;

        const QString model = word(dir + QStringLiteral("/device/model"));
        // (diskseq: the kernel's own number for each disk that ever came)
        m_report->drives.insert(dev, QStringList{word(dir + QStringLiteral("/diskseq")), model, word(dir + QStringLiteral("/device/serial")), QString::number(sectors, 'f', 0)}.join(QLatin1Char('\n')));
        Group g{.key = dev, .title = dev.toUpper(), .tag = model.isEmpty() ? word(dir + QStringLiteral("/device/name")) : model, .unit = Bs};
        g.traces = {{key + QStringLiteral("read"), QStringLiteral("read")}, {key + QStringLiteral("write"), QStringLiteral("written")}};
        g.add(QStringLiteral("read"), QStringLiteral("READ"), say(read, Bs));
        g.add(QStringLiteral("write"), QStringLiteral("WRITTEN"), say(written, Bs));
        g.rows.append(Row{QStringLiteral("busy"), QStringLiteral("BUSY"), say(busy, QStringLiteral("%")), busy >= 95 ? 1 : 0, std::isnan(busy) ? -1 : busy / 100, {}});
        const double queue = per(10, 1e-3);
        g.add(QStringLiteral("queue"), QStringLiteral("QUEUE, MEAN"), std::isnan(queue) ? Wait : QString::number(queue, 'f', 2));
        g.add(QStringLiteral("flight"), QStringLiteral("IN FLIGHT NOW"), QString::number(n(8)));
        if (f.size() >= 15 && n(11) > 0)
            g.add(QStringLiteral("trim"), QStringLiteral("DISCARDED"), say(per(13, 512), Bs));
        g.add(QStringLiteral("total"), QStringLiteral("SINCE BOOT"), QStringLiteral("%1 read, %2 written").arg(say(double(n(2)) * 512, QStringLiteral("B")), say(double(n(6)) * 512, QStringLiteral("B"))));

        put(g);

        Group ops{.key = dev + QStringLiteral(".ops"), .title = QStringLiteral("OPERATIONS"), .tag = dev, .unit = Ps};
        for (const auto &[i, k, label] : {std::tuple{0, "reads", "READS"}, std::tuple{4, "writes", "WRITES"}, std::tuple{15, "flushes", "FLUSHES"}}) {
            if (i >= f.size())
                continue;
            const double v = per(i);
            if (!std::isnan(v))
                point(key + QLatin1String(k), v);
            ops.add(QLatin1String(k), QLatin1String(label), say(v, Ps));
            ops.traces.append({key + QLatin1String(k), QString::fromLatin1(label).toLower()});
        }
        ops.add(QStringLiteral("merged"), QStringLiteral("JOINED TO OTHERS"), say(per(1) + per(5), Ps));
        put(ops);

        Group wait{.key = dev + QStringLiteral(".wait"), .title = QStringLiteral("LATENCY"), .tag = dev, .unit = Ms};
        wait.add(QStringLiteral("rlat"), QStringLiteral("A READ TAKES"), each(3, 0, "rlat"));
        wait.add(QStringLiteral("wlat"), QStringLiteral("A WRITE TAKES"), each(7, 4, "wlat"));
        wait.traces = {{key + QStringLiteral("rlat"), QStringLiteral("read")}, {key + QStringLiteral("wlat"), QStringLiteral("write")}};
        if (f.size() >= 17) {
            wait.add(QStringLiteral("flat"), QStringLiteral("A FLUSH TAKES"), each(16, 15, "flat"));
            wait.traces.append({key + QStringLiteral("flat"), QStringLiteral("flush")});
        }
        put(wait);

        g = Group{.key = dev + QStringLiteral(".facts"), .title = QStringLiteral("THE DRIVE"), .tag = dev, .unit = Degrees, .top = 100};
        // its temperature: a sensor of the drive itself, or of its controller
        const QString own = QFileInfo(dir + QStringLiteral("/device")).canonicalFilePath();
        bool warm = false;
        for (const Chip &chip : chips()) {
            if (chip.device.isEmpty() || (chip.device != own && !own.startsWith(chip.device + QLatin1Char('/'))) || (chip.name != QLatin1String("nvme") && chip.name != QLatin1String("drivetemp")))
                continue;
            if (chip.asleep) {
                g.add(QStringLiteral("temp"), QStringLiteral("TEMPERATURE"), QStringLiteral("asleep"));
                warm = true;
                continue;
            }
            for (const Sensor &s : sense(chip)) {
                g.add(QStringLiteral("temp.") + s.key, s.label.startsWith(QLatin1String("temp")) ? QStringLiteral("TEMPERATURE") : QStringLiteral("TEMP, ") + s.label.toUpper(), say(s.value, s.unit),
                      s.alarm || (s.crit > 0 && s.value >= s.crit) ? 2 : s.max > 0 && s.value >= s.max ? 1 : 0);
                point(key + s.key, s.value);
                g.traces.append({key + s.key, s.label});
                warm = true;
            }
        }
        if (!warm)
            g.add(QStringLiteral("temp"), QStringLiteral("TEMPERATURE"), QStringLiteral("no sensor"));

        g.add(QStringLiteral("size"), QStringLiteral("SIZE"), say(sectors * 512, QStringLiteral("B")));
        const QString turns = word(dir + QStringLiteral("/queue/rotational"));
        if (!turns.isEmpty())
            g.add(QStringLiteral("kind"), QStringLiteral("KIND"), dev.startsWith(QLatin1String("nvme")) ? QStringLiteral("NVMe") : turns == QLatin1String("1") ? QStringLiteral("spinning disk") : QStringLiteral("solid state"));
        QString sched = word(dir + QStringLiteral("/queue/scheduler"));
        const int a = sched.indexOf(QLatin1Char('[')), b = sched.indexOf(QLatin1Char(']'));
        if (a >= 0 && b > a)
            sched = sched.mid(a + 1, b - a - 1);
        if (!sched.isEmpty())
            g.add(QStringLiteral("sched"), QStringLiteral("SCHEDULER"), sched + QStringLiteral(", ") + word(dir + QStringLiteral("/queue/nr_requests")) + QStringLiteral(" requests"));
        const QString cache = word(dir + QStringLiteral("/queue/write_cache"));
        if (!cache.isEmpty())
            g.add(QStringLiteral("cache"), QStringLiteral("WRITE CACHE"), cache);
        QString rev = word(dir + QStringLiteral("/device/firmware_rev"));
        if (rev.isEmpty())
            rev = word(dir + QStringLiteral("/device/rev"));
        if (!rev.isEmpty())
            g.add(QStringLiteral("rev"), QStringLiteral("FIRMWARE"), rev);
        const QString speed = word(dir + QStringLiteral("/device/device/current_link_speed"));
        if (!speed.isEmpty() && !speed.startsWith(QLatin1String("Unknown")))
            g.add(QStringLiteral("link"), QStringLiteral("PCIE LINK"), speed.section(QLatin1Char(' '), 0, 1) + QStringLiteral(", ") + word(dir + QStringLiteral("/device/device/current_link_width")) + QStringLiteral(" lanes"));
        // (SystemMonitor adds what askSmart() found)
        put(g);
    }

    over.tag = count == 1 ? QStringLiteral("1 DISK") : QStringLiteral("%1 DISKS").arg(count);
    if (count == 0) {
        over.note = QStringLiteral("No disk on this machine");
        over.tag.clear();
        put(Group{.key = QStringLiteral("none"), .title = QStringLiteral("DISKS"), .note = over.note});
    } else {
        if (settled) {
            point(QStringLiteral("disk.read"), readAll);
            point(QStringLiteral("disk.write"), writeAll);
        }
        over.traces = {{QStringLiteral("disk.read"), QStringLiteral("read")}, {QStringLiteral("disk.write"), QStringLiteral("written")}};
        over.add(QStringLiteral("read"), QStringLiteral("READ"), settled ? say(readAll, Bs) : Wait);
        over.add(QStringLiteral("write"), QStringLiteral("WRITTEN"), settled ? say(writeAll, Bs) : Wait);
        over.rows.append(Row{QStringLiteral("busy"), QStringLiteral("BUSIEST"), settled ? busyName + QStringLiteral(", ") + say(busiest, QStringLiteral("%")) : Wait, busiest >= 95 ? 1 : 0, settled ? busiest / 100 : -1, {}});
    }
    const Group stall = pressure(QStringLiteral("io"));
    if (!stall.rows.isEmpty())
        over.add(QStringLiteral("psi"), QStringLiteral("STALLED"), stall.rows.first().text, stall.rows.first().level);
    put(stall);
    if (!rest.rows.isEmpty())
        put(rest);
    head(over);
}

// A drive's own record, as UDisks keeps it (it reads the drives itself, as
// root, now and then): asked over busctl, which wakes no drive and needs no
// leave. Not read from the drive: that takes root.
Smart askSmart(const QHash<QString, QString> &drives)
{
    Smart out{.asked = drives, .rows = {}, .note = {}};
    const auto ask = [](const QStringList &args) {
        QProcess p;
        p.setStandardErrorFile(QProcess::nullDevice());
        criticality::dieWithParent(p);
        p.start(QStringLiteral("busctl"), QStringList{QStringLiteral("--system"), QStringLiteral("--json=short"), QStringLiteral("--timeout=3"), QStringLiteral("call"), QStringLiteral("org.freedesktop.UDisks2")} + args);
        if (!p.waitForFinished(5000)) {
            p.kill();
            p.waitForFinished(500);
            return QJsonValue();
        }
        return QJsonDocument::fromJson(p.readAllStandardOutput()).object().value(QStringLiteral("data")).toArray().at(0);
    };
    const QJsonObject all = ask({QStringLiteral("/org/freedesktop/UDisks2"), QStringLiteral("org.freedesktop.DBus.ObjectManager"), QStringLiteral("GetManagedObjects")}).toObject();
    if (all.isEmpty()) {
        out.note = QStringLiteral("UDisks does not answer");
        return out;
    }
    const QString blocks = QStringLiteral("/org/freedesktop/UDisks2/block_devices/");
    for (auto it = all.begin(); it != all.end(); ++it) {
        if (!it.key().startsWith(blocks))
            continue;
        const QString dev = it.key().mid(blocks.size());
        if (!drives.contains(dev))
            continue;
        const auto prop = [](const QJsonObject &o, const char *name) { return o.value(QLatin1String(name)).toObject().value(QStringLiteral("data")); };
        const QString drive = prop(it.value().toObject().value(QStringLiteral("org.freedesktop.UDisks2.Block")).toObject(), "Drive").toString();
        const QJsonObject faces = all.value(drive).toObject();
        const QJsonObject ata = faces.value(QStringLiteral("org.freedesktop.UDisks2.Drive.Ata")).toObject();
        const QJsonObject nvme = faces.value(QStringLiteral("org.freedesktop.UDisks2.NVMe.Controller")).toObject();
        QList<Row> rows;
        const auto add = [&](const char *key, const QString &label, const QString &text, int level = 0) {
            rows.append(Row{QStringLiteral("smart.") + QLatin1String(key), label, text, level, -1, {}});
        };
        if (!nvme.isEmpty()) {
            QStringList warnings;
            for (const QJsonValue &w : prop(nvme, "SmartCriticalWarning").toArray())
                warnings.append(w.toString());
            add("health", QStringLiteral("SMART"), warnings.isEmpty() ? QStringLiteral("no warning") : warnings.join(QStringLiteral(", ")), warnings.isEmpty() ? 0 : 2);
            add("hours", QStringLiteral("POWERED ON"), sayTime(prop(nvme, "SmartPowerOnHours").toDouble() * 3600));
            const QJsonObject more = ask({drive, QStringLiteral("org.freedesktop.UDisks2.NVMe.Controller"), QStringLiteral("SmartGetAttributes"), QStringLiteral("a{sv}"), QStringLiteral("0")}).toObject();
            const auto num = [&](const char *name) { return prop(more, name).toDouble(-1); };
            if (num("percent_used") >= 0)
                add("worn", QStringLiteral("LIFE USED"), say(num("percent_used"), QStringLiteral("%")), num("percent_used") >= 95 ? 2 : num("percent_used") >= 80 ? 1 : 0);
            if (num("avail_spare") >= 0)
                add("spare", QStringLiteral("SPARE LEFT"), say(num("avail_spare"), QStringLiteral("%")), num("avail_spare") <= num("spare_thresh") ? 2 : 0);
            if (num("total_data_read") >= 0)
                add("read", QStringLiteral("READ IN ITS LIFE"), say(num("total_data_read"), QStringLiteral("B")));
            if (num("total_data_written") >= 0)
                add("written", QStringLiteral("WRITTEN IN ITS LIFE"), say(num("total_data_written"), QStringLiteral("B")));
            if (num("media_errors") >= 0)
                add("media", QStringLiteral("MEDIA ERRORS"), QString::number(num("media_errors"), 'f', 0), num("media_errors") > 0 ? 2 : 0);
            if (num("power_cycles") >= 0)
                add("cycles", QStringLiteral("SWITCHED ON"), sayTimes(num("power_cycles")));
            if (num("unsafe_shutdowns") >= 0)
                add("unsafe", QStringLiteral("CUT OFF"), sayTimes(num("unsafe_shutdowns")));
        } else if (prop(ata, "SmartSupported").toBool() && prop(ata, "SmartEnabled").toBool()) {
            const bool failing = prop(ata, "SmartFailing").toBool();
            add("health", QStringLiteral("SMART"), failing ? QStringLiteral("failing") : QStringLiteral("no warning"), failing ? 2 : 0);
            add("hours", QStringLiteral("POWERED ON"), sayTime(prop(ata, "SmartPowerOnSeconds").toDouble()));
            const double bad = prop(ata, "SmartNumBadSectors").toDouble(-1);
            if (bad >= 0)
                add("bad", QStringLiteral("BAD SECTORS"), QString::number(bad, 'f', 0), bad > 0 ? 2 : 0);
            const double past = prop(ata, "SmartNumAttributesFailedInThePast").toDouble(-1);
            if (past >= 0)
                add("past", QStringLiteral("FAILED BEFORE"), QString::number(past, 'f', 0) + QStringLiteral(" attributes"), past > 0 ? 1 : 0);
        } else {
            continue;
        }
        out.rows.insert(dev, rows);
    }
    return out;
}

// ---- network ----------------------------------------------------------------

void Reader::network()
{
    static const QString Bs = QStringLiteral("B/s"), Ps = QStringLiteral("/s");
    const QString base = path(QStringLiteral("/sys/class/net/"));
    Group over{.title = QStringLiteral("NETWORK"), .unit = Bs};
    Group rest{.key = QStringLiteral("virtual"), .title = QStringLiteral("VIRTUAL INTERFACES"), .tag = QStringLiteral("COUNTED AGAIN IN THE ONE UNDER THEM")};
    rest.heads = {QStringLiteral("NAME"), QStringLiteral("STATE"), QStringLiteral("IN"), QStringLiteral("OUT"), QStringLiteral("DROPPED")};

    // the counters: name: rx {bytes packets errs drop fifo frame compressed
    // multicast} tx {bytes packets errs drop fifo colls carrier compressed}
    double in = 0, out = 0;
    int adapters = 0;
    bool settled = false;
    quint64 lost = 0;
    QStringList up;
    const QByteArray dev = slurp(path(QStringLiteral("/proc/net/dev")));
    for (const QByteArray &line : dev.split('\n')) {
        const int colon = line.lastIndexOf(':');
        const QList<QByteArray> f = colon < 0 ? QList<QByteArray>{} : line.mid(colon + 1).simplified().split(' ');
        if (f.size() < 16)
            continue;
        const QString name = QString::fromUtf8(line.left(colon).trimmed());
        const QString dir = base + name, key = QStringLiteral("net.") + name + QLatin1Char('.');
        const auto n = [&](int i) { return f[i].toULongLong(); };
        const auto per = [&](const char *what, int i, bool shown = false) {
            double moved = 0, seconds = 0;
            if (!delta(key + QLatin1String(what), n(i), moved, seconds))
                return qQNaN();
            if (shown)
                point(key + QLatin1String(what), moved / seconds);
            return moved / seconds;
        };
        const bool real = QFileInfo::exists(dir + QStringLiteral("/device"));
        const QString state = word(dir + QStringLiteral("/operstate"));
        const double rx = per("rx", 0, true), tx = per("tx", 8, true);
        const quint64 errors = n(2) + n(10), drops = n(3) + n(11);
        if (!real) {
            rest.rows.append(Row{name, name, {}, 0, -1, {name, state == QLatin1String("unknown") || state.isEmpty() ? QStringLiteral("up") : state, say(rx, Bs), say(tx, Bs), QString::number(drops)}});
            continue;
        }
        ++adapters;
        lost += errors;
        if (state == QLatin1String("up"))
            up.append(name);
        if (!std::isnan(rx) && !std::isnan(tx)) {
            in += rx;
            out += tx;
            settled = true;
        }
        const double rxp = per("rxp", 1, true), txp = per("txp", 9, true);
        double e[4];
        int i = 0;
        for (const auto &[what, at] : {std::pair{"rxe", 2}, std::pair{"txe", 10}, std::pair{"rxd", 3}, std::pair{"txd", 11}})
            e[i++] = per(what, at);
        if (!m_full)
            continue;

        Group g{.key = name, .title = name.toUpper(), .tag = state.toUpper(), .unit = Bs};
        g.traces = {{key + QStringLiteral("rx"), QStringLiteral("in")}, {key + QStringLiteral("tx"), QStringLiteral("out")}};
        g.add(QStringLiteral("rx"), QStringLiteral("IN"), say(rx, Bs));
        g.add(QStringLiteral("tx"), QStringLiteral("OUT"), say(tx, Bs));
        Group packets{.key = name + QStringLiteral(".packets"), .title = QStringLiteral("PACKETS"), .tag = name, .unit = Ps};
        packets.traces = {{key + QStringLiteral("rxp"), QStringLiteral("in")}, {key + QStringLiteral("txp"), QStringLiteral("out")}};
        packets.add(QStringLiteral("rxp"), QStringLiteral("IN"), say(rxp, Ps));
        packets.add(QStringLiteral("txp"), QStringLiteral("OUT"), say(txp, Ps));
        if (rxp > 0)
            packets.add(QStringLiteral("size"), QStringLiteral("MEAN SIZE IN"), say(rx / rxp, QStringLiteral("B")));
        const auto since = [&](const QString &row, const QString &label, double now, quint64 all) {
            packets.add(row, label, QStringLiteral("%1, %2 since boot").arg(say(now, Ps)).arg(all), now > 0 ? 1 : 0);
        };
        since(QStringLiteral("rxe"), QStringLiteral("ERRORS IN"), e[0], n(2));
        since(QStringLiteral("txe"), QStringLiteral("ERRORS OUT"), e[1], n(10));
        since(QStringLiteral("rxd"), QStringLiteral("DROPPED IN"), e[2], n(3));
        since(QStringLiteral("txd"), QStringLiteral("DROPPED OUT"), e[3], n(11));
        g.add(QStringLiteral("total"), QStringLiteral("SINCE BOOT"), QStringLiteral("%1 in, %2 out").arg(say(double(n(0)), QStringLiteral("B")), say(double(n(8)), QStringLiteral("B"))));
        const double speed = number(dir + QStringLiteral("/speed"));
        if (speed > 0)
            g.add(QStringLiteral("speed"), QStringLiteral("LINK"), QStringLiteral("%1 Mb/s, %2 duplex").arg(speed).arg(word(dir + QStringLiteral("/duplex"))));
        for (const auto &[file, label] : {std::pair{"mtu", "MTU"}, std::pair{"tx_queue_len", "SEND QUEUE"}, std::pair{"carrier_down_count", "LINK LOST"}}) {
            const QString w = word(dir + QLatin1Char('/') + QLatin1String(file));
            if (!w.isEmpty())
                g.add(QLatin1String(file), QLatin1String(label), QLatin1String(file) == QLatin1String("carrier_down_count") ? sayTimes(w.toDouble()) : w);
        }
        const QString driver = linkName(dir + QStringLiteral("/device/driver"));
        if (!driver.isEmpty())
            g.add(QStringLiteral("driver"), QStringLiteral("DRIVER"), driver);
        // (Wi-Fi: link quality, level, noise)
        for (const QByteArray &w : slurp(path(QStringLiteral("/proc/net/wireless"))).split('\n')) {
            const QList<QByteArray> q = w.simplified().split(' ');
            if (q.size() >= 5 && q[0] == name.toUtf8() + ':')
                g.add(QStringLiteral("signal"), QStringLiteral("SIGNAL"), QStringLiteral("%1 dBm, quality %2").arg(QString::fromLatin1(q[3]).remove(QLatin1Char('.')), QString::fromLatin1(q[2]).remove(QLatin1Char('.'))));
        }
        put(g);
        put(packets);
    }

    over.tag = adapters == 1 ? QStringLiteral("1 ADAPTER") : QStringLiteral("%1 ADAPTERS").arg(adapters);
    if (adapters == 0) {
        over.tag.clear();
        over.note = QStringLiteral("No network adapter on this machine");
        put(Group{.key = QStringLiteral("none"), .title = QStringLiteral("NETWORK"), .note = over.note});
    } else {
        if (settled) {
            point(QStringLiteral("net.rx"), in);
            point(QStringLiteral("net.tx"), out);
        }
        over.traces = {{QStringLiteral("net.rx"), QStringLiteral("in")}, {QStringLiteral("net.tx"), QStringLiteral("out")}};
        over.add(QStringLiteral("rx"), QStringLiteral("IN"), settled ? say(in, Bs) : Wait);
        over.add(QStringLiteral("tx"), QStringLiteral("OUT"), settled ? say(out, Bs) : Wait);
        over.add(QStringLiteral("up"), QStringLiteral("LINK UP"), up.isEmpty() ? QStringLiteral("none") : up.join(QStringLiteral(", ")));
        over.add(QStringLiteral("errors"), QStringLiteral("ERRORS SINCE BOOT"), QString::number(lost));
    }

    // ---- the protocols: "Tcp: names" then "Tcp: values"
    const auto pairs = [&](const QString &file) {
        QHash<QByteArray, quint64> t;
        const QList<QByteArray> lines = slurp(path(file)).split('\n');
        for (int i = 0; i + 1 < lines.size(); i += 2) {
            const QList<QByteArray> k = lines[i].simplified().split(' '), v = lines[i + 1].simplified().split(' ');
            for (int j = 1; j < k.size() && j < v.size(); ++j)
                t.insert(k[0] + k[j], v[j].toULongLong());
        }
        return t;
    };
    Group proto{.key = QStringLiteral("proto"), .title = QStringLiteral("TCP AND UDP"), .unit = Ps};
    auto snmp = pairs(QStringLiteral("/proc/net/snmp"));
    if (m_full)
        snmp.insert(pairs(QStringLiteral("/proc/net/netstat")));
    if (snmp.contains("Tcp:CurrEstab"))
        proto.add(QStringLiteral("estab"), QStringLiteral("TCP CONNECTIONS"), QString::number(snmp.value("Tcp:CurrEstab")));
    const struct {
        const char *name, *label;
        bool bad;
    } lines[] = {{"Tcp:InSegs", "SEGMENTS IN", false}, {"Tcp:OutSegs", "SEGMENTS OUT", false}, {"Tcp:RetransSegs", "SENT AGAIN", false},
                 {"TcpExt:TCPTimeouts", "TIMED OUT", false}, {"TcpExt:TCPLostRetransmit", "LOST AGAIN", false},
                 {"Tcp:ActiveOpens", "OPENED", false}, {"Tcp:PassiveOpens", "ACCEPTED", false}, {"Tcp:EstabResets", "RESET", false},
                 {"TcpExt:ListenDrops", "REFUSED, QUEUE FULL", true}, {"Udp:InDatagrams", "UDP IN", false}, {"Udp:OutDatagrams", "UDP OUT", false},
                 {"Udp:RcvbufErrors", "UDP LOST, READER SLOW", true}};
    for (const auto &l : lines) {
        if (!snmp.contains(l.name))
            continue;
        const QString text = rate(QStringLiteral("snmp.") + QLatin1String(l.name), snmp.value(l.name), Ps);
        const bool now = l.bad && !text.startsWith(QLatin1Char('0')) && text != Wait;
        proto.add(QLatin1String(l.name), QLatin1String(l.label), text, now ? 1 : 0);
        if (QLatin1String(l.name) == QLatin1String("Tcp:RetransSegs") && adapters > 0)
            over.add(QStringLiteral("retrans"), QStringLiteral("SENT AGAIN"), text);
    }
    proto.traces = {{QStringLiteral("snmp.Tcp:InSegs"), QStringLiteral("in")}, {QStringLiteral("snmp.Tcp:OutSegs"), QStringLiteral("out")}, {QStringLiteral("snmp.Tcp:RetransSegs"), QStringLiteral("sent again")}};
    head(over);
    if (!m_full)
        return;
    const QList<QByteArray> socks = slurp(path(QStringLiteral("/proc/net/sockstat"))).simplified().split(' ');
    if (socks.size() > 2 && socks[0] == "sockets:")
        proto.add(QStringLiteral("socks"), QStringLiteral("SOCKETS"), QString::fromLatin1(socks[2]));
    const QString tracked = word(path(QStringLiteral("/proc/sys/net/netfilter/nf_conntrack_count")));
    if (!tracked.isEmpty())
        proto.add(QStringLiteral("track"), QStringLiteral("TRACKED BY THE FIREWALL"), tracked + QStringLiteral(" of ") + word(path(QStringLiteral("/proc/sys/net/netfilter/nf_conntrack_max"))));
    // each processor's receive queue: packets, dropped, squeezed, in hex
    quint64 dropped = 0, squeezed = 0;
    bool soft = false;
    for (const QByteArray &line : slurp(path(QStringLiteral("/proc/net/softnet_stat"))).split('\n')) {
        const QList<QByteArray> f = line.simplified().split(' ');
        if (f.size() < 3)
            continue;
        dropped += f[1].toULongLong(nullptr, 16);
        squeezed += f[2].toULongLong(nullptr, 16);
        soft = true;
    }
    if (soft)
        proto.add(QStringLiteral("soft"), QStringLiteral("RECEIVE QUEUES"), QStringLiteral("%1 dropped, %2 cut short").arg(dropped).arg(squeezed), dropped > 0 ? 1 : 0);
    const QString control = word(path(QStringLiteral("/proc/sys/net/ipv4/tcp_congestion_control")));
    if (!control.isEmpty())
        proto.add(QStringLiteral("cc"), QStringLiteral("CONGESTION CONTROL"), control);
    if (proto.rows.isEmpty())
        proto.note = QStringLiteral("The kernel gives no protocol counters here");
    put(proto);
    if (!rest.rows.isEmpty())
        put(rest);
}

} // namespace sysread
