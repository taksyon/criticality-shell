// plugin/src/portscan.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "portscan.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QRegularExpression>

#include <algorithm>

namespace portmap {

namespace {

// a sysfs attribute is a page at most; what a made-up machine holds, no more
QByteArray attrBytes(const QString &path, qint64 most = 4096)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Unbuffered))
        return {};
    return f.read(most);
}

QString attr(const QString &path)
{
    return QString::fromUtf8(attrBytes(path)).trimmed();
}

QStringList namesIn(const QString &dir)
{
    return QDir(dir).entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System | QDir::Hidden, QDir::Name);
}

// the last name of what a link points at, whether or not that is there
QString linkName(const QString &path)
{
    const QString to = QFile::symLinkTarget(path);
    return to.isEmpty() ? QString() : to.section(QLatin1Char('/'), -1);
}

bool yes(const QString &s)
{
    return s == QLatin1String("yes") || s == QLatin1String("1");
}

// the chosen word of a list such as "source [sink]"
QString chosenWord(const QString &s)
{
    static const QRegularExpression re(QStringLiteral("\\[([^\\]]+)\\]"));
    const auto m = re.match(s);
    return m.hasMatch() ? m.captured(1) : s;
}

const QRegularExpression &pciName()
{
    static const QRegularExpression re(QStringLiteral("^[0-9a-f]{4,}:[0-9a-f]{2}:[0-9a-f]{2}\\.[0-7]$"));
    return re;
}

// A name for the device at `path` (a real path) that is the same after a
// reboot: the nearest PCI device's address, else its path under
// /sys/devices.
QString steadyName(const QString &path, const QString &sys)
{
    const QStringList parts = path.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    for (qsizetype i = parts.size() - 1; i >= 0; --i) {
        if (pciName().match(parts.at(i)).hasMatch())
            return QStringLiteral("pci-") + parts.at(i);
    }
    const QString devices = sys + QStringLiteral("/devices/");
    return path.startsWith(devices) ? path.mid(devices.size()) : path;
}

// Whether a device came with a dock: the kernel marks what is behind an
// outward-facing PCIe port (Thunderbolt's tunnels) as removable.
bool pluggedIn(const QString &path, const QString &sys)
{
    QString at = path;
    while (at.size() > sys.size() && at.startsWith(sys)) {
        if (pciName().match(at.section(QLatin1Char('/'), -1)).hasMatch()
            && attr(at + QStringLiteral("/removable")) == QLatin1String("removable"))
            return true;
        at = at.section(QLatin1Char('/'), 0, -2);
    }
    return false;
}

Place placeOf(const QString &dir)
{
    const QString at = dir + QStringLiteral("/physical_location");
    Place p;
    p.panel = attr(at + QStringLiteral("/panel"));
    p.there = !p.panel.isEmpty();
    if (!p.there)
        return p;
    p.horizontal = attr(at + QStringLiteral("/horizontal_position"));
    p.vertical = attr(at + QStringLiteral("/vertical_position"));
    p.lid = yes(attr(at + QStringLiteral("/lid")));
    p.dock = yes(attr(at + QStringLiteral("/dock")));
    return p;
}

// ---- USB -------------------------------------------------------------------

QString usbName(const QString &dir)
{
    const QString product = plainName(attr(dir + QStringLiteral("/product")));
    if (!product.isEmpty())
        return product;
    const QString maker = plainName(attr(dir + QStringLiteral("/manufacturer")), 40);
    if (!maker.isEmpty())
        return maker + QStringLiteral(" USB device");
    const QString vendor = attr(dir + QStringLiteral("/idVendor"));
    return vendor.isEmpty() ? QStringLiteral("USB device")
                            : QStringLiteral("USB device ") + plainName(vendor + QLatin1Char(':') + attr(dir + QStringLiteral("/idProduct")), 20);
}

struct Bus {
    int number = 0;
    int side = 2;
    QString controller;
    bool dock = false;
};

