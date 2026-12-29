// plugin/src/portscan.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "portscan.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QRegularExpression>

#include <algorithm>
#include <libudev.h>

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

// four hex digits of "0x10de"
QString hexWord(const QString &file)
{
    return attr(file).section(QLatin1Char('x'), -1).toLower().left(4);
}

// what the system's list of devices has for `key`: the maker and the model
std::pair<QString, QString> listedAs(const QString &key)
{
    std::pair<QString, QString> out;
    udev *u = udev_new();
    if (udev_hwdb *db = u ? udev_hwdb_new(u) : nullptr) {
        udev_list_entry *said = udev_hwdb_get_properties_list_entry(db, key.toLatin1().constData(), 0);
        if (udev_list_entry *maker = udev_list_entry_get_by_name(said, "ID_VENDOR_FROM_DATABASE"))
            out.first = plainName(QString::fromUtf8(udev_list_entry_get_value(maker)));
        if (udev_list_entry *model = udev_list_entry_get_by_name(said, "ID_MODEL_FROM_DATABASE"))
            out.second = plainName(QString::fromUtf8(udev_list_entry_get_value(model)));
        udev_hwdb_unref(db);
    }
    if (u)
        udev_unref(u);
    return out;
}

QString soldAs(const QString &vendor, const QString &device, const QString &subVendor, const QString &subDevice)
{
    const QString model = listedAs(QStringLiteral("pci:v0000%1d0000%2sv0000%3sd0000%4bc00sc00i00").arg(vendor.toUpper(), device.toUpper(), subVendor.toUpper(), subDevice.toUpper())).second;
    // ("AD104 [GeForce RTX 4070]": the name it is sold by)
    static const QRegularExpression sold(QStringLiteral("\\[([^\\]]+)\\]"));
    const auto m = sold.match(model);
    return m.hasMatch() ? m.captured(1) : model;
}

