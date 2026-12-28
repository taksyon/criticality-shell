// plugin/src/portcalibration.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "portcalibration.h"

#include <algorithm>
#include <cmath>
#include <utility>

using namespace portmap;

namespace {
// two ports this near on one side (of the side's length) are taken for one
constexpr double SameSpot = 0.05;
} // namespace

PortCalibration::PortCalibration(QObject *parent)
    : QObject(parent)
{
    m_settle.setSingleShot(true);
    m_stuckAfter.setSingleShot(true);
    connect(&m_settle, &QTimer::timeout, this, &PortCalibration::settled);
    connect(&m_stuckAfter, &QTimer::timeout, this, [this] {
        m_stuck = true;
        Q_EMIT changed();
    });
}

void PortCalibration::setPorts(LaptopPorts *p)
{
    if (p == m_ports)
        return;
    if (m_ports)
        m_ports->disconnect(this);
    m_ports = p;
    if (m_ports) {
        connect(m_ports, &LaptopPorts::scanned, this, &PortCalibration::heard);
        connect(m_ports, &QObject::destroyed, this, [this] {
            m_ports = nullptr;
            reset();
            Q_EMIT portsChanged();
        });
    }
    Q_EMIT portsChanged();
}

void PortCalibration::reset()
{
    m_settle.stop();
    m_stuckAfter.stop();
    m_step = QStringLiteral("idle");
    m_single = m_stuck = m_manual = m_added = m_fromReview = false;
    m_known = m_replace = m_mergeWith = -1;
    m_error.clear();
    m_draft.clear();
    m_found = {};
    m_source.clear();
    m_name.clear();
    m_speed.clear();
    m_base.clear();
    m_internal.clear();
    m_controllers.clear();
    Q_EMIT changed();
}

void PortCalibration::go(const QString &step)
{
    m_step = step;
    m_settle.stop();
    m_stuckAfter.stop();
    m_stuck = false;
    m_mergeWith = -1;
    m_error.clear();
    if (step == QLatin1String("plug")) {
        m_found = {};
        m_source.clear();
        m_known = m_replace = -1;
        m_manual = m_added = m_fromReview = false;
        m_stuckAfter.start(m_stuckMs);
    } else if (step == QLatin1String("settle")) {
        m_settle.start(m_settleMs);
    }
    Q_EMIT changed();
}

// ---- what is plugged in ----------------------------------------------------