// one hub's ports (a root hub's, or a plugged one's)
struct HubAt {
    QString ports;  // the interface directory its ports are in
    QString prefix; // of the ports' names: "usb3-port", "3-2-port"
    QString chain;  // "" for a root hub, "2" or "2.1" for others
};

void readUsb(Scan &out, const QString &sys)
{
    const QString devices = sys + QStringLiteral("/bus/usb/devices");
    const QStringList names = namesIn(devices);
    QHash<int, Bus> buses;
    for (const QString &name : names) {
        bool ok = false;
        const int n = name.startsWith(QLatin1String("usb")) ? name.mid(3).toInt(&ok) : 0;
        if (!ok)
            continue;
        Bus bus;
        bus.number = n;
        // (the root hub's own speed says which side it is: 480 or less, or
        // 5000 and up)
        bus.side = attr(devices + QLatin1Char('/') + name + QStringLiteral("/speed")).toDouble() >= 5000 ? 3 : 2;
        const QString real = QFileInfo(devices + QLatin1Char('/') + name).canonicalFilePath();
        const QString parent = real.section(QLatin1Char('/'), 0, -2);
        bus.controller = steadyName(parent, sys);
        bus.dock = pluggedIn(parent, sys);
        buses.insert(n, bus);
    }

    // every device by the name the kernel gives it: "3-2", "3-2.1"
    static const QRegularExpression deviceName(QStringLiteral("^(\\d+)-(\\d+(?:\\.\\d+)*)$"));
    QHash<QString, QString> kernelToId; // "usb4-port1" to its id
    QHash<QString, QString> peers;      // id to the peer's kernel name
    QHash<QString, QString> links;      // id to the connector's kernel name

    const auto portsOf = [&](const Bus &bus, const HubAt &hub) {
        const QString base = bus.controller + QStringLiteral("/usb") + QString::number(bus.side);
        for (const QString &port : namesIn(hub.ports)) {
            if (!port.startsWith(hub.prefix))
                continue;
            bool ok = false;
            const int number = port.mid(hub.prefix.size()).toInt(&ok);
            if (!ok)
                continue;
            const QString dir = hub.ports + QLatin1Char('/') + port;
            const QString chain = hub.chain.isEmpty() ? QString::number(number) : hub.chain + QLatin1Char('.') + QString::number(number);
            Half h;
            h.id = base + QLatin1Char('/') + chain;
            h.kernel = port;
            h.side = bus.side;
            h.controller = bus.controller;
            h.dock = bus.dock;
            h.hub = hub.chain.isEmpty() ? QString() : base + QLatin1Char('/') + hub.chain;
            h.connect = attr(dir + QStringLiteral("/connect_type"));
            h.place = placeOf(dir);
            kernelToId.insert(port, h.id);
            peers.insert(h.id, linkName(dir + QStringLiteral("/peer")));
            links.insert(h.id, linkName(dir + QStringLiteral("/connector")));

            const QString device = QString::number(bus.number) + QLatin1Char('-') + chain;
            const QString at = devices + QLatin1Char('/') + device;
            if (names.contains(device)) {
                h.occupied = true;
                h.device = usbName(at);
                h.holdsHub = attr(at + QStringLiteral("/bDeviceClass")) == QLatin1String("09");
                h.fixed = attr(at + QStringLiteral("/removable")) == QLatin1String("fixed");
                h.mbps = attr(at + QStringLiteral("/speed")).toDouble();
                for (const QString &other : names) {
                    if (other.startsWith(device + QLatin1Char('.')) && !other.contains(QLatin1Char(':'))
                        && attr(devices + QLatin1Char('/') + other + QStringLiteral("/bDeviceClass")) != QLatin1String("09"))
                        h.behind << usbName(devices + QLatin1Char('/') + other);
                }
            }
            out.halves << h;
        }
    };

    QList<int> order = buses.keys();
    std::sort(order.begin(), order.end());
    for (const int n : std::as_const(order)) {
        const Bus &bus = buses[n];
        const QString number = QString::number(n);
        portsOf(bus, {devices + QStringLiteral("/usb") + number + QLatin1Char('/') + number + QStringLiteral("-0:1.0"),
                      QStringLiteral("usb") + number + QStringLiteral("-port"), QString()});
    }
    for (const QString &name : names) {
        const auto m = deviceName.match(name);
        if (!m.hasMatch() || !buses.contains(m.captured(1).toInt()))
            continue;
        if (attr(devices + QLatin1Char('/') + name + QStringLiteral("/bDeviceClass")) != QLatin1String("09"))
            continue;
        portsOf(buses[m.captured(1).toInt()],
                {devices + QLatin1Char('/') + name + QLatin1Char('/') + name + QStringLiteral(":1.0"), name + QStringLiteral("-port"), m.captured(2)});
    }

    QHash<QString, QString> connectors;
    for (const TypeC &t : std::as_const(out.typecs))
        connectors.insert(t.kernel, t.id);
    for (Half &h : out.halves) {
        h.peer = kernelToId.value(peers.value(h.id));
        h.typec = connectors.value(links.value(h.id));
    }
}

