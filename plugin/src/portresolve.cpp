// plugin/src/portresolve.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "portresolve.h"

#include <QMap>
#include <QSet>

#include <algorithm>
#include <utility>

namespace portmap {

namespace {

// which third of an edge: 0 at the start of `position`. The words are for
// one who faces that side: at the left side the hinge is to the left, at the
// right side to the right, and one behind the machine sees a seated user's
// left at the right.
int thirdOf(const QString &side, const QString &horizontal)
{
    const int seen = horizontal == QLatin1String("left") ? 0 : horizontal == QLatin1String("center") ? 1 : horizontal == QLatin1String("right") ? 2 : -1;
    if (seen < 0)
        return -1;
    return side == QLatin1String("right") || side == QLatin1String("back") ? 2 - seen : seen;
}

QString deviceOn(const Half &h)
{
    if (h.holdsHub && !h.behind.isEmpty())
        return h.device + QStringLiteral(": ") + h.behind.join(QStringLiteral(", "));
    return h.device;
}

// a hub on the machine's own board is passed over with the port it is on
bool wants(const Half &h, const QStringList &internal)
{
    return !(h.occupied && insideHub(h, internal));
}

// what is most likely in a desktop's jack, by the jack's own name
QString jackDevice(const QString &name)
{
    const auto has = [&](const char *word) { return name.contains(QLatin1String(word)); };
    return has("Headphone") || has("Headset") ? QStringLiteral("Headphones or a headset")
        : has("Mic")                          ? QStringLiteral("A microphone")
        : has("Out") || has("Speaker") || has("Surround") || has("CLFE") || has("Center")
        ? QStringLiteral("Speakers")
        : QStringLiteral("A sound cable");
}

} // namespace

QString speedWords(double mbps)
{
    if (mbps <= 0)
        return {};
    if (mbps < 480)
        return QStringLiteral("USB 1, %1 Mb/s").arg(mbps);
    if (mbps < 5000)
        return QStringLiteral("USB 2, 480 Mb/s");
    return QStringLiteral("USB 3, %1 Gb/s").arg(mbps / 1000);
}

QString missingHalf(const SavedPort &p)
{
    if (p.usb2.isEmpty() && p.usb3.isEmpty())
        return p.typec.isEmpty() ? QString() : QStringLiteral("both");
    return p.usb2.isEmpty() ? QStringLiteral("usb2") : p.usb3.isEmpty() ? QStringLiteral("usb3") : QString();
}

namespace {

// what the firmware says of each port where it can be believed at all:
// `there` false where it can't. `desk`: one port that it says nothing of (on
// a hub of the board) doesn't make the rest any truer.
QList<Place> believed(const QList<Told> &ports, bool desk = false)
{
    QList<Place> one(ports.size());
    for (qsizetype i = 0; i < ports.size(); ++i) {
        const QList<Place> &said = ports.at(i).places;
        if (said.isEmpty())
            continue;
        // (two halves of one hole can't be in two places)
        if (std::any_of(said.begin(), said.end(), [&](const Place &p) { return !(p == said.first()); }))
            continue;
        one[i] = said.first();
    }
    if (desk) {
        const auto first = std::find_if(one.begin(), one.end(), [](const Place &p) { return p.there; });
        if (std::count_if(one.begin(), one.end(), [](const Place &p) { return p.there; }) >= 2
            && std::all_of(first, one.end(), [&](const Place &p) { return !p.there || p == *first; }))
            return QList<Place>(ports.size());
    }
    // every port in the same spot is a form left as it came
    if (ports.size() >= 2 && one.first().there
        && std::all_of(one.begin(), one.end(), [&](const Place &p) { return p == one.first(); }))
        return QList<Place>(ports.size());
    for (Place &p : one)
        p.there = p.there && !p.lid && !p.dock;
    return one;
}

} // namespace

QList<Spot> spotsFromFirmware(const QList<Told> &ports)
{
    QList<Spot> out(ports.size());
    const QList<Place> one = believed(ports);
    QMap<std::pair<QString, int>, QList<qsizetype>> thirds;
    for (qsizetype i = 0; i < one.size(); ++i) {
        const Place &p = one.at(i);
        if (!p.there || !portSides().contains(p.panel))
            continue;
        const int third = thirdOf(p.panel, p.horizontal);
        if (third >= 0)
            thirds[{p.panel, third}] << i;
    }
    for (auto it = thirds.cbegin(); it != thirds.cend(); ++it) {
        const QList<qsizetype> &in = it.value();
        for (qsizetype k = 0; k < in.size(); ++k) {
            Spot &s = out[in.at(k)];
            s.good = true;
            s.side = it.key().first;
            s.position = (it.key().second + double(k + 1) / double(in.size() + 1)) / 3.0;
            s.orderKnown = in.size() == 1;
        }
    }
    return out;
}

QList<FaceSpot> faceSpotsFromFirmware(const QList<Told> &ports)
{
    static const QStringList across{QStringLiteral("left"), QStringLiteral("center"), QStringLiteral("right")};
    static const QStringList down{QStringLiteral("upper"), QStringLiteral("center"), QStringLiteral("lower")};
    QList<FaceSpot> out(ports.size());
    const QList<Place> one = believed(ports, true);
    QMap<std::pair<QString, int>, QList<qsizetype>> cells;
    for (qsizetype i = 0; i < one.size(); ++i) {
        const Place &p = one.at(i);
        const qsizetype x = across.indexOf(p.horizontal), y = down.indexOf(p.vertical);
        if (p.there && x >= 0 && y >= 0 && (p.panel == QLatin1String("top") || portSides().contains(p.panel)))
            cells[{p.panel, int(y * 3 + x)}] << i;
    }
    for (auto it = cells.cbegin(); it != cells.cend(); ++it) {
        const QList<qsizetype> &in = it.value();
        // in rows of three at most
        const qsizetype rows = (in.size() + 2) / 3;
        for (qsizetype k = 0; k < in.size(); ++k) {
            const qsizetype row = k / 3, wide = std::min<qsizetype>(3, in.size() - row * 3);
            FaceSpot &s = out[in.at(k)];
            s.good = true;
            s.face = it.key().first;
            s.x = (it.key().second % 3 + double(k % 3 + 1) / double(wide + 1)) / 3.0;
            s.y = (it.key().second / 3 + double(row + 1) / double(rows + 1)) / 3.0;
            s.orderKnown = in.size() == 1;
        }
    }
    return out;
}

bool insideHub(const Half &h, const QStringList &internal)
{
    return h.holdsHub
        && (h.fixed || h.connect == QLatin1String("hardwired") || h.connect == QLatin1String("not used") || internal.contains(h.id));
}

bool onMachine(const Scan &s, const Half &h, const QStringList &internal)
{
    QString up = h.hub;
    for (int depth = 0; !up.isEmpty() && depth < 8; ++depth) {
        const Half *hub = s.half(up);
        if (!hub || !insideHub(*hub, internal))
            return false;
        up = hub->hub;
    }
    return up.isEmpty();
}

bool onDock(const Scan &s, const Half &h, const Layout &user)
{
    if (h.dock)
        return true;
    // Firmware that doesn't mark its outward ports: a controller that wasn't
    // there with every socket empty, while a dock is, came with it. (Some
    // machines' own Thunderbolt controller only shows itself with something
    // plugged in: a port of it that was calibrated is the machine's.)
    if (s.docks.isEmpty() || user.controllers.isEmpty() || user.controllers.contains(h.controller))
        return false;
    return std::none_of(user.ports.begin(), user.ports.end(), [&](const SavedPort &p) {
        return p.usb2.startsWith(h.controller + QLatin1Char('/')) || p.usb3.startsWith(h.controller + QLatin1Char('/'));
    });
}

void bringToLife(Row &r, const Scan &s, bool desk)
{
    const Half *two = s.half(r.port.usb2);
    const Half *three = s.half(r.port.usb3);
    const TypeC *c = s.typec(r.port.typec);
    r.mapped = two || three || c;
    r.connected = false;
    r.device.clear();
    r.speed.clear();
    // the USB 3 half's word is the faster one's; a USB 3 hub is on both, and
    // what is behind it may be on either
    const Half *best = three && three->occupied ? three : two && two->occupied ? two : nullptr;
    if (best) {
        r.connected = true;
        r.device = deviceOn(*best);
        r.speed = speedWords(best->mbps);
        if (best == three && two && two->occupied && two->holdsHub && three->holdsHub) {
            QStringList behind = three->behind;
            for (const QString &d : two->behind) {
                if (!behind.contains(d))
                    behind << d;
            }
            if (!behind.isEmpty())
                r.device = three->device + QStringLiteral(": ") + behind.join(QStringLiteral(", "));
        }
    }
    if (c && c->partner) {
        r.connected = true;
        QStringList also;
        for (const Dock &d : s.docks) {
            if (d.typec == c->id)
                r.device = d.name;
        }
        for (const Video &v : s.videos) {
            if (v.typec == c->id && v.on)
                also << (v.screen.isEmpty() ? QStringLiteral("a screen") : v.screen);
        }
        if (also.isEmpty() && c->display)
            also << QStringLiteral("a screen");
        if (c->charging)
            also << QStringLiteral("charging");
        if (r.device.isEmpty())
            r.device = also.isEmpty() ? QStringLiteral("USB-C device") : also.join(QStringLiteral(", "));
        else if (!also.isEmpty())
            r.device += QStringLiteral(" (") + also.join(QStringLiteral(", ")) + QLatin1Char(')');
    }
    for (const Jack &j : s.jacks) {
        if (j.id == r.port.jack) {
            r.mapped = true;
            if (j.on) {
                r.connected = true;
                r.device = desk ? jackDevice(j.name) : QStringLiteral("Headphones or a headset");
            }
        }
    }
    for (const Video &v : s.videos) {
        if (v.id == r.port.video) {
            r.mapped = true;
            if (v.on) {
                r.connected = true;
                r.device = v.screen.isEmpty() ? QStringLiteral("A screen") : v.screen;
            }
        }
    }
    for (const Net &n : s.nets) {
        if (n.id == r.port.net) {
            r.mapped = true;
            if (n.on) {
                r.connected = true;
                // (a label beside a drawn case is narrow)
                r.device = (desk ? QStringLiteral("Cable (%1)") : QStringLiteral("Network cable (%1)")).arg(n.name);
                if (n.mbps > 0)
                    r.speed = n.mbps >= 1000 ? QStringLiteral("%1 Gb/s").arg(n.mbps / 1000.0) : QStringLiteral("%1 Mb/s").arg(n.mbps);
            }
        }
    }
    for (const CardSlot &k : s.cards) {
        if (k.id == r.port.sd) {
            r.mapped = true;
            if (k.on) {
                r.connected = true;
                r.device = k.card.isEmpty() ? QStringLiteral("SD card") : QStringLiteral("SD card ") + k.card;
            }
        }
    }
    for (const Mains &p : s.mains) {
        if (p.id == r.port.power) {
            r.mapped = true;
            if (p.on) {
                r.connected = true;
                r.device = QStringLiteral("Charger");
            }
        }
    }
}

Resolved resolve(const Scan &s, const Layout &user, const Layout &shipped, bool desk)
{
    Resolved out;
    QSet<QString> claimed;
    const auto claim = [&](const SavedPort &p) {
        for (const QString &id : p.ids())
            claimed.insert(id);
    };
    for (const SavedPort &p : user.ports)
        claim(p);

    // The other half that the firmware pairs with a calibrated one is that
    // port's too, unless another port was calibrated with it.
    const auto withPeers = [&](SavedPort p) {
        const Half *two = s.half(p.usb2);
        const Half *three = s.half(p.usb3);
        if (p.usb3.isEmpty() && two && !two->peer.isEmpty() && !claimed.contains(two->peer))
            p.usb3 = two->peer;
        else if (p.usb2.isEmpty() && three && !three->peer.isEmpty() && !claimed.contains(three->peer))
            p.usb2 = three->peer;
        for (const Half *h : {s.half(p.usb2), s.half(p.usb3)}) {
            if (h && p.typec.isEmpty() && !h->typec.isEmpty() && !claimed.contains(h->typec))
                p.typec = h->typec;
        }
        return p;
    };
    const auto add = [&](const SavedPort &saved, const QString &source, int number) {
        Row r;
        r.port = withPeers(saved);
        claim(r.port);
        const QStringList ids = saved.ids();
        r.id = ids.isEmpty() ? source + QLatin1Char('-') + QString::number(number) : ids.first();
        r.source = source;
        out.rows << r;
    };
    for (qsizetype i = 0; i < user.ports.size(); ++i)
        add(user.ports.at(i), QStringLiteral("user"), int(i));
    for (qsizetype i = 0; i < shipped.ports.size(); ++i) {
        const SavedPort &p = shipped.ports.at(i);
        const QStringList ids = p.ids();
        const bool taken = std::any_of(ids.begin(), ids.end(), [&](const QString &id) { return claimed.contains(id) || user.hidden.contains(id); });
        // (one with no ids that the user has placed too would be drawn twice)
        const bool again = !desk && ids.isEmpty() && std::any_of(user.ports.begin(), user.ports.end(), [&](const SavedPort &u) {
            return u.side == p.side && u.type == p.type && std::abs(u.position - p.position) < 0.08;
        });
        if (!taken && !again && !(user.complete && ids.isEmpty() && !desk))
            add(p, QStringLiteral("shipped"), int(i));
    }

    // ---- what no layout has ------------------------------------------------
    const QStringList internal = user.internal + shipped.internal;
    const auto passed = [&](const QString &id) { return claimed.contains(id) || user.hidden.contains(id) || internal.contains(id); };
    struct Socket {
        const Half *two = nullptr;
        const Half *three = nullptr;
    };
    const auto external = [](const Half &h) { return h.connect == QLatin1String("hotplug"); };
    const auto maybe = [](const Half &h) { return h.connect.isEmpty() || h.connect == QLatin1String("unknown"); };
    const auto counts = [&](const Half &h) {
        return !passed(h.id) && !onDock(s, h, user) && onMachine(s, h, internal) && wants(h, internal) && (external(h) || maybe(h))
            // (built in by the kernel's word, on a port nothing is said of)
            && !(maybe(h) && h.occupied && h.fixed);
    };
    const bool lacking = std::any_of(out.rows.begin(), out.rows.end(), [](const Row &r) {
        const QString half = missingHalf(r.port);
        return half == QLatin1String("usb2") || half == QLatin1String("both");
    });
    int loose2 = 0;
    int loose3 = 0;
    QList<Socket> sockets;
    for (const Half &h : s.halves) {
        if (h.side != 2 || !counts(h))
            continue;
        const Half *peer = s.half(h.peer);
        // (paired only if both say so)
        const bool paired = peer && peer->side == 3 && peer->peer == h.id;
        if (paired && passed(peer->id))
            continue;
        // Every port was gone round, and some showed only their USB 3 half (a
        // USB 3 drive in a USB-C port does): this is most likely the other
        // half of one of those, and no port more.
        if (user.complete && !paired && lacking) {
            if (external(h))
                out.loose << Loose{h.id, QStringLiteral("usb2"), QStringLiteral("USB 2 connection %1").arg(++loose2), h.occupied, deviceOn(h)};
            continue;
        }
        sockets << Socket{&h, paired ? peer : nullptr};
    }
    for (const Half &h : s.halves) {
        if (h.side != 3 || !counts(h))
            continue;
        if (std::any_of(sockets.begin(), sockets.end(), [&](const Socket &k) { return k.three == &h; }))
            continue;
        // its USB 2 half is known and is none of ours to list: no more is it
        const Half *peer = s.half(h.peer);
        if (peer && peer->peer == h.id && peer->side == 2 && passed(peer->id))
            continue;
        if (user.complete && maybe(h))
            continue;
        out.loose << Loose{h.id, QStringLiteral("usb3"), QStringLiteral("USB 3 connection %1").arg(++loose3), h.occupied, deviceOn(h)};
    }

    // (the kernel's names come as port1, port10, port2)
    if (desk) {
        const auto place = [](const Socket &k) {
            QList<int> chain;
            for (const QString &n : k.two->id.section(QLatin1Char('/'), -1).split(QLatin1Char('.')))
                chain << n.toInt();
            return std::pair(k.two->controller, chain);
        };
        std::stable_sort(sockets.begin(), sockets.end(), [&](const Socket &a, const Socket &b) { return place(a) < place(b); });
    }

    const qsizetype known = out.rows.size();
    QList<Told> told;
    const auto fresh = [&](SavedPort p, bool possible, const QList<Place> &places, const QString &hint = QString()) {
        if (possible && user.complete)
            return;
        Row r;
        r.port = std::move(p);
        r.port.side.clear();
        r.id = r.port.ids().first();
        r.possible = possible;
        r.hint = hint;
        claim(r.port);
        out.rows << r;
        told << Told{places};
    };
    int number = 0;
    for (const Socket &k : std::as_const(sockets)) {
        SavedPort p;
        p.usb2 = k.two->id;
        if (k.three)
            p.usb3 = k.three->id;
        p.typec = !k.two->typec.isEmpty() ? k.two->typec : k.three ? k.three->typec : QString();
        // (with USB-C on the machine and no link, which it is isn't known)
        p.type = !p.typec.isEmpty() ? QStringLiteral("usb-c") : s.typecs.isEmpty() ? QStringLiteral("usb-a") : QStringLiteral("other");
        p.label = (p.type == QLatin1String("other") ? QStringLiteral("USB port") : plainLabel(p.type, {})) + QLatin1Char(' ') + QString::number(++number);
        QList<Place> places;
        for (const Half *h : {k.two, k.three}) {
            if (h && h->place.there)
                places << h->place;
        }
        // (on a desktop, one with something in it is real enough)
        const bool sure = external(*k.two) || (k.three && external(*k.three)) || (desk && (k.two->occupied || (k.three && k.three->occupied)));
        fresh(p, !sure, places);
    }
    for (const Jack &j : s.jacks) {
        if (passed(j.id))
            continue;
        SavedPort p;
        p.type = QStringLiteral("audio");
        p.jack = j.id;
        p.label = QString(j.name).remove(QStringLiteral(" Jack"));
        fresh(p, false, {}, j.side);
    }
    const qsizetype hdmis = std::count_if(s.videos.begin(), s.videos.end(), [](const Video &v) { return v.type == QLatin1String("hdmi"); });
    for (const Video &v : s.videos) {
        // Pictures out of a USB-C socket have a connector here too. On a
        // machine with USB-C, a DisplayPort one is taken for that until a
        // calibration finds a screen on it with nothing on the USB-C.
        if (passed(v.id) || !v.typec.isEmpty() || (!desk && v.type == QLatin1String("displayport") && !s.typecs.isEmpty()))
            continue;
        SavedPort p;
        p.type = desk ? v.shape : v.type;
        p.video = v.id;
        p.label = desk || v.type == QLatin1String("other") ? v.name : plainLabel(v.type, {});
        // (a graphics card may have more of them than it has holes for)
        fresh(p, desk ? !v.on : v.type == QLatin1String("hdmi") && hdmis > 1 && !v.on, {});
    }
    for (const Net &n : s.nets) {
        if (passed(n.id))
            continue;
        SavedPort p;
        p.type = QStringLiteral("ethernet");
        p.net = n.id;
        p.label = plainLabel(p.type, {});
        fresh(p, false, {});
    }
    for (const CardSlot &k : s.cards) {
        if (passed(k.id))
            continue;
        SavedPort p;
        p.type = QStringLiteral("sd");
        p.sd = k.id;
        p.label = plainLabel(p.type, {});
        // (a card controller with nothing in it may lead nowhere)
        fresh(p, !k.on, {});
    }
    for (const Mains &m : s.mains) {
        // (with USB-C on the machine, "mains" is most likely that)
        if (passed(m.id) || !s.typecs.isEmpty())
            continue;
        SavedPort p;
        p.type = QStringLiteral("power");
        p.power = m.id;
        p.label = plainLabel(p.type, {});
        fresh(p, false, {});
    }

    // the firmware's word, for the USB ones it has one for
    {
        QList<Told> usb;
        QList<qsizetype> which;
        for (qsizetype i = 0; i < told.size(); ++i) {
            if (!out.rows.at(known + i).port.usb2.isEmpty() && !out.rows.at(known + i).possible) {
                usb << told.at(i);
                which << known + i;
            }
        }
        // (one word for every port of the machine is a form left as it came,
        // and is no truer once the others are drawn or off the map)
        QList<Place> all;
        for (const Half &h : s.halves) {
            if (h.place.there)
                all << h.place;
        }
        const bool unfilled = all.size() >= 3 && std::all_of(all.cbegin(), all.cend(), [&](const Place &p) { return p == all.first(); });
        const QList<FaceSpot> onFaces = desk && !unfilled ? faceSpotsFromFirmware(usb) : QList<FaceSpot>();
        for (qsizetype i = 0; i < onFaces.size(); ++i) {
            if (!onFaces.at(i).good)
                continue;
            Row &r = out.rows[which.at(i)];
            r.source = QStringLiteral("firmware");
            r.port.side = onFaces.at(i).face;
            r.port.x = onFaces.at(i).x;
            r.port.y = onFaces.at(i).y;
            r.orderKnown = onFaces.at(i).orderKnown;
        }
        const QList<Spot> spots = desk ? QList<Spot>() : spotsFromFirmware(usb);
        for (qsizetype i = 0; i < spots.size(); ++i) {
            if (!spots.at(i).good)
                continue;
            Row &r = out.rows[which.at(i)];
            r.source = QStringLiteral("firmware");
            r.port.side = spots.at(i).side;
            r.port.position = spots.at(i).position;
            r.orderKnown = spots.at(i).orderKnown;
        }
    }

    for (Row &r : out.rows)
        bringToLife(r, s, desk);

    // USB-C connectors that belong to no row
    int nth = 0;
    for (const TypeC &t : s.typecs) {
        ++nth;
        if (passed(t.id))
            continue;
        Row r;
        r.port.typec = t.id;
        bringToLife(r, s, desk);
        out.loose << Loose{t.id, QStringLiteral("typec"), QStringLiteral("USB-C connector %1").arg(nth), t.partner, r.device};
    }

    // what came in over a dock: the socket's, if there is only one dock and
    // the kernel says which connector it is on
    QStringList docked;
    for (const Half &h : s.halves) {
        if (onDock(s, h, user) && h.occupied && !h.holdsHub && !docked.contains(h.device))
            docked << h.device;
    }
    if (!docked.isEmpty() || !s.docks.isEmpty()) {
        Row *socket = nullptr;
        if (s.docks.size() == 1 && !s.docks.first().typec.isEmpty()) {
            for (Row &r : out.rows) {
                if (r.port.typec == s.docks.first().typec)
                    socket = &r;
            }
        }
        if (socket) {
            if (!docked.isEmpty())
                socket->device += QStringLiteral(": ") + docked.join(QStringLiteral(", "));
        } else {
            for (const Dock &d : s.docks)
                out.viaDock << d.name;
            out.viaDock << docked;
        }
    }

    if (desk)
        return out; // (in an order of their own: resolveDesk)
    const auto rank = [](const Row &r) { return r.port.side.isEmpty() ? portSides().size() : portSides().indexOf(r.port.side); };
    std::stable_sort(out.rows.begin(), out.rows.end(), [&](const Row &a, const Row &b) {
        const auto ra = rank(a), rb = rank(b);
        return ra != rb ? ra < rb : ra < portSides().size() && a.port.position < b.port.position;
    });
    return out;
}

// ---- one plug ---------------------------------------------------------------

QSet<QString> occupied(const Scan &s, const QStringList &internal, const Layout &user)
{
    QSet<QString> out;
    for (const Half &h : s.halves) {
        if (h.occupied && !insideHub(h, internal) && onMachine(s, h, internal) && !onDock(s, h, user))
            out << h.id;
    }
    for (const TypeC &t : s.typecs) {
        if (t.partner)
            out << t.id;
    }
    for (const Jack &j : s.jacks) {
        if (j.on)
            out << j.id;
    }
    for (const Video &v : s.videos) {
        if (v.on && v.typec.isEmpty())
            out << v.id;
    }
    for (const Net &n : s.nets) {
        if (n.on)
            out << n.id;
    }
    for (const CardSlot &c : s.cards) {
        if (c.on)
            out << c.id;
    }
    for (const Mains &m : s.mains) {
        if (m.on)
            out << m.id;
    }
    return out;
}

Plug onePlug(const Scan &s, const QSet<QString> &now)
{
    Plug n;
    int two = 0, three = 0, c = 0, jack = 0, net = 0, card = 0, video = 0, mains = 0;
    const auto take = [&](const QString &id, QString SavedPort::*field, int &count) {
        if (now.contains(id)) {
            n.ids.*field = id;
            ++count;
        }
    };
    for (const Half &h : s.halves)
        take(h.id, h.side == 2 ? &SavedPort::usb2 : &SavedPort::usb3, h.side == 2 ? two : three);
    for (const TypeC &t : s.typecs)
        take(t.id, &SavedPort::typec, c);
    for (const Jack &j : s.jacks)
        take(j.id, &SavedPort::jack, jack);
    for (const Net &e : s.nets)
        take(e.id, &SavedPort::net, net);
    for (const CardSlot &k : s.cards)
        take(k.id, &SavedPort::sd, card);
    for (const Video &v : s.videos)
        take(v.id, &SavedPort::video, video);
    for (const Mains &m : s.mains)
        take(m.id, &SavedPort::power, mains);

    // Two of a kind are two things. So are two halves the firmware pairs
    // with others.
    n.several = two > 1 || three > 1 || c > 1 || jack > 1 || net > 1 || card > 1;
    const Half *a = s.half(n.ids.usb2);
    const Half *b = s.half(n.ids.usb3);
    if (a && b && ((!a->peer.isEmpty() && a->peer != b->id) || (!b->peer.isEmpty() && b->peer != a->id)))
        n.several = true;
    // one thing on USB, on the jack, on the network or in the card slot; a
    // picture and power may come over the same USB-C as the rest
    const bool usb = two || three || c;
    if (int(usb) + int(jack > 0) + int(net > 0) + int(card > 0) > 1)
        n.several = true;
    if (usb) {
        n.ids.video.clear();
        n.ids.power.clear();
    } else if (video > 1 || (video && (jack || net || card || mains)) || (mains && (jack || net || card))) {
        n.several = true;
    }
    n.any = !n.ids.ids().isEmpty();
    return n;
}

QString typeOfPlug(const SavedPort &ids, const Scan &s, bool desk)
{
    for (const Video &v : s.videos) {
        if (v.id == ids.video && ids.typec.isEmpty() && ids.usb2.isEmpty() && ids.usb3.isEmpty())
            return desk ? v.shape : v.type;
    }
    return !ids.typec.isEmpty()                      ? QStringLiteral("usb-c")
        : !ids.usb2.isEmpty() || !ids.usb3.isEmpty() ? QStringLiteral("usb-a")
        : !ids.jack.isEmpty()                        ? QStringLiteral("audio")
        : !ids.net.isEmpty()                         ? QStringLiteral("ethernet")
        : !ids.sd.isEmpty()                          ? QStringLiteral("sd")
        : !ids.power.isEmpty()                       ? QStringLiteral("power")
                                                     : QStringLiteral("hdmi");
}

} // namespace portmap