// the ids of all that is on now, on the machine's own ports: a hub plugged
// in is one thing on one port, whatever is on it
QSet<QString> PortCalibration::occupied(const QStringList &internal) const
{
    QSet<QString> out;
    if (!m_ports)
        return out;
    const Scan &s = m_ports->scan();
    for (const Half &h : s.halves) {
        if (h.occupied && !insideHub(h, internal) && onMachine(s, h, internal) && !onDock(s, h, m_ports->userLayout()))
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

PortCalibration::New PortCalibration::whatCame() const
{
    New n;
    const QSet<QString> now = occupied(m_internal) - m_base;
    if (now.isEmpty() || !m_ports)
        return n;
    const Scan &s = m_ports->scan();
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

QStringList PortCalibration::stillPlugged() const
{
    QStringList out;
    if (m_step != QLatin1String("start") || !m_ports)
        return out;
    const Scan &s = m_ports->scan();
    const QStringList internal = m_ports->userLayout().internal;
    const QSet<QString> on = occupied(internal);
    bool power = false;
    const auto say = [&](const QString &what) {
        if (!what.isEmpty() && !out.contains(what))
            out << what;
    };
    for (const Half &h : s.halves) {
        // (what the firmware has soldered in is not the user's to unplug)
        if (on.contains(h.id) && !internal.contains(h.id) && !h.fixed && h.connect != QLatin1String("hardwired") && h.connect != QLatin1String("not used"))
            say(h.device);
    }
    for (const TypeC &t : s.typecs) {
        if (!t.partner)
            continue;
        power = power || t.charging;
        if (t.charging)
            say(QStringLiteral("The charger"));
        else if (out.isEmpty())
            say(QStringLiteral("Something on USB-C"));
    }
    for (const Jack &j : s.jacks) {
        if (j.on)
            say(QStringLiteral("Headphones"));
    }
    for (const Video &v : s.videos) {
        if (on.contains(v.id))
            say(v.screen.isEmpty() ? QStringLiteral("A screen") : v.screen);
    }
    for (const Net &n : s.nets) {
        if (n.on)
            say(QStringLiteral("A network cable"));
    }
    for (const CardSlot &c : s.cards) {
        if (c.on)
            say(QStringLiteral("An SD card"));
    }
    for (const Mains &m : s.mains) {
        if (m.on && !power)
            say(QStringLiteral("The charger"));
    }
    return out;
}

QStringList PortCalibration::kinds() const
{
    QStringList out;
    if (!m_ports)
        return out;
    const Scan &s = m_ports->scan();
    if (!s.halves.isEmpty())
        out << QStringLiteral("usb-a");
    if (!s.typecs.isEmpty())
        out << QStringLiteral("usb-c");
    if (!s.jacks.isEmpty())
        out << QStringLiteral("audio");
    for (const Video &v : s.videos) {
        if (!out.contains(v.type) && v.typec.isEmpty() && (v.type == QLatin1String("hdmi") || (v.type == QLatin1String("displayport") && s.typecs.isEmpty())))
            out << v.type;
    }
    if (!s.nets.isEmpty())
        out << QStringLiteral("ethernet");
    if (!s.cards.isEmpty())
        out << QStringLiteral("sd");
    if (!s.mains.isEmpty() && s.typecs.isEmpty())
        out << QStringLiteral("power");
    return out;
}

// ---- the steps -------------------------------------------------------------

void PortCalibration::begin()
{
    if (!m_ports || m_ports->reads() == 0)
        return;
    reset();
    // the ports placed before stay until they are placed anew, so that one
    // more can be added without going round again
    for (const SavedPort &p : m_ports->userLayout().ports)
        m_draft << Draft{p, false};
    go(QStringLiteral("start"));
}

void PortCalibration::only(const QString &id)
{
    if (!m_ports)
        return;
    const QList<Row> rows = m_ports->resolved().rows;
    const auto row = std::find_if(rows.begin(), rows.end(), [&](const Row &r) { return r.id == id; });
    if (row == rows.end())
        return;
    reset();
    m_single = true;
    for (const SavedPort &p : m_ports->userLayout().ports)
        m_draft << Draft{p, false};
    m_found = row->port;
    m_manual = row->port.ids().isEmpty();
    m_source = row->port.side.isEmpty() ? QString() : row->source;
    m_name = row->device;
    m_speed = row->speed;
    if (row->source == QLatin1String("user")) {
        for (qsizetype i = 0; i < m_draft.size(); ++i) {
            const SavedPort &p = m_draft.at(i).port;
            if (p.shares(row->port) || (m_manual && p.ids().isEmpty() && p.label == row->port.label && p.side == row->port.side && p.position == row->port.position))
                m_replace = int(i);
        }
    }
    go(QStringLiteral("place"));
}

void PortCalibration::next()
{
    if (m_step != QLatin1String("start") || !m_ports)
        return;
    const Scan &s = m_ports->scan();
    // Every hub there is now is the machine's, and so is what still sits on
    // a port the firmware calls a socket.
    m_internal.clear();
    m_controllers.clear();
    for (const Half &h : s.halves) {
        if (h.dock)
            continue;
        if (!m_controllers.contains(h.controller))
            m_controllers << h.controller;
        if (h.holdsHub)
            m_internal << h.id;
    }
    m_base = occupied(m_internal);
    for (const Half &h : s.halves) {
        if (m_base.contains(h.id) && h.connect != QLatin1String("hardwired") && h.connect != QLatin1String("not used"))
            m_internal << h.id;
    }
    go(QStringLiteral("plug"));
}

void PortCalibration::heard()
{
    if (m_step == QLatin1String("idle"))
        return;
    if (m_step != QLatin1String("start") && !m_single) {
        // what was there at the start and has gone was plugged in after all
        const QSet<QString> now = occupied(m_internal);
        const QSet<QString> gone = m_base - now;
        for (const QString &id : gone) {
            m_base.remove(id);
            m_internal.removeAll(id);
        }
    }
    if (m_step == QLatin1String("plug")) {
        if (whatCame().any) {
            go(QStringLiteral("settle"));
            return;
        }
    } else if (m_step == QLatin1String("several")) {
        if (!whatCame().any) {
            go(QStringLiteral("plug"));
            return;
        }
    } else if (m_step == QLatin1String("place") && !m_manual && !m_single && !m_fromReview) {
        // a half that was slow to come, or came with a second try at it
        const New n = whatCame();
        if (n.any && !n.several && (n.ids.shares(m_found) || n.ids.fits(m_found))) {
            const int other = holder(n.ids);
            if (other < 0 || other == m_replace)
                m_found.fill(n.ids);
        }
    } else if (m_step == QLatin1String("unplug")) {
        const QSet<QString> now = occupied(m_internal);
        const QStringList ids = m_found.ids();
        if (std::none_of(ids.begin(), ids.end(), [&](const QString &id) { return now.contains(id) && !m_base.contains(id); })) {
            go(QStringLiteral("plug"));
            // (moved straight on to the next port)
            if (whatCame().any)
                go(QStringLiteral("settle"));
            return;
        }
    }
    Q_EMIT changed();
}

void PortCalibration::settled()
{
    if (m_step != QLatin1String("settle"))
        return;
    const New n = whatCame();
    if (!n.any) {
        go(QStringLiteral("plug"));
        return;
    }
    if (n.several) {
        go(QStringLiteral("several"));
        return;
    }
    look(n);
    Q_EMIT detected();
}

int PortCalibration::holder(const SavedPort &p) const
{
    for (qsizetype i = 0; i < m_draft.size(); ++i) {
        if (m_draft.at(i).port.shares(p))
            return int(i);
    }
    return -1;
}

void PortCalibration::look(const New &n)
{
    const Scan &s = m_ports->scan();
    m_found = n.ids;
    m_manual = m_added = false;
    m_source.clear();
    Row live;
    live.port = n.ids;
    bringToLife(live, s);
    m_name = live.device.isEmpty() ? QStringLiteral("a device") : live.device;
    m_speed = live.speed;

    m_known = holder(n.ids);
    if (m_known >= 0) {
        // the half that wasn't known came with the one that was
        SavedPort &p = m_draft[m_known].port;
        const qsizetype had = p.ids().size();
        SavedPort more = n.ids;
        for (qsizetype i = 0; i < m_draft.size(); ++i) {
            if (int(i) == m_known)
                continue;
            for (auto field : {&SavedPort::usb2, &SavedPort::usb3, &SavedPort::typec}) {
                if (m_draft.at(i).port.*field == more.*field)
                    (more.*field).clear();
            }
        }
        p.fill(more);
        m_added = p.ids().size() > had;
        go(QStringLiteral("known"));
        return;
    }

    m_found.type = !n.ids.typec.isEmpty() ? QStringLiteral("usb-c")
        : !n.ids.usb2.isEmpty() || !n.ids.usb3.isEmpty() ? QStringLiteral("usb-a")
        : !n.ids.jack.isEmpty()                          ? QStringLiteral("audio")
        : !n.ids.net.isEmpty()                           ? QStringLiteral("ethernet")
        : !n.ids.sd.isEmpty()                            ? QStringLiteral("sd")
        : !n.ids.power.isEmpty()                         ? QStringLiteral("power")
                                                         : QStringLiteral("hdmi");
    for (const Video &v : s.videos) {
        if (v.id == n.ids.video)
            m_found.type = v.type;
    }
    // where a shipped layout or the firmware has it
    for (const Row &r : m_ports->resolved().rows) {
        if (r.port.side.isEmpty() || !r.port.shares(n.ids))
            continue;
        m_found.side = r.port.side;
        m_found.position = r.port.position;
        m_source = r.source;
        if (r.source != QLatin1String("firmware")) {
            m_found.type = r.port.type;
            m_found.label = r.port.label;
        }
        break;
    }
    go(QStringLiteral("place"));
}

void PortCalibration::manual()
{
    if (m_step != QLatin1String("plug") && m_step != QLatin1String("settle"))
        return;
    go(QStringLiteral("place"));
    m_found = {};
    m_found.type = QStringLiteral("other");
    m_source.clear();
    m_name.clear();
    m_speed.clear();
    m_manual = true;
    Q_EMIT changed();
}

void PortCalibration::place(const QString &type, const QString &label, const QString &side, double position)
{
    if (m_step != QLatin1String("place") || knownType(type).isEmpty() || !portSides().contains(side) || !std::isfinite(position))
        return;
    SavedPort p = m_found;
    p.type = type;
    p.side = side;
    p.position = std::clamp(position, 0.0, 1.0);
    p.label = plainName(label, 40);
    if (p.label.isEmpty())
        p.label = suggestLabel(type, side);
    if (m_replace < 0) {
        for (qsizetype i = 0; i < m_draft.size(); ++i) {
            const SavedPort &there = m_draft.at(i).port;
            if (there.side == side && std::abs(there.position - p.position) < SameSpot && there.fits(p)) {
                m_pending = p;
                m_mergeWith = int(i);
                Q_EMIT changed();
                return;
            }
        }
    }
    store(p);
}

void PortCalibration::merge()
{
    if (m_step != QLatin1String("place") || m_mergeWith < 0 || m_mergeWith >= m_draft.size())
        return;
    m_draft[m_mergeWith].port.fill(m_pending);
    m_draft[m_mergeWith].fresh = true;
    after();
}

void PortCalibration::separate()
{
    if (m_step == QLatin1String("place") && m_mergeWith >= 0)
        store(m_pending);
}

void PortCalibration::store(SavedPort p)
{
    // the half the firmware pairs with the one that was found, if no other
    // port has it: a dongle then places the whole port
    if (m_ports && p.usb2.isEmpty() != p.usb3.isEmpty()) {
        const Scan &s = m_ports->scan();
        const Half *h = s.half(p.usb2.isEmpty() ? p.usb3 : p.usb2);
        const Half *peer = h ? s.half(h->peer) : nullptr;
        if (peer && peer->peer == h->id && peer->side != h->side) {
            SavedPort more;
            (peer->side == 2 ? more.usb2 : more.usb3) = peer->id;
            const int other = holder(more);
            if (other < 0 || other == m_replace)
                p.fill(more);
        }
    }
    if (m_replace >= 0 && m_replace < m_draft.size()) {
        p.fill(m_draft.at(m_replace).port);
        m_draft[m_replace] = Draft{p, true};
    } else {
        m_draft << Draft{p, true};
    }
    after();
}

void PortCalibration::after()
{
    if (m_single) {
        if (save())
            Q_EMIT placedOne();
        return;
    }
    Q_EMIT placedOne();
    if (m_fromReview) {
        m_fromReview = false;
        go(QStringLiteral("review"));
        return;
    }
    const bool waits = !m_manual;
    go(QStringLiteral("unplug"));
    if (waits)
        heard(); // (out already?)
    else
        go(QStringLiteral("plug"));
}

void PortCalibration::skip()
{
    if (m_step == QLatin1String("known") && m_known >= 0 && m_known < m_draft.size())
        m_draft[m_known].fresh = true; // (it is where it was said to be)
    else if (m_step != QLatin1String("place"))
        return;
    if (m_single) {
        cancel();
        return;
    }
    if (m_fromReview) {
        go(QStringLiteral("review"));
        return;
    }
    const bool waits = !m_manual;
    go(waits ? QStringLiteral("unplug") : QStringLiteral("plug"));
    if (waits)
        heard();
}

void PortCalibration::replace()
{
    if (m_step != QLatin1String("known") || m_known < 0 || m_known >= m_draft.size())
        return;
    const SavedPort old = m_draft.at(m_known).port;
    m_replace = m_known;
    m_found.type = old.type;
    m_found.label = old.label;
    m_found.side = old.side;
    m_found.position = old.position;
    m_source = QStringLiteral("user");
    go(QStringLiteral("place"));
}

void PortCalibration::finish()
{
    if (m_step == QLatin1String("idle") || m_step == QLatin1String("start") || m_single)
        return;
    go(QStringLiteral("review"));
}

void PortCalibration::more()
{
    if (m_step == QLatin1String("review"))
        go(QStringLiteral("plug"));
    heard();
}

void PortCalibration::redo(int index)
{
    if (m_step != QLatin1String("review") || index < 0 || index >= m_draft.size())
        return;
    m_found = m_draft.at(index).port;
    m_source = QStringLiteral("user");
    m_manual = m_found.ids().isEmpty();
    m_name.clear();
    m_speed.clear();
    m_replace = index;
    m_fromReview = true;
    go(QStringLiteral("place"));
}

void PortCalibration::remove(int index)
{
    if (m_step != QLatin1String("review") || index < 0 || index >= m_draft.size())
        return;
    m_draft.removeAt(index);
    Q_EMIT changed();
}

bool PortCalibration::save()
{
    if (!m_ports || m_step == QLatin1String("idle"))
        return false;
    if (m_draft.isEmpty()) {
        m_error = QStringLiteral("No port has been placed yet.");
        Q_EMIT changed();
        return false;
    }
    Layout next = m_ports->userLayout();
    next.ports.clear();
    QStringList claimed;
    for (const Draft &d : std::as_const(m_draft)) {
        next.ports << d.port;
        claimed << d.port.ids();
    }
    if (!m_single) {
        next.complete = true;
        next.internal = m_internal;
        next.controllers = m_controllers;
    }
    for (const QString &id : std::as_const(claimed)) {
        next.hidden.removeAll(id);
        next.internal.removeAll(id);
    }
    const QString wrong = m_ports->keep(next);
    if (!wrong.isEmpty()) {
        m_error = QStringLiteral("Not saved: %1").arg(wrong);
        Q_EMIT changed();
        return false;
    }
    reset();
    Q_EMIT saved();
    return true;
}

void PortCalibration::cancel()
{
    if (m_step != QLatin1String("idle"))
        reset();
}

// ---- what is shown ---------------------------------------------------------

QVariantMap PortCalibration::found() const
{
    const bool usb = !m_found.usb2.isEmpty() || !m_found.usb3.isEmpty();
    QVariantMap out{{QStringLiteral("name"), m_name},
                    {QStringLiteral("speed"), m_speed},
                    {QStringLiteral("type"), m_found.type},
                    {QStringLiteral("label"), m_found.label},
                    {QStringLiteral("side"), m_source.isEmpty() ? QString() : m_found.side},
                    {QStringLiteral("position"), m_found.position},
                    {QStringLiteral("source"), m_source},
                    {QStringLiteral("manual"), m_manual},
                    {QStringLiteral("added"), m_added},
                    {QStringLiteral("halfUnknown"), usb && (m_found.usb2.isEmpty() || m_found.usb3.isEmpty())},
                    {QStringLiteral("hint"), QString()}};
    if (m_step == QLatin1String("known") && m_known >= 0 && m_known < m_draft.size()) {
        const SavedPort &p = m_draft.at(m_known).port;
        out[QStringLiteral("label")] = p.label;
        out[QStringLiteral("type")] = p.type;
        out[QStringLiteral("side")] = p.side;
        out[QStringLiteral("position")] = p.position;
    }
    if (m_ports && !m_found.jack.isEmpty()) {
        for (const Jack &j : m_ports->scan().jacks) {
            if (j.id == m_found.jack)
                out[QStringLiteral("hint")] = j.side;
        }
    }
    return out;
}

QVariantList PortCalibration::placed() const
{
    QVariantList out;
    for (qsizetype i = 0; i < m_draft.size(); ++i) {
        Row r;
        r.port = m_draft.at(i).port;
        r.id = QStringLiteral("draft-") + QString::number(i);
        r.source = QStringLiteral("user");
        if (m_ports)
            bringToLife(r, m_ports->scan());
        QVariantMap m = LaptopPorts::asMap(r);
        m.insert(QStringLiteral("fresh"), m_draft.at(i).fresh);
        out << m;
    }
    return out;
}

int PortCalibration::done() const
{
    return int(std::count_if(m_draft.begin(), m_draft.end(), [](const Draft &d) { return d.fresh; }));
}

int PortCalibration::expected() const
{
    return m_ports ? int(m_ports->shippedLayout().ports.size()) : 0;
}

QString PortCalibration::suggestLabel(const QString &type, const QString &side) const
{
    QStringList taken;
    for (qsizetype i = 0; i < m_draft.size(); ++i) {
        if (int(i) != m_replace)
            taken << m_draft.at(i).port.label;
    }
    return plainLabel(type, side, taken);
}