// ---- USB-C -----------------------------------------------------------------

void readTypeC(Scan &out, const QString &sys)
{
    const QString base = sys + QStringLiteral("/class/typec");
    static const QRegularExpression portName(QStringLiteral("^port(\\d+)$"));
    QList<std::pair<int, QString>> found;
    for (const QString &name : namesIn(base)) {
        const auto m = portName.match(name);
        if (m.hasMatch())
            found << std::pair(m.captured(1).toInt(), name);
    }
    std::sort(found.begin(), found.end());
    // (the numbers go by who came first when there is more than one
    // controller: its device, and the place among that one's, does not)
    QHash<QString, int> ofOne;
    for (const auto &[number, name] : std::as_const(found)) {
        const QString dir = base + QLatin1Char('/') + name;
        QString parent = QFileInfo(dir).canonicalFilePath().section(QLatin1Char('/'), 0, -2);
        if (parent.endsWith(QLatin1String("/typec")))
            parent = parent.section(QLatin1Char('/'), 0, -2);
        const QString devices = sys + QStringLiteral("/devices/");
        const QString owner = parent.startsWith(devices) ? parent.mid(devices.size()) : QStringLiteral("typec");
        TypeC t;
        t.kernel = name;
        t.id = QStringLiteral("typec-") + owner + QLatin1Char('#') + QString::number(ofOne[owner]++);
        const QString partner = QFileInfo::exists(dir + QLatin1Char('/') + name + QStringLiteral("-partner"))
            ? dir + QLatin1Char('/') + name + QStringLiteral("-partner")
            : base + QLatin1Char('/') + name + QStringLiteral("-partner");
        t.partner = QFileInfo::exists(partner);
        t.charging = t.partner && chosenWord(attr(dir + QStringLiteral("/power_role"))) == QLatin1String("sink");
        if (t.partner) {
            for (const QString &mode : namesIn(partner)) {
                if (mode.startsWith(name + QStringLiteral("-partner.")) && attr(partner + QLatin1Char('/') + mode + QStringLiteral("/svid")) == QLatin1String("ff01")
                    && yes(attr(partner + QLatin1Char('/') + mode + QStringLiteral("/active"))))
                    t.display = true;
            }
        }
        out.typecs << t;
    }
}

// ---- the jacks -------------------------------------------------------------

QList<RawJack> madeUpJacks(const QString &file)
{
    QList<RawJack> out;
    const QString text = QString::fromUtf8(attrBytes(file, 65536));
    for (const QString &line : text.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
        const QStringList cells = line.split(QLatin1Char('\t'));
        if (cells.size() == 3)
            out << RawJack{cells.at(0), cells.at(1), cells.at(2).trimmed() == QLatin1String("1")};
    }
    return out;
}