// The PCI device that `path` (a real path) is of, put on the list once.
// Its address, or "".
QString notePci(Scan &out, const QString &path, const QString &sys)
{
    const QString devices = sys + QStringLiteral("/devices/");
    if (!path.startsWith(devices))
        return {};
    const QStringList parts = path.mid(devices.size()).split(QLatin1Char('/'));
    Pci p;
    qsizetype last = -1;
    for (qsizetype i = 0; i < parts.size(); ++i) {
        if (!pciName().match(parts.at(i)).hasMatch())
            continue;
        // (each bridge by its device number alone, after the first: its bus
        // number is dealt out)
        const bool same = last >= 0 && parts.at(last).section(QLatin1Char(':'), 0, 0) == parts.at(i).section(QLatin1Char(':'), 0, 0);
        p.path = same ? p.path + QLatin1Char('/') + parts.at(i).section(QLatin1Char(':'), 2) : parts.at(i);
        last = i;
    }
    if (last < 0)
        return {};
    p.address = parts.at(last);
    if (out.pciAt(p.address))
        return p.address;
    const QString dir = devices + parts.mid(0, last + 1).join(QLatin1Char('/'));
    const QString above = dir.section(QLatin1Char('/'), 0, -2);
    const QString first = QFileInfo::exists(above + QLatin1Char('/') + p.slot() + QStringLiteral(".0")) ? above + QLatin1Char('/') + p.slot() + QStringLiteral(".0") : dir;
    p.vendor = hexWord(first + QStringLiteral("/vendor"));
    p.device = hexWord(first + QStringLiteral("/device"));
    p.subVendor = hexWord(first + QStringLiteral("/subsystem_vendor"));
    p.subDevice = hexWord(first + QStringLiteral("/subsystem_device"));
    p.kind = attr(first + QStringLiteral("/class")).mid(2, 2).toInt(nullptr, 16);
    p.dock = pluggedIn(dir, sys);
    // Nothing says "this is in a slot" to a user without root, so it is
    // guessed, and the user can say otherwise. On the board are: what is on
    // the first bus; what the firmware numbers as on-board; what AMD makes
    // that is no graphics card (its chipsets), and what is in one package
    // with that (a processor's graphics); and, but for graphics, what bears
    // the board maker's own mark, as the host bridge does.
    p.onBoard = !p.path.contains(QLatin1Char('/'));
    for (const char *mark : {"/index", "/acpi_index", "/label"})
        p.onBoard = p.onBoard || QFileInfo::exists(dir + QLatin1String(mark)) || QFileInfo::exists(first + QLatin1String(mark));
    for (const QString &sibling : namesIn(above)) {
        if (sibling.startsWith(p.slot() + QLatin1Char('.')) && hexWord(above + QLatin1Char('/') + sibling + QStringLiteral("/vendor")) == QLatin1String("1022"))
            p.onBoard = true;
    }
    // (Intel's and AMD's own marks are on many a card too, and 0000 is none)
    static const QStringList anyones{QString(), QStringLiteral("0000"), QStringLiteral("8086"), QStringLiteral("1022")};
    if (p.kind != 0x03 && !anyones.contains(p.subVendor)) {
        const QString root = devices + parts.at(0) + QLatin1Char('/');
        for (const QString &host : namesIn(root)) {
            if (host.endsWith(QLatin1String(":00:00.0")) && hexWord(root + host + QStringLiteral("/subsystem_vendor")) == p.subVendor)
                p.onBoard = true;
        }
    }
    if (!p.onBoard && !p.vendor.isEmpty())
        p.name = soldAs(p.vendor, p.device, p.subVendor, p.subDevice);
    out.pci << p;
    return p.address;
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
        notePci(out, parent, sys);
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
                h.dev = device;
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
            t.plain = chosenWord(attr(dir + QStringLiteral("/power_role"))) == QLatin1String("source");
            for (const QString &mode : namesIn(partner)) {
                t.plain = t.plain && !mode.startsWith(name + QStringLiteral("-partner."));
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

void readJacks(Scan &out, const QString &sys, const QString &proc, const QList<RawJack> &raw)
{
    // the sound cards by their own names, for which PCI device each is
    QHash<QString, QString> cards;
    static const QRegularExpression cardName(QStringLiteral("^card\\d+$"));
    for (const QString &name : namesIn(sys + QStringLiteral("/class/sound"))) {
        const QString dir = sys + QStringLiteral("/class/sound/") + name;
        if (name.contains(cardName))
            cards.insert(attr(dir + QStringLiteral("/id")), QFileInfo(dir).canonicalFilePath());
    }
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
        const QString at = cards.value(r.card);
        if (!at.contains(QLatin1String("/usb")))
            j.pci = notePci(out, at, sys);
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
    static const QRegularExpression builtIn(QStringLiteral("^card\\d+-(eDP|LVDS|DSI)-\\d+$"));
    const QString base = sys + QStringLiteral("/class/drm");
    QHash<QString, QString> connectors;
    for (const TypeC &t : std::as_const(out.typecs))
        connectors.insert(t.kernel, t.id);
    for (const QString &name : namesIn(base)) {
        out.machine.screen = out.machine.screen || name.contains(builtIn);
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
        v.shape = m.captured(3) == QLatin1String("VGA") ? QStringLiteral("vga") : m.captured(3).startsWith(QLatin1String("DVI")) ? QStringLiteral("dvi") : v.type;
        notePci(out, real, sys);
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
        notePci(out, real, sys);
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

const Pci *Scan::pciAt(const QString &address) const
{
    for (const Pci &p : pci) {
        if (p.address == address)
            return &p;
    }
    return nullptr;
}

// ---- what is needed ---------------------------------------------------------

namespace {

// the USB device a real path under it is of, the innermost: "3-2.1"
QString usbIn(const QString &path)
{
    static const QRegularExpression name(QStringLiteral("^\\d+-\\d+(\\.\\d+)*$"));
    static const QRegularExpression bus(QStringLiteral("^usb\\d+$"));
    const QStringList parts = path.split(QLatin1Char('/'));
    // (after the bus alone: an I2C device is "4-0008")
    QString out;
    for (qsizetype i = parts.lastIndexOf(bus); i >= 0 && i < parts.size(); ++i) {
        if (parts.at(i).contains(name))
            out = parts.at(i);
    }
    return out;
}

// which part of that USB device: "3-2.1:1.0"
QString partIn(const QString &path, const QString &usb)
{
    const QStringList parts = path.split(QLatin1Char('/'));
    for (qsizetype i = parts.size() - 1; i >= 0; --i) {
        if (parts.at(i).startsWith(usb + QLatin1Char(':')))
            return parts.at(i);
    }
    return {};
}

// the bits of one of an input device's capabilities, the lowest word first
QList<quint64> bitsOf(const QString &file)
{
    QList<quint64> out;
    const QStringList words = attr(file).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    for (const QString &w : words)
        out.prepend(w.toULongLong(nullptr, 16));
    return out;
}

bool bitSet(const QList<quint64> &bits, int n)
{
    return n / 64 < bits.size() && (bits.at(n / 64) >> (n % 64)) & 1;
}

void readInputs(Scan &s, const QString &sys)
{
    struct Hand {
        bool keyboard = false;
        bool pointer = false;
    };
    QHash<QString, Hand> hands; // by the device they are on
    // The Bluetooth adapters on USB: a wireless keyboard goes with its
    // adapter, and the kernel doesn't say which of several it is on.
    QStringList adapters;
    for (const QString &name : namesIn(sys + QStringLiteral("/class/bluetooth"))) {
        const QString usb = usbIn(QFileInfo(sys + QStringLiteral("/class/bluetooth/") + name).canonicalFilePath());
        if (!usb.isEmpty() && !adapters.contains(usb))
            adapters << usb;
    }
    for (const QString &adapter : std::as_const(adapters))
        s.needs[adapter].radio = true;
    const QString base = sys + QStringLiteral("/class/input");
    for (const QString &name : namesIn(base)) {
        const QString dir = base + QLatin1Char('/') + name;
        if (!name.startsWith(QLatin1String("input")))
            continue;
        const QString real = QFileInfo(dir).canonicalFilePath();
        // (made by a program, such as a key remapper: a wireless keyboard's
        // is under virtual/misc)
        if (real.contains(QLatin1String("/devices/virtual/input/")))
            continue;
        const QString caps = dir + QStringLiteral("/capabilities");
        const QList<quint64> keys = bitsOf(caps + QStringLiteral("/key"));
        const QList<quint64> rel = bitsOf(caps + QStringLiteral("/rel"));
        const QList<quint64> abs = bitsOf(caps + QStringLiteral("/abs"));
        const QString usb = usbIn(real);
        // (any key of a keyboard's main block or its number pad, any way to
        // move a pointer: less than this is a headset's volume, or a gamepad)
        if (!usb.isEmpty()) {
            bool types = false;
            for (int key = 1; key <= 96; ++key)
                types = types || bitSet(keys, key);
            const bool touched = bitSet(keys, 0x110) || bitSet(keys, 0x140) || bitSet(keys, 0x14a) || bitSet(keys, 0x14b);
            Need &n = s.needs[usb];
            n.input = n.input || types || bitSet(rel, 0) || bitSet(rel, 1) || (bitSet(abs, 0) && bitSet(abs, 1) && touched);
            n.parts << partIn(real, usb);
        }
        // letters and the space bar; a direction and a button (left, or touch)
        const bool keyboard = bitSet(keys, 16) && bitSet(keys, 30) && bitSet(keys, 44) && bitSet(keys, 57);
        const bool pointer = (bitSet(rel, 0) && bitSet(rel, 1) && bitSet(keys, 0x110)) || (bitSet(abs, 0) && bitSet(abs, 1) && bitSet(keys, 0x14a));
        if (!keyboard && !pointer)
            continue;
        if (usb.isEmpty() && attr(dir + QStringLiteral("/id/bustype")) == QLatin1String("0005") && !adapters.isEmpty()) {
            if (adapters.size() == 1) {
                Hand &h = hands[adapters.first()];
                h.keyboard = h.keyboard || keyboard;
                h.pointer = h.pointer || pointer;
                continue;
            }
            for (const QString &adapter : std::as_const(adapters)) {
                Need &n = s.needs[adapter];
                n.keyboard = n.keyboard || keyboard;
                n.pointer = n.pointer || pointer;
            }
            continue;
        }
        // (on PS/2 the kernel may have a keyboard that nobody plugged in, and
        // a security key types too: neither is one to be left with)
        if (usb.isEmpty() ? real.contains(QLatin1String("/serio")) : attr(dir + QStringLiteral("/id/vendor")) == QLatin1String("1050"))
            continue;
        Hand &h = hands[usb.isEmpty() ? real.section(QStringLiteral("/input/"), 0, 0) : usb];
        h.keyboard = h.keyboard || keyboard;
        h.pointer = h.pointer || pointer;
    }
    for (auto it = hands.cbegin(); it != hands.cend(); ++it) {
        const bool usb = !it.key().contains(QLatin1Char('/'));
        // Many a mouse calls itself a keyboard too, and a wireless receiver
        // is both with nothing paired to it: such a one is not counted on
        // to be there when another is taken out.
        if (it->keyboard != it->pointer)
            (it->keyboard ? s.keyboards : s.pointers) << (usb ? it.key() : QString());
        if (usb) {
            Need &n = s.needs[it.key()];
            n.keyboard = n.keyboard || it->keyboard;
            n.pointer = n.pointer || it->pointer;
        }
    }
}

void readDrives(Scan &s, const QString &sys, const QString &proc)
{
    const QString base = sys + QStringLiteral("/class/block");
    const QStringList names = namesIn(base);
    // what is mounted and what swap is on, by the block device's name (what
    // this process can see of it: inOtherHands has the rest)
    QHash<QString, QStringList> mounted;
    QHash<QString, QString> byNumber; // "8:1" to "sda1"
    QHash<QString, QString> mapped;   // a mapper's name to "dm-0"
    for (const QString &name : names) {
        byNumber.insert(attr(base + QLatin1Char('/') + name + QStringLiteral("/dev")), name);
        const QString mapper = attr(base + QLatin1Char('/') + name + QStringLiteral("/dm/name"));
        if (!mapper.isEmpty())
            mapped.insert(mapper, name);
    }
    const auto blockOf = [&](const QString &source) {
        const QString last = source.section(QLatin1Char('/'), -1);
        if (source.startsWith(QLatin1String("/dev/mapper/")))
            return mapped.value(last);
        if (!source.startsWith(QLatin1String("/dev/")))
            return QString();
        // ("/dev/disk/by-uuid/...")
        return names.contains(last) ? last : QFileInfo(source).canonicalFilePath().section(QLatin1Char('/'), -1);
    };
    // a loop device or a zram that is laid over a drive, of which the drive
    // itself says nothing
    QHash<QString, QStringList> laidOver;
    for (const QString &name : names) {
        for (const char *file : {"/loop/backing_file", "/backing_dev"}) {
            if (const QString under = blockOf(attr(base + QLatin1Char('/') + name + QLatin1String(file))); !under.isEmpty())
                laidOver[under] << name;
        }
    }
    // A file system that is on, wherever: in a container or a service with
    // mounts of its own, or off its place and still in use. Most kinds list
    // the drives they are on.
    QStringList kinds;
    for (const QString &top : {sys + QStringLiteral("/fs/"), proc + QStringLiteral("/fs/")}) {
        for (const QString &fs : namesIn(top))
            kinds << top + fs + QLatin1Char('/');
    }
    QStringList spread; // the drives of each btrfs and bcachefs
    for (const QString &fs : namesIn(sys + QStringLiteral("/fs/btrfs")))
        spread << QDir(sys + QStringLiteral("/fs/btrfs/") + fs + QStringLiteral("/devices")).entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::System);
    for (const QString &fs : namesIn(sys + QStringLiteral("/fs/bcachefs"))) {
        const QString at = sys + QStringLiteral("/fs/bcachefs/") + fs + QLatin1Char('/');
        for (const QString &dev : namesIn(at)) {
            if (dev.startsWith(QLatin1String("dev-")))
                spread << linkName(at + dev + QStringLiteral("/block"));
        }
    }
    const auto inOtherHands = [&](const QString &block) {
        return spread.contains(block) || std::any_of(kinds.begin(), kinds.end(), [&](const QString &at) { return QFileInfo::exists(at + block); });
    };
    bool pools = false;
    const QStringList mounts = QString::fromUtf8(attrBytes(proc + QStringLiteral("/self/mountinfo"), 1024 * 1024)).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    // (nothing read, or a mount of some drive that can't be told which: any
    // of them may be the one)
    bool blind = mounts.isEmpty();
    for (const QString &line : mounts) {
        const QStringList cells = line.split(QLatin1Char(' '));
        const qsizetype dash = cells.indexOf(QStringLiteral("-"));
        if (cells.size() < 5 || dash < 0 || dash + 2 >= cells.size())
            continue;
        pools = pools || cells.at(dash + 1) == QLatin1String("zfs");
        const QString where = QString(cells.at(4)).replace(QStringLiteral("\\040"), QStringLiteral(" "));
        // (a btrfs has a number of its own, and is known by its source; a
        // bcachefs names every drive it is on)
        QStringList blocks{byNumber.value(cells.at(2))};
        for (const QString &source : cells.at(dash + 2).split(QLatin1Char(':'))) {
            blocks << blockOf(source);
            blind = blind || (blocks.first().isEmpty() && !names.contains(blocks.last()) && source.startsWith(QLatin1String("/dev/")) && source != QLatin1String("/dev/fuse"));
        }
        // A program of root's that shows files (FUSE) may have them from a
        // drive it opened itself. (Not one that has them from another
        // machine, "box:/srv", nor the containers' own.)
        const QString kind = cells.at(dash + 1), from = cells.at(dash + 2);
        blind = blind || (kind.startsWith(QLatin1String("fuse")) && kind != QLatin1String("fusectl") && kind != QLatin1String("fuse.lxcfs")
                          && cells.last().split(QLatin1Char(',')).contains(QLatin1String("user_id=0")) && !from.contains(QLatin1Char(':'))
                          && std::none_of(blocks.begin(), blocks.end(), [](const QString &b) { return !b.isEmpty(); }));
        for (const QString &block : std::as_const(blocks)) {
            if (!block.isEmpty() && !mounted[block].contains(where))
                mounted[block] << where;
        }
    }
    // a btrfs on several drives is mounted from one of them, by the list above
    for (const QString &fs : namesIn(sys + QStringLiteral("/fs/btrfs"))) {
        const QStringList members = QDir(sys + QStringLiteral("/fs/btrfs/") + fs + QStringLiteral("/devices")).entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::System, QDir::Name);
        QStringList where;
        for (const QString &m : members)
            where << mounted.value(m);
        for (const QString &m : members) {
            for (const QString &w : std::as_const(where)) {
                if (!mounted[m].contains(w))
                    mounted[m] << w;
            }
        }
    }
    pools = pools || QFileInfo::exists(proc + QStringLiteral("/spl/kstat/zfs/arcstats"));
    QStringList swaps;
    for (const QString &line : QString::fromUtf8(attrBytes(proc + QStringLiteral("/swaps"), 65536)).split(QLatin1Char('\n'), Qt::SkipEmptyParts))
        swaps << blockOf(line.section(QLatin1Char(' '), 0, 0).section(QLatin1Char('\t'), 0, 0));

    static const QStringList system{QStringLiteral("/"), QStringLiteral("/nix"), QStringLiteral("/nix/store"), QStringLiteral("/usr"), QStringLiteral("/boot"),
                                    QStringLiteral("/boot/efi"), QStringLiteral("/efi"), QStringLiteral("/var"), QStringLiteral("/home")};
    for (const QString &name : names) {
        const QString real = QFileInfo(base + QLatin1Char('/') + name).canonicalFilePath();
        const QString usb = usbIn(real);
        if (usb.isEmpty())
            continue;
        Need &need = s.needs[usb];
        need.drive = true;
        need.parts << partIn(real, usb);
        // the drive's part and whatever is made of it (a crypt, a volume, an array)
        QStringList all{name};
        for (qsizetype i = 0; i < all.size() && all.size() < 64; ++i) {
            for (const QString &over : namesIn(base + QLatin1Char('/') + all.at(i) + QStringLiteral("/holders")) + laidOver.value(all.at(i))) {
                if (!all.contains(over))
                    all << over;
            }
        }
        QString why;
        for (const QString &block : std::as_const(all)) {
            for (const QString &where : mounted.value(block)) {
                if (system.contains(where))
                    why = QStringLiteral("the running system is on it");
                else if (why.isEmpty())
                    why = QStringLiteral("it is mounted at %1").arg(plainName(where));
            }
            if (why.isEmpty() && swaps.contains(block))
                why = QStringLiteral("it holds swap");
        }
        if (why.isEmpty() && std::any_of(all.begin(), all.end(), inOtherHands))
            why = QStringLiteral("a file system on it is in use");
        if (why.isEmpty() && all.size() > 1)
            why = QStringLiteral("a volume that is open is on it");
        // (an image being copied onto it has no more to show than this)
        const QStringList underWay = attr(base + QLatin1Char('/') + name + QStringLiteral("/inflight")).split(QLatin1Char(' '), Qt::SkipEmptyParts);
        if (why.isEmpty() && std::any_of(underWay.begin(), underWay.end(), [](const QString &n) { return n != QLatin1String("0"); }))
            why = QStringLiteral("it is being read or written just now");
        if (why.isEmpty() && pools)
            why = QStringLiteral("it may be part of a storage pool");
        if (why.isEmpty() && blind)
            why = QStringLiteral("whether it is mounted can't be told");
        if (!why.isEmpty() && (need.busy.isEmpty() || why.startsWith(QLatin1String("the running"))))
            need.busy = why;
    }
}

// The network, where it comes in by USB or by a socket of its own. A cable
// may go only if nothing at all is seen to use it.
void readLinks(Scan &s, const QString &sys, const QString &proc)
{
    const QString base = sys + QStringLiteral("/class/net");
    const QStringList names = namesIn(base);
    const auto lines = [&](const char *file) { return QString::fromUtf8(attrBytes(proc + QLatin1String(file), 1024 * 1024)).split(QLatin1Char('\n'), Qt::SkipEmptyParts); };
    QStringList used; // some way goes by these, if not the way out
    const auto by = [](QStringList &list, const QString &name) {
        if (!name.isEmpty() && name != QLatin1String("lo") && !list.contains(name))
            list << name;
    };
    const QStringList four = lines("/net/route"); // (its first line is there with no route)
    for (const QString &line : four) {
        const QStringList cells = line.split(QLatin1Char('\t'), Qt::SkipEmptyParts);
        if (cells.size() <= 7 || cells.at(0) == QLatin1String("Iface"))
            continue;
        by(used, cells.at(0).trimmed());
        if (cells.at(1) == QLatin1String("00000000") && cells.at(7).trimmed() == QLatin1String("00000000"))
            by(s.routes, cells.at(0).trimmed());
    }
    for (const QString &line : lines("/net/ipv6_route")) {
        const QStringList cells = line.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        // (every interface that is up has the link's own and the multicast)
        if (cells.size() <= 9 || cells.at(0).startsWith(QLatin1String("fe80")) || cells.at(0).startsWith(QLatin1String("ff")))
            continue;
        by(used, cells.at(9).trimmed());
        if (cells.at(0) == QString(32, QLatin1Char('0')) && cells.at(1) == QLatin1String("00"))
            by(s.routes, cells.at(9).trimmed());
    }
    // (a route in a table of its own is not in that list, but who was spoken
    // to by it is known; 0x0 is one that never answered)
    for (const QString &line : lines("/net/arp")) {
        const QStringList cells = line.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        if (cells.size() == 6 && cells.at(2).startsWith(QLatin1String("0x")) && cells.at(2) != QLatin1String("0x0"))
            by(used, cells.at(5));
    }
    // What a bridge, a bond or a VLAN is made of, and that in turn. A tunnel
    // is made of nothing the kernel tells: any cable may be under it.
    const auto entries = [&](const QString &name, const QString &begin) {
        QStringList out;
        for (const QString &e : QDir(base + QLatin1Char('/') + name).entryList({begin + QLatin1Char('*')}, QDir::AllEntries | QDir::NoDotAndDotDot | QDir::System))
            out << e.mid(begin.size());
        return out;
    };
    bool tunnel = false;
    for (QStringList *list : {&s.routes, &used}) {
        for (qsizetype i = 0; i < list->size() && i < 64; ++i) {
            const QStringList under = entries(list->at(i), QStringLiteral("lower_"));
            tunnel = tunnel || (list == &s.routes && under.isEmpty() && !QFileInfo::exists(base + QLatin1Char('/') + list->at(i) + QStringLiteral("/device")));
            for (const QString &u : under)
                by(*list, u);
        }
    }
    const auto busy = [&](const QString &name, bool on = true) {
        if (s.routes.contains(name))
            return QStringLiteral("the network comes in by it");
        if (used.contains(name) || !entries(name, QStringLiteral("upper_")).isEmpty())
            return QStringLiteral("a network that is in use is on it");
        if (!on)
            return QString();
        if (tunnel)
            return QStringLiteral("the network may come in by it");
        return four.isEmpty() ? QStringLiteral("whether the network comes in by it can't be told") : QString();
    };
    for (Net &n : s.nets)
        n.busy = busy(n.name);
    for (const QString &name : names) {
        const QString dir = base + QLatin1Char('/') + name;
        const QString real = QFileInfo(dir + QStringLiteral("/device")).canonicalFilePath();
        const QString usb = usbIn(real);
        if (usb.isEmpty())
            continue;
        Need &need = s.needs[usb];
        need.parts << partIn(real, usb);
        // (carrier can't be read of one that is down; one that has lost its
        // network for a moment still has the routes)
        const bool on = attr(dir + QStringLiteral("/carrier")) == QLatin1String("1");
        need.link = need.link || on;
        if (need.busy.isEmpty())
            need.busy = busy(name, on);
    }
}

// Whether each USB device is known through and through (Need::known), once
// what is on it has been read: by its interfaces, each of which must be of a
// kind that does no harm by going, or have the input, the drive or the
// network on it that its kind promises.
void readParts(Scan &s, const QString &sys)
{
    static const QRegularExpression deviceName(QStringLiteral("^\\d+-\\d+(\\.\\d+)*$"));
    const QString devices = sys + QStringLiteral("/bus/usb/devices");
    for (const QString &name : namesIn(devices)) {
        if (!name.contains(deviceName))
            continue;
        Need &need = s.needs[name];
        const QString dir = devices + QLatin1Char('/') + name;
        QStringList faces = namesIn(dir);
        faces.removeIf([&](const QString &f) { return !f.startsWith(name + QLatin1Char(':')); });
        need.known = !faces.isEmpty();
        for (const QString &face : std::as_const(faces)) {
            const auto word = [&](const char *file) { return attr(dir + QLatin1Char('/') + face + QLatin1String(file)); };
            const QString kind = word("/bInterfaceClass"), sub = word("/bInterfaceSubClass"), how = word("/bInterfaceProtocol");
            const bool there = need.parts.contains(face);
            // (a receiver whose keyboard is asleep, or not paired yet, still
            // says that it is one)
            if (kind == QLatin1String("03") && sub == QLatin1String("01") && (how == QLatin1String("01") || how == QLatin1String("02")))
                need.input = true;
            if (kind == QLatin1String("e0") && sub == QLatin1String("01") && how == QLatin1String("01"))
                need.radio = true;
            need.printer = need.printer || kind == QLatin1String("07");
            // sound, video, a printer, a hub's own; HID, storage and networks
            // with what they are for (a network's second interface is mere data)
            const bool fine = kind == QLatin1String("01") || kind == QLatin1String("07") || kind == QLatin1String("0e") || kind == QLatin1String("09") || there
                || (kind == QLatin1String("0a") && need.link);
            // (a program or a virtual machine that has it to itself, as a
            // printer's has while it prints)
            need.known = need.known && fine && linkName(dir + QLatin1Char('/') + face + QStringLiteral("/driver")) != QLatin1String("usbfs");
        }
    }
}

// a screen on a USB adapter or in a dock
void readScreensOnUsb(Scan &s, const QString &sys)
{
    const QString why = QStringLiteral("a screen may be on it");
    const QString base = sys + QStringLiteral("/class/drm");
    for (const QString &name : namesIn(base)) {
        const QString usb = usbIn(QFileInfo(base + QLatin1Char('/') + name).canonicalFilePath());
        if (!usb.isEmpty() && attr(base + QLatin1Char('/') + name + QStringLiteral("/status")) == QLatin1String("connected"))
            s.needs[usb].busy = why;
    }
    // (DisplayLink's are drawn by a program: the kernel has no line from the
    // screen to the device)
    for (const Half &h : std::as_const(s.halves)) {
        if (h.occupied && attr(sys + QStringLiteral("/bus/usb/devices/") + h.dev + QStringLiteral("/idVendor")) == QLatin1String("17e9"))
            s.needs[h.dev].busy = why;
    }
}

// "USB device 0424:3803" helps nobody to find it
void nameTheNameless(Scan &s, const QString &sys)
{
    for (Half &h : s.halves) {
        if (!h.occupied || !h.device.startsWith(QLatin1String("USB device")))
            continue;
        const QString dir = sys + QStringLiteral("/bus/usb/devices/") + h.dev;
        const QString vendor = attr(dir + QStringLiteral("/idVendor")).toUpper(), product = attr(dir + QStringLiteral("/idProduct")).toUpper();
        if (vendor.size() != 4 || product.size() != 4)
            continue;
        const auto [maker, model] = listedAs(QStringLiteral("usb:v%1p%2").arg(vendor, product));
        static const QRegularExpression aside(QStringLiteral("\\s*\\([^)]*\\)"));
        static const QRegularExpression firm(QStringLiteral(",? (Inc|Corp|Ltd|Co)\\.?(?=,|$)"));
        const QString short_ = QString(maker).remove(aside).remove(firm).trimmed();
        if (!model.isEmpty())
            h.device = plainName(short_ + QLatin1Char(' ') + model, 60);
        else if (!short_.isEmpty())
            h.device = plainName(short_, 40) + (h.holdsHub ? QStringLiteral(" hub") : QStringLiteral(" USB device"));
    }
}

} // namespace

void readNeeds(Scan &s, const QString &root)
{
    const QString sys = root.isEmpty() ? QStringLiteral("/sys") : QFileInfo(root + QStringLiteral("/sys")).canonicalFilePath();
    if (sys.isEmpty())
        return;
    readInputs(s, sys);
    readDrives(s, sys, root + QStringLiteral("/proc"));
    readLinks(s, sys, root + QStringLiteral("/proc"));
    readScreensOnUsb(s, sys);
    readParts(s, sys);
    nameTheNameless(s, sys);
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
    out.machine.boardVendor = plainName(attr(dmi + QStringLiteral("board_vendor")));
    out.machine.boardName = plainName(attr(dmi + QStringLiteral("board_name")));
    out.machine.chassis = attr(dmi + QStringLiteral("chassis_type")).toInt();
    readTypeC(out, sys); // (first: the others are linked to it)
    readUsb(out, sys);
    readJacks(out, sys, proc, raw);
    readVideo(out, sys);
    readNet(out, sys);
    readCards(out, sys);
    readPower(out, sys);
    readDocks(out, sys);
    return out;
}

} // namespace portmap