// the side the card's codec was set up with: "[Jack] HP Out at Ext Right"
QString jackSide(const QString &proc, const QString &card, bool mic)
{
    static const QRegularExpression pin(QStringLiteral("Pin Default 0x[0-9a-f]+: \\[Jack\\] (HP Out|Line Out|Mic|Line In) at Ext (Left|Right|Front|Rear)"));
    const QString base = proc + QStringLiteral("/asound");
    QString said;
    for (const QString &dir : QDir(base).entryList({QStringLiteral("card*")}, QDir::Dirs)) {
        if (attr(base + QLatin1Char('/') + dir + QStringLiteral("/id")) != card)
            continue;
        for (const QString &codec : QDir(base + QLatin1Char('/') + dir).entryList({QStringLiteral("codec*")}, QDir::Files)) {
            auto it = pin.globalMatch(QString::fromUtf8(attrBytes(base + QLatin1Char('/') + dir + QLatin1Char('/') + codec, 262144)));
            while (it.hasNext()) {
                const auto m = it.next();
                const bool in = m.captured(1) == QLatin1String("Mic") || m.captured(1) == QLatin1String("Line In");
                if (in != mic)
                    continue;
                const QString side = m.captured(2) == QLatin1String("Rear") ? QStringLiteral("back") : m.captured(2).toLower();
                if (!said.isEmpty() && said != side)
                    return {}; // two answers are none
                said = side;
            }
        }
    }
    return said;
}

void readJacks(Scan &out, const QString &proc, const QList<RawJack> &raw)
{
    static const QRegularExpression notOurs(QStringLiteral("Phantom|HDMI|\\bDP\\b|Dock|Internal|Speaker"));
    static const QRegularExpression head(QStringLiteral("^(.*?)(?:Headphone|Headset)"));
    // a headset socket has a control for its headphones and another for
    // its microphone: one hole in the case, so one jack here
    QHash<QString, int> family;
    for (const RawJack &r : raw) {
        if (!r.name.contains(QLatin1String("Jack")) || r.name.contains(notOurs))
            continue;
        const auto m = head.match(r.name);
        const QString key = r.card + QLatin1Char('/') + (m.hasMatch() ? m.captured(1) + QStringLiteral("Headphone") : r.name);
        const bool phones = r.name.contains(QLatin1String("Headphone")) && !r.name.contains(QLatin1String("Mic"));
        if (family.contains(key)) {
            Jack &j = out.jacks[family.value(key)];
            j.on = j.on || r.on;
            if (phones)
                j.name = plainName(r.name);
            continue;
        }
        Jack j;
        j.id = QStringLiteral("jack-") + key;
        j.name = plainName(r.name);
        j.on = r.on;
        j.side = jackSide(proc, r.card, !m.hasMatch() && r.name.contains(QLatin1String("Mic")));
        family.insert(key, int(out.jacks.size()));
        out.jacks << j;
    }
}

// ---- the other sockets -----------------------------------------------------

QString screenName(const QByteArray &edid)
{
    if (edid.size() < 128)
        return {};
    for (int at = 54; at <= 108; at += 18) {
        if (edid.at(at) == 0 && edid.at(at + 1) == 0 && uchar(edid.at(at + 3)) == 0xfc)
            return plainName(QString::fromLatin1(edid.mid(at + 5, 13)).section(QLatin1Char('\n'), 0, 0), 20);
    }
    return {};
}

void readVideo(Scan &out, const QString &sys)
{
    static const QRegularExpression connector(QStringLiteral("^(card\\d+)-((HDMI-[AB]|DP|VGA|DVI-[A-Z])-\\d+)$"));
    const QString base = sys + QStringLiteral("/class/drm");
    QHash<QString, QString> connectors;
    for (const TypeC &t : std::as_const(out.typecs))
        connectors.insert(t.kernel, t.id);
    for (const QString &name : namesIn(base)) {
        const auto m = connector.match(name);
        if (!m.hasMatch())
            continue;
        const QString dir = base + QLatin1Char('/') + name;
        const QString real = QFileInfo(dir).canonicalFilePath();
        // (a dock's own graphics, or DisplayLink's, is no socket of this machine)
        if (pluggedIn(real, sys) || real.contains(QLatin1String("evdi")) || real.contains(QLatin1String("/usb")))
            continue;
        Video v;
        v.id = steadyName(real.section(QStringLiteral("/drm/"), 0, 0), sys) + QLatin1Char('/') + m.captured(2);
        v.name = m.captured(2);
        v.type = m.captured(3).startsWith(QLatin1String("HDMI")) ? QStringLiteral("hdmi")
            : m.captured(3) == QLatin1String("DP")              ? QStringLiteral("displayport")
                                                                : QStringLiteral("other");
        v.typec = connectors.value(linkName(dir + QStringLiteral("/typec_connector")));
        v.on = attr(dir + QStringLiteral("/status")) == QLatin1String("connected");
        if (v.on)
            v.screen = screenName(attrBytes(dir + QStringLiteral("/edid")));
        out.videos << v;
    }
}

void readNet(Scan &out, const QString &sys)
{
    const QString base = sys + QStringLiteral("/class/net");
    for (const QString &name : namesIn(base)) {
        const QString dir = base + QLatin1Char('/') + name;
        if (attr(dir + QStringLiteral("/type")) != QLatin1String("1") || !QFileInfo::exists(dir + QStringLiteral("/device"))
            || QFileInfo::exists(dir + QStringLiteral("/wireless")) || QFileInfo::exists(dir + QStringLiteral("/phy80211"))
            || attr(dir + QStringLiteral("/uevent")).contains(QLatin1String("DEVTYPE=")))
            continue;
        const QString real = QFileInfo(dir + QStringLiteral("/device")).canonicalFilePath();
        if (real.contains(QLatin1String("/usb")) || real.contains(QLatin1String("/virtual/")) || real.contains(QLatin1String("/virtio")) || pluggedIn(real, sys))
            continue;
        Net n;
        n.id = QStringLiteral("net-") + steadyName(real, sys);
        n.name = plainName(name, 20);
        n.on = attr(dir + QStringLiteral("/carrier")) == QLatin1String("1");
        n.mbps = n.on ? std::max(0, attr(dir + QStringLiteral("/speed")).toInt()) : 0;
        out.nets << n;
    }
}

void readCards(Scan &out, const QString &sys)
{
    const QString base = sys + QStringLiteral("/class/mmc_host");
    QHash<QString, int> ofOne;
    for (const QString &name : namesIn(base)) {
        const QString dir = base + QLatin1Char('/') + name;
        const QString real = QFileInfo(dir).canonicalFilePath();
        if (real.contains(QLatin1String("/usb")) || pluggedIn(real, sys))
            continue;
        const QString owner = steadyName(real.section(QStringLiteral("/mmc_host/"), 0, 0), sys);
        CardSlot s;
        s.id = QStringLiteral("sd-") + owner + QLatin1Char('#') + QString::number(ofOne[owner]++);
        bool inside = false;
        for (const QString &card : namesIn(dir)) {
            if (!card.startsWith(name + QLatin1Char(':')))
                continue;
            const QString type = attr(dir + QLatin1Char('/') + card + QStringLiteral("/type"));
            // (soldered storage, and a radio on the same kind of bus)
            inside = inside || type == QLatin1String("MMC") || type == QLatin1String("SDIO");
            s.on = s.on || type == QLatin1String("SD");
            s.card = plainName(attr(dir + QLatin1Char('/') + card + QStringLiteral("/name")), 20);
        }
        if (!inside)
            out.cards << s;
    }
}

void readPower(Scan &out, const QString &sys)
{
    const QString base = sys + QStringLiteral("/class/power_supply");
    for (const QString &name : namesIn(base)) {
        const QString dir = base + QLatin1Char('/') + name;
        const QString type = attr(dir + QStringLiteral("/type"));
        if (type == QLatin1String("Mains"))
            out.mains << Mains{QStringLiteral("mains-") + name, attr(dir + QStringLiteral("/online")) == QLatin1String("1")};
        else if (type == QLatin1String("Battery") && attr(dir + QStringLiteral("/scope")) != QLatin1String("Device"))
            out.machine.battery = true; // (a wireless mouse's says "Device")
    }
}

void readDocks(Scan &out, const QString &sys)
{
    const QString base = sys + QStringLiteral("/bus/thunderbolt/devices");
    static const QRegularExpression router(QStringLiteral("^(\\d+)-([0-9a-f]+)$"));
    QHash<QString, QString> connectors;
    for (const TypeC &t : std::as_const(out.typecs))
        connectors.insert(t.kernel, t.id);
    for (const QString &name : namesIn(base)) {
        const auto m = router.match(name);
        const quint64 route = m.hasMatch() ? m.captured(2).toULongLong(nullptr, 16) : 0;
        // the route's low byte is the port of the machine's own router; more
        // than that is a device behind another
        if (route == 0 || route > 0xff)
            continue;
        Dock d;
        d.name = plainName(attr(base + QLatin1Char('/') + name + QStringLiteral("/device_name")));
        if (d.name.isEmpty())
            d.name = QStringLiteral("Thunderbolt device");
        const QString own = base + QLatin1Char('/') + m.captured(1) + QStringLiteral("-0/usb4_port") + QString::number(route);
        d.typec = connectors.value(linkName(own + QStringLiteral("/connector")));
        out.docks << d;
    }
}

} // namespace

bool Machine::laptop() const
{
    // portable, laptop, notebook, sub-notebook, tablet, convertible, detachable
    static const QList<int> folding{8, 9, 10, 14, 30, 31, 32};
    if (folding.contains(chassis))
        return true;
    // unsaid (no DMI, "other", "unknown"): a battery of its own says it
    return chassis <= 2 && battery;
}

const Half *Scan::half(const QString &id) const
{
    for (const Half &h : halves) {
        if (h.id == id)
            return &h;
    }
    return nullptr;
}

const TypeC *Scan::typec(const QString &id) const
{
    for (const TypeC &t : typecs) {
        if (t.id == id)
            return &t;
    }
    return nullptr;
}

QString plainName(const QString &s, int most)
{
    QString out;
    for (const QChar c : s.left(400))
        out += c.isPrint() && c != QChar::ReplacementCharacter ? c : QLatin1Char(' ');
    return out.simplified().left(most).trimmed();
}

Scan scan(const QString &root, QList<RawJack> raw)
{
    // (canonical, as every path that is held against it is)
    const QString sys = root.isEmpty() ? QStringLiteral("/sys") : QFileInfo(root + QStringLiteral("/sys")).canonicalFilePath();
    const QString proc = root + QStringLiteral("/proc");
    Scan out;
    if (!root.isEmpty())
        raw = madeUpJacks(root + QStringLiteral("/jacks"));
    if (sys.isEmpty())
        return out;
    const QString dmi = sys + QStringLiteral("/class/dmi/id/");
    out.machine.vendor = plainName(attr(dmi + QStringLiteral("sys_vendor")));
    out.machine.product = plainName(attr(dmi + QStringLiteral("product_name")));
    out.machine.version = plainName(attr(dmi + QStringLiteral("product_version")));
    out.machine.chassis = attr(dmi + QStringLiteral("chassis_type")).toInt();
    readTypeC(out, sys); // (first: the others are linked to it)
    readUsb(out, sys);
    readJacks(out, proc, raw);
    readVideo(out, sys);
    readNet(out, sys);
    readCards(out, sys);
    readPower(out, sys);
    readDocks(out, sys);
    return out;
}

} // namespace portmap
