// plugin/src/deskcalibration.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "deskcalibration.h"

#include <QFile>

#include <algorithm>
#include <cmath>
#include <optional>
#include <utility>

using namespace portmap;

namespace {
constexpr int DraftAfterMs = 400;
// in and out of one port twice in this long: go on past the next
constexpr qint64 ReplugMs = 5000;
// then nobody is coming back to it
constexpr int MostReminders = 30;
// Something is wanted out: is it still so that it may go? The kernel says
// nothing of a route or of a file system that is on in another place.
constexpr int WatchMs = 1000;

const QStringList &deskSteps()
{
    static const QStringList steps{QStringLiteral("shape"), QStringLiteral("draw"), QStringLiteral("occupied"), QStringLiteral("empty"), QStringLiteral("review")};
    return steps;
}
} // namespace

DeskCalibration::DeskCalibration(QObject *parent)
    : QObject(parent)
{
    m_clock.start();
    m_settle.setSingleShot(true);
    m_keep.setSingleShot(true);
    m_keep.setInterval(DraftAfterMs);
    m_watch.setSingleShot(true);
    m_watch.setInterval(WatchMs);
    connect(&m_watch, &QTimer::timeout, this, [this] {
        if (m_ports && m_tracing == QLatin1String("out"))
            m_ports->rescan();
    });
    connect(&m_settle, &QTimer::timeout, this, &DeskCalibration::settled);
    connect(&m_keep, &QTimer::timeout, this, &DeskCalibration::keepDraft);
    connect(&m_remind, &QTimer::timeout, this, [this] {
        if (++m_reminders >= MostReminders)
            m_remind.stop();
        if (m_listening == QLatin1String("waiting"))
            Q_EMIT said(QStringLiteral("remind"));
        if (quiet())
            Q_EMIT changed();
    });
}

bool DeskCalibration::quiet() const
{
    return !m_listening.isEmpty() && m_reminders >= MostReminders;
}

DeskCalibration::~DeskCalibration()
{
    if (m_keep.isActive())
        keepDraft();
}

void DeskCalibration::setPorts(LaptopPorts *p)
{
    if (p == m_ports)
        return;
    if (m_ports)
        m_ports->disconnect(this);
    m_ports = p;
    if (m_ports) {
        connect(m_ports, &LaptopPorts::scanned, this, &DeskCalibration::heardScan);
        connect(m_ports, &QObject::destroyed, this, [this] {
            m_ports = nullptr;
            reset();
            Q_EMIT portsChanged();
        });
    }
    Q_EMIT portsChanged();
}

// ---- beginning and end -----------------------------------------------------

QString DeskCalibration::draftDir() const
{
    return m_ports->deskDir() + QStringLiteral("/drafts");
}

void DeskCalibration::reset()
{
    m_keep.stop();
    m_settle.stop();
    m_remind.stop();
    m_step = QStringLiteral("idle");
    m_error.clear();
    m_desk = {};
    m_drawn.clear();
    m_dirty = false;
    m_later.clear();
    m_asked.clear();
    m_tracing.clear();
    m_traced = {};
    m_listening.clear();
    m_order.clear();
    m_at = 0;
    m_said.clear();
    m_base.clear();
    m_inside.clear();
    m_last = 0;
    m_lastIds.clear();
    Q_EMIT changed();
}

void DeskCalibration::take(const Desk &d)
{
    m_desk = d;
    m_drawn.clear();
    for (Module &m : m_desk.modules) {
        if (m.absent())
            continue;
        for (const SavedPort &p : std::as_const(m.ports))
            m_drawn << Drawn{p, ++m_lastKey, false, {}};
        m.ports.clear();
    }
}

Desk DeskCalibration::together() const
{
    Desk d = m_desk;
    for (const Drawn &w : m_drawn) {
        if (Module *m = d.module(w.port.module))
            m->ports << w.port;
    }
    d.view = m_view != guessView(m_ports->scan().machine) || !m_desk.view.isEmpty() ? m_view : QString();
    return d;
}

void DeskCalibration::begin()
{
    if (!m_ports || m_ports->reads() == 0 || m_ports->laptop())
        return;
    reset();
    m_view = m_ports->view();
    const Desk draft = loadDesk(draftDir(), m_ports->scan().machine);
    if (draft.found) {
        m_step = QStringLiteral("resume");
        Q_EMIT changed();
        return;
    }
    startOver();
}

void DeskCalibration::resume()
{
    if (m_step != QLatin1String("resume"))
        return;
    const Desk draft = loadDesk(draftDir(), m_ports->scan().machine);
    if (!draft.view.isEmpty() && draft.view != QLatin1String("laptop"))
        m_view = draft.view;
    take(fit(draft, m_ports->scan(), m_view, m_ports->knownModules()));
    go(deskSteps().contains(draft.step) ? draft.step : QStringLiteral("shape"));
}

void DeskCalibration::startOver()
{
    if (!m_ports || m_ports->laptop())
        return;
    if (m_step == QLatin1String("resume"))
        dropDraft();
    // from what there is, so that one more port needs no whole round
    take(m_ports->desk());
    // What is soldered on, or on a socket of the board, by the firmware's
    // word (lights, the wireless): not asked about, unless it is taken back.
    // A hub there is another thing: its ports can be the case's.
    if (!m_desk.complete) {
        const Scan &s = m_ports->scan();
        for (const Half &h : s.halves) {
            if (h.occupied && h.fixed && !h.holdsHub && onMachine(s, h, m_desk.internal) && !m_desk.hidden.contains(h.id)
                && std::none_of(m_drawn.begin(), m_drawn.end(), [&](const Drawn &d) { return d.port.ids().contains(h.id); }))
                m_desk.hidden << h.id;
        }
    }
    m_step = QStringLiteral("shape");
    Q_EMIT changed();
}

void DeskCalibration::change()
{
    begin();
    if (m_step == QLatin1String("shape"))
        go(QStringLiteral("draw"));
}

void DeskCalibration::go(const QString &step)
{
    if (m_step == QLatin1String("idle") || !deskSteps().contains(step))
        return;
    stop();
    if ((m_step == QLatin1String("draw") && step != QLatin1String("shape")) || (m_step == QLatin1String("occupied") && (step == QLatin1String("empty") || step == QLatin1String("review"))))
        deduce();
    m_step = step;
    m_error.clear();
    m_tracing.clear();
    m_asked.clear();
    m_later.clear();
    if (step == QLatin1String("empty") && m_drawn.isEmpty())
        m_error = QStringLiteral("No port is drawn yet.");
    if (m_dirty)
        touched();
    Q_EMIT changed();
}

void DeskCalibration::cancel()
{
    if (m_step == QLatin1String("idle"))
        return;
    if (m_keep.isActive())
        keepDraft();
    reset();
}

bool DeskCalibration::save()
{
    if (!m_ports || m_step == QLatin1String("idle") || m_step == QLatin1String("resume"))
        return false;
    Desk d = together();
    if (!d.placed()) {
        m_error = QStringLiteral("No port is drawn yet.");
        Q_EMIT changed();
        return false;
    }
    d.complete = true;
    d.step.clear();
    for (const Drawn &w : std::as_const(m_drawn)) {
        for (const QString &id : w.port.ids()) {
            d.hidden.removeAll(id);
            d.internal.removeAll(id);
        }
    }
    const QString wrong = m_ports->keepDesk(d);
    if (!wrong.isEmpty()) {
        m_error = QStringLiteral("Not saved: %1").arg(wrong);
        Q_EMIT changed();
        return false;
    }
    dropDraft();
    reset();
    Q_EMIT saved();
    return true;
}

void DeskCalibration::touched()
{
    m_dirty = true;
    m_error.clear();
    if (!m_keep.isActive())
        m_keep.start();
    Q_EMIT changed();
}

void DeskCalibration::keepDraft()
{
    m_keep.stop();
    if (!m_ports || !m_dirty || m_step == QLatin1String("idle") || m_step == QLatin1String("resume"))
        return;
    Desk d = together();
    d.view = m_view;
    d.step = m_step;
    const QString wrong = saveDesk(draftDir(), d, m_ports->scan());
    if (!wrong.isEmpty() && m_error.isEmpty()) {
        m_error = QStringLiteral("What you have done so far can't be kept: %1").arg(wrong);
        Q_EMIT changed();
    }
}

void DeskCalibration::dropDraft()
{
    m_keep.stop();
    m_dirty = false;
    QFile::remove(draftDir() + QLatin1Char('/') + deskName(m_ports->scan().machine));
}

// ---- the shape -------------------------------------------------------------

void DeskCalibration::setView(const QString &view)
{
    if (!m_ports || m_step == QLatin1String("idle") || view == m_view)
        return;
    if (view == QLatin1String("laptop")) {
        cancel();
        m_ports->chooseView(view);
        return;
    }
    if (view != QLatin1String("tower") && view != QLatin1String("compact"))
        return;
    m_view = view;
    m_desk.view = view;
    // (the parts of the other kind stay, out of sight: nothing drawn is lost
    // by a look at this one)
    const bool any = std::any_of(m_desk.modules.begin(), m_desk.modules.end(), [&](const Module &m) { return m.in(view) && m.kind != QLatin1String("panel"); });
    if (!any)
        m_desk.modules << usualModules(m_ports->scan(), view, m_desk);
    touched();
}

void DeskCalibration::moveModule(const QString &id, double x, double y)
{
    Module *m = m_desk.module(id);
    if (!m || !std::isfinite(x) || !std::isfinite(y))
        return;
    m->at.moveTo(std::clamp(x, 0.0, 1 - m->at.width()), std::clamp(y, 0.0, 1 - m->at.height()));
    touched();
}

void DeskCalibration::sizeModule(const QString &id, double w, double h)
{
    Module *m = m_desk.module(id);
    if (!m || !std::isfinite(w) || !std::isfinite(h))
        return;
    m->at.setSize({std::clamp(w, 0.03, 1 - m->at.x()), std::clamp(h, 0.02, 1 - m->at.y())});
    touched();
}

void DeskCalibration::turnModule(const QString &id)
{
    Module *m = m_desk.module(id);
    if (!m)
        return;
    m->turn = (m->turn + 90) % 360;
    const QSizeF face = faceSize(m_view, m->face);
    const QSizeF size(std::min(1.0, m->at.height() * face.height() / face.width()), std::min(1.0, m->at.width() * face.width() / face.height()));
    m->at.setSize(size);
    m->at.moveTo(std::min(m->at.x(), 1 - size.width()), std::min(m->at.y(), 1 - size.height()));
    touched();
}

void DeskCalibration::nameModule(const QString &id, const QString &name)
{
    Module *m = m_desk.module(id);
    const QString plain = plainName(name, 40);
    if (!m || plain.isEmpty() || plain == m->name)
        return;
    m->name = plain;
    touched();
}

QString DeskCalibration::addPanel(const QString &face)
{
    if (!deskFaces().contains(face) || m_step == QLatin1String("idle") || m_desk.modules.size() >= 30)
        return {};
    Module m;
    m.kind = QStringLiteral("panel");
    m.face = face;
    for (int n = 1; m.id.isEmpty() || m_desk.module(m.id); ++n)
        m.id = QStringLiteral("panel-%1").arg(n);
    const QString name = face.left(1).toUpper() + face.mid(1) + QStringLiteral(" panel");
    m.name = name;
    const auto named = [&](const QString &as) { return std::any_of(m_desk.modules.begin(), m_desk.modules.end(), [&](const Module &o) { return o.name == as; }); };
    for (int n = 2; named(m.name); ++n)
        m.name = name + QLatin1Char(' ') + QString::number(n);
    // (a strip near the top, or by the front of the top)
    m.at = m_view == QLatin1String("compact") ? QRectF(0.1, 0.3, 0.8, 0.4) : face == QLatin1String("top") ? QRectF(0.2, 0.8, 0.6, 0.1) : QRectF(0.2, 0.05, 0.6, 0.07);
    m_desk.modules << m;
    touched();
    return m.id;
}

void DeskCalibration::removeModule(const QString &id)
{
    const Module *m = std::as_const(m_desk).module(id);
    if (!m || (m->kind != QLatin1String("panel") && !m->absent()))
        return;
    m_drawn.removeIf([&](const Drawn &d) { return d.port.module == id; });
    m_desk.modules.removeIf([&](const Module &o) { return o.id == id; });
    touched();
}

void DeskCalibration::flipSupply()
{
    Module *supply = m_desk.module(QStringLiteral("supply"));
    if (!supply)
        return;
    const double tall = supply->at.height(), foot = 1 - tall - 0.03;
    const bool down = supply->at.y() < 0.3;
    supply->at.moveTop(down ? foot : 0.03);
    for (Module &m : m_desk.modules) {
        if (&m != supply && m.face == supply->face && m.in(m_view))
            m.at.moveTop(std::clamp(m.at.y() + (down ? -tall : tall), 0.0, 1 - m.at.height()));
    }
    touched();
}

void DeskCalibration::toBoard(const QString &id)
{
    const Module *m = std::as_const(m_desk).module(id);
    if (!m || m->kind != QLatin1String("card") || m->absent())
        return;
    const QString slot = m->slot;
    m_desk.onCard.removeAll(slot);
    if (!m_desk.onBoard.contains(slot))
        m_desk.onBoard << slot;
    // (what was drawn on it was drawn on a card there isn't)
    m_drawn.removeIf([&](const Drawn &d) { return d.port.module == id; });
    m_desk.modules.removeIf([&](const Module &o) { return o.id == id; });
    touched();
}

void DeskCalibration::toCard(const QString &slot)
{
    if (!m_ports)
        return;
    m_desk.onBoard.removeAll(slot);
    if (!m_desk.onCard.contains(slot))
        m_desk.onCard << slot;
    const Desk now = fit(together(), m_ports->scan(), m_view, m_ports->knownModules());
    for (const Module &m : now.modules) {
        if (m.slot == slot && !m_desk.module(m.id)) {
            Module add = m;
            add.state.clear();
            add.ports.clear();
            m_desk.modules << add;
        }
    }
    touched();
}

QVariantList DeskCalibration::modules() const
{
    QVariantList out;
    if (!m_ports)
        return out;
    const Desk now = together();
    // what the kernel has that is not drawn, by the part it is on
    QHash<QString, QVariantMap> knows;
    QHash<QString, int> front;
    if (m_step != QLatin1String("idle")) {
        for (const Row &r : undrawn()) {
            const QString type = r.port.type == QLatin1String("other") ? QStringLiteral("usb-a") : r.port.type;
            const QString part = partOf(r);
            if (part.isEmpty())
                ++front[r.owner];
            else
                knows[part][type] = knows[part].value(type).toInt() + 1;
        }
    }
    for (const Module &m : now.modules) {
        if (!m.in(m_view))
            continue;
        QVariantMap map = LaptopPorts::moduleMap(m);
        map.insert(QStringLiteral("knows"), knows.value(m.id));
        map.insert(QStringLiteral("front"), front.value(m.id));
        out << map;
    }
    return out;
}

QVariantList DeskCalibration::onBoard() const
{
    QVariantList out;
    if (!m_ports || m_view != QLatin1String("tower"))
        return out;
    QStringList seen;
    for (const Pci &p : m_ports->scan().pci) {
        const QString slot = p.slotPath();
        if (p.dock || !p.path.contains(QLatin1Char('/')) || seen.contains(slot))
            continue;
        if (m_desk.onBoard.contains(slot) || (p.onBoard && !m_desk.onCard.contains(slot))) {
            seen << slot;
            const QString kind = p.kind == 0x03 ? QStringLiteral("Graphics") : p.kind == 0x02 ? QStringLiteral("Network") : p.kind == 0x04 ? QStringLiteral("Sound") : QStringLiteral("USB");
            out << QVariantMap{{QStringLiteral("slot"), slot}, {QStringLiteral("name"), QStringLiteral("%1 (%2)").arg(p.name.isEmpty() ? kind : p.name, p.address)}};
        }
    }
    return out;
}

// ---- the ports -------------------------------------------------------------

DeskCalibration::Drawn *DeskCalibration::drawn(int key)
{
    const auto it = std::find_if(m_drawn.begin(), m_drawn.end(), [&](const Drawn &d) { return d.key == key; });
    return it == m_drawn.end() ? nullptr : &*it;
}

const DeskCalibration::Drawn *DeskCalibration::drawn(int key) const
{
    return const_cast<DeskCalibration *>(this)->drawn(key);
}

const DeskCalibration::Drawn *DeskCalibration::holder(const SavedPort &ids) const
{
    const auto it = std::find_if(m_drawn.begin(), m_drawn.end(), [&](const Drawn &d) { return d.port.shares(ids); });
    return it == m_drawn.end() ? nullptr : &*it;
}

QStringList DeskCalibration::labels(int but) const
{
    QStringList out;
    for (const Drawn &d : m_drawn) {
        if (d.key != but)
            out << d.port.label;
    }
    return out;
}

int DeskCalibration::addPort(const QString &module, const QString &type, double fx, double fy)
{
    const Module *m = std::as_const(m_desk).module(module);
    if (!m || m->absent() || !deskTypes().contains(type) || m_drawn.size() >= 200)
        return 0;
    Drawn d;
    d.key = ++m_lastKey;
    const QPointF at = m->inside(fx, fy);
    d.port.type = type;
    d.port.label = deskLabel(type, labels());
    d.port.module = module;
    d.port.side = m->face;
    d.port.x = at.x();
    d.port.y = at.y();
    m_drawn << d;
    touched();
    return d.key;
}

// what the kernel has that no port was drawn for
QList<Row> DeskCalibration::undrawn() const
{
    QList<Row> out = resolveDesk(m_ports->scan(), together(), m_view).rows;
    out.removeIf([](const Row &r) { return !r.port.module.isEmpty(); });
    return out;
}

// The part it is on: its device's, but for a sound jack the kernel calls the
// front's, which is on a panel of the case. "" while none is drawn there.
QString DeskCalibration::partOf(const Row &r) const
{
    if (r.port.jack.isEmpty() || !r.port.label.startsWith(QLatin1String("Front ")))
        return r.owner;
    for (const QString &face : {QStringLiteral("front"), QStringLiteral("top"), QStringLiteral("left"), QStringLiteral("right")}) {
        for (const Module &m : m_desk.modules) {
            if (m.face == face && (m.kind == QLatin1String("panel") || (m.kind == QLatin1String("chassis") && m.in(m_view))))
                return m.id;
        }
    }
    return {};
}

void DeskCalibration::drawKnown(const QString &module)
{
    const Module *m = std::as_const(m_desk).module(module);
    if (!m || !m_ports)
        return;
    QList<Row> found;
    for (const Row &r : undrawn()) {
        // (its USB ports are not all sockets: some are headers on the board)
        if (partOf(r) == module && r.port.usb2.isEmpty() && r.port.usb3.isEmpty() && r.port.type != QLatin1String("sd"))
            found << r;
    }
    for (qsizetype i = 0; i < found.size(); ++i) {
        const Row &r = found.at(i);
        const bool alone = std::count_if(found.begin(), found.end(), [&](const Row &o) { return o.port.type == r.port.type; }) == 1;
        Drawn d;
        d.key = ++m_lastKey;
        d.port = r.port;
        // which of several alike it is, a screen has to say; a jack is
        // called by its name
        if (!alone && r.port.jack.isEmpty())
            d.port = {};
        d.port.type = r.port.type;
        const QString name = r.port.jack.isEmpty() ? QString() : r.port.label;
        d.port.label = name.isEmpty() || labels().contains(name) ? deskLabel(r.port.type, labels()) : name;
        d.port.module = module;
        d.port.side = m->face;
        d.port.x = (double(i) + 0.5) / double(found.size());
        d.port.y = 0.5;
        m_drawn << d;
    }
    if (!found.isEmpty())
        touched();
}

void DeskCalibration::movePort(int key, double fx, double fy)
{
    Drawn *d = drawn(key);
    const Module *m = d ? std::as_const(m_desk).module(d->port.module) : nullptr;
    if (!m || !std::isfinite(fx) || !std::isfinite(fy))
        return;
    const QPointF at = m->inside(fx, fy);
    d->port.x = at.x();
    d->port.y = at.y();
    touched();
}

void DeskCalibration::setPort(int key, const QString &type, const QString &label)
{
    Drawn *d = drawn(key);
    if (!d || !deskTypes().contains(type))
        return;
    // (a name nobody chose goes with the kind)
    QString plain = plainName(label, 40);
    if (type != d->port.type && (plain.isEmpty() || plain == d->port.label) && d->port.label.startsWith(deskLabel(d->port.type)))
        plain = deskLabel(type, labels(key));
    d->port.type = type;
    d->port.label = plain.isEmpty() ? deskLabel(type, labels(key)) : plain;
    touched();
}

void DeskCalibration::turnPort(int key)
{
    if (Drawn *d = drawn(key)) {
        d->port.turn = (d->port.turn + 90) % 360;
        touched();
    }
}

void DeskCalibration::removePort(int key)
{
    if (m_drawn.removeIf([&](const Drawn &d) { return d.key == key; }) > 0)
        touched();
}

void DeskCalibration::unlink(int key)
{
    if (Drawn *d = drawn(key)) {
        for (const auto &[_, field] : idFields())
            (d->port.*field).clear();
        d->heard.clear();
        touched();
    }
}

QVariantList DeskCalibration::placed() const
{
    QVariantList out;
    if (!m_ports || m_step == QLatin1String("idle"))
        return out;
    const QList<int> order = m_listening.isEmpty() && m_said.isEmpty() ? numbers() : m_order;
    for (const Drawn &d : m_drawn) {
        const Module *m = m_desk.module(d.port.module);
        if (!m || !m->in(m_view))
            continue;
        Row r;
        r.port = d.port;
        r.port.side = m->face;
        r.owner = m->id;
        r.id = QStringLiteral("draft-") + QString::number(d.key);
        r.source = QStringLiteral("user");
        const QPointF at = m->onFace(d.port.x, d.port.y);
        r.fx = at.x();
        r.fy = at.y();
        r.turn = (m->turn + d.port.turn) % 360;
        bringToLife(r, m_ports->scan(), true);
        QVariantMap map = LaptopPorts::asMap(r);
        map.insert(QStringLiteral("key"), d.key);
        map.insert(QStringLiteral("linked"), !d.port.ids().isEmpty());
        map.insert(QStringLiteral("number"), int(order.indexOf(d.key)) + 1);
        map.insert(QStringLiteral("heard"), d.heard);
        map.insert(QStringLiteral("passed"), d.passed);
        out << map;
    }
    return out;
}

// ---- which kernel port is which --------------------------------------------

bool DeskCalibration::takes(const Drawn &d, const SavedPort &ids) const
{
    const QString &t = d.port.type;
    const Module *m = m_desk.module(d.port.module);
    if (!m || !m->in(m_view))
        return false;
    const bool usb = !ids.usb2.isEmpty() || !ids.usb3.isEmpty();
    const bool fits = t == QLatin1String("other") ? true
        : t == QLatin1String("usb-c")             ? usb || !ids.typec.isEmpty()
        : t == QLatin1String("usb-a")             ? usb && ids.typec.isEmpty()
        : t == QLatin1String("audio")             ? !ids.jack.isEmpty()
        : t == QLatin1String("ethernet")          ? !ids.net.isEmpty()
        : t == QLatin1String("sd")                ? !ids.sd.isEmpty()
        : t == QLatin1String("power")             ? !ids.power.isEmpty()
                                                  : !ids.video.isEmpty() && !usb && ids.typec.isEmpty();
    if (!fits)
        return false;
    // One on a card is one of that card's. (A panel's cable may go to any
    // of them.)
    const Module *of = m_desk.module(moduleOf(ids, m_ports->scan(), m_desk, m_view));
    return m->kind == QLatin1String("panel") || !of || of->id == m->id || (of->kind != QLatin1String("card") && m->kind != QLatin1String("card"));
}

void DeskCalibration::link(Drawn &d, SavedPort ids)
{
    // the half the firmware pairs with one that was found, if both say so
    const Scan &s = m_ports->scan();
    for (const QString &id : {ids.usb2, ids.usb3}) {
        const Half *h = s.half(id);
        const Half *peer = h ? s.half(h->peer) : nullptr;
        if (peer && peer->peer == h->id && peer->side != h->side) {
            SavedPort more;
            (peer->side == 2 ? more.usb2 : more.usb3) = peer->id;
            ids.fill(more);
        }
        if (h && ids.typec.isEmpty())
            ids.typec = h->typec;
    }
    // a kernel port is on one port alone: the last word counts
    for (Drawn &o : m_drawn) {
        for (const auto &[_, field] : idFields()) {
            if (o.key != d.key && !(ids.*field).isEmpty() && o.port.*field == ids.*field)
                (o.port.*field).clear();
        }
    }
    if (d.port.fits(ids)) {
        d.port.fill(ids);
    } else {
        for (const auto &[_, field] : idFields())
            d.port.*field = ids.*field;
    }
}

// A part with one port of a kind left with nothing linked, and one of it left
// in the kernel: they are each other's, with nothing plugged in to say so.
void DeskCalibration::deduce()
{
    if (!m_ports)
        return;
    const QList<Row> rows = resolveDesk(m_ports->scan(), together(), m_view).rows;
    for (const QString &type : {QStringLiteral("ethernet"), QStringLiteral("hdmi"), QStringLiteral("displayport"), QStringLiteral("dvi"), QStringLiteral("vga")}) {
        for (const Module &m : std::as_const(m_desk.modules)) {
            if (m.kind == QLatin1String("panel") || !m.in(m_view))
                continue;
            QList<Drawn *> drawnOnes;
            for (Drawn &d : m_drawn) {
                // (a small box has its ports on two faces, all of one board)
                const Module *of = m_desk.module(d.port.module);
                if (d.port.type == type && d.port.ids().isEmpty() && of && of->in(m_view) && (d.port.module == m.id || (m.kind == QLatin1String("chassis") && of->kind == m.kind)))
                    drawnOnes << &d;
            }
            QList<SavedPort> there;
            for (const Row &r : rows) {
                if (r.port.module.isEmpty() && r.port.type == type && r.owner == m.id && !r.port.ids().isEmpty())
                    there << r.port;
            }
            if (drawnOnes.size() == 1 && there.size() == 1) {
                link(*drawnOnes.first(), there.first());
                m_dirty = true;
            }
        }
    }
}

// ---- what is plugged in ----------------------------------------------------

QSet<QString> DeskCalibration::on() const
{
    return m_ports ? occupied(m_ports->scan(), m_desk.internal, Layout()) : QSet<QString>();
}

QList<DeskCalibration::Thing> DeskCalibration::allThings() const
{
    QList<Thing> out;
    if (!m_ports)
        return out;
    const Scan &s = m_ports->scan();
    QSet<QString> left = on();
    for (const QString &id : m_desk.hidden)
        left.remove(id);
    const auto add = [&](Thing t) {
        for (const QString &id : t.ids.ids())
            left.remove(id);
        Row r;
        r.port = t.ids;
        bringToLife(r, s, true);
        if (t.name.isEmpty())
            t.name = r.device.isEmpty() ? QStringLiteral("Something") : r.device;
        t.key = t.ids.ids().first();
        out << t;
    };
    // (a screen on a USB-C port, with a hub in it or without)
    const auto screenOver = [&](Thing &t) {
        const TypeC *c = s.typec(t.typec);
        t.screen = c && c->display;
        for (const Video &v : s.videos) {
            if (c && v.on && v.typec == t.typec) {
                t.screen = true;
                t.connector = v.name;
            }
        }
    };
    for (const int side : {2, 3}) {
        for (const Half &h : s.halves) {
            if (h.side != side || !left.contains(h.id))
                continue;
            Thing t;
            (side == 2 ? t.ids.usb2 : t.ids.usb3) = h.id;
            t.hub = h.holdsHub;
            t.devs << h.dev;
            const Half *peer = s.half(h.peer);
            // Where the firmware pairs no halves, or pairs this one with a port
            // that has no hub in it, a hub's other one may be any such hub's on
            // the other side: what is needed behind that counts too.
            const auto alone = [&](const Half &one) {
                const Half *other = s.half(one.peer);
                return !other || !other->holdsHub;
            };
            if (h.holdsHub && alone(h)) {
                for (const Half &o : s.halves) {
                    if (o.side != side && o.holdsHub && alone(o) && !insideHub(o, m_desk.internal))
                        t.devs << o.dev;
                }
            }
            // (a hub is on both halves, and calls itself the same on each)
            if (!peer && side == 2 && h.holdsHub) {
                for (const Half &o : s.halves) {
                    if (o.side == 3 && o.holdsHub && o.peer.isEmpty() && left.contains(o.id) && o.device == h.device)
                        peer = &o;
                }
            }
            if (peer && peer->side != side && left.contains(peer->id)) {
                (side == 2 ? t.ids.usb3 : t.ids.usb2) = peer->id;
                t.devs << peer->dev;
            }
            t.typec = h.typec.isEmpty() && peer ? peer->typec : h.typec;
            if (left.contains(t.typec))
                t.ids.typec = t.typec;
            screenOver(t);
            add(t);
        }
    }
    for (const TypeC &c : s.typecs) {
        if (left.contains(c.id)) {
            Thing t;
            t.ids.typec = t.typec = c.id;
            screenOver(t);
            add(t);
        }
    }
    for (const Video &v : s.videos) {
        if (left.contains(v.id)) {
            Thing t;
            t.ids.video = v.id;
            t.screen = true;
            t.connector = v.name;
            // (two of one model are told apart by the sign put up on each)
            const bool twin = std::count_if(s.videos.begin(), s.videos.end(), [&](const Video &o) { return o.on && o.screen == v.screen; }) > 1;
            t.name = v.screen.isEmpty() ? QStringLiteral("The screen on %1").arg(v.name) : twin ? QStringLiteral("%1 on %2").arg(v.screen, v.name) : v.screen;
            add(t);
        }
    }
    for (const Net &n : s.nets) {
        if (left.contains(n.id)) {
            Thing t;
            t.ids.net = n.id;
            t.link = n.name;
            add(t);
        }
    }
    for (const Jack &j : s.jacks) {
        if (left.contains(j.id)) {
            Thing t;
            t.ids.jack = j.id;
            t.name = QStringLiteral("What is in the “%1” sound jack").arg(QString(j.name).remove(QStringLiteral(" Jack")));
            add(t);
        }
    }
    for (const CardSlot &c : s.cards) {
        if (left.contains(c.id)) {
            Thing t;
            t.ids.sd = c.id;
            add(t);
        }
    }
    return out;
}

QString DeskCalibration::needed(const Thing &t) const
{
    // (which screen is on which port is asked, whether or not it is the
    // only one: a picture that goes is no way to find anything)
    if (t.screen)
        return QStringLiteral("a screen stays where it is");
    const Scan &s = m_ports->scan();
    Need all;
    for (auto it = s.needs.cbegin(); it != s.needs.cend(); ++it) {
        if (!t.holds(it.key()))
            continue;
        all.keyboard = all.keyboard || it->keyboard;
        all.pointer = all.pointer || it->pointer;
        all.input = all.input || it->input;
        all.radio = all.radio || it->radio;
        if (!it->busy.isEmpty())
            return it->busy;
    }
    // (a small machine can have its power that way)
    if (const TypeC *c = s.typec(t.typec); c && c->charging)
        return QStringLiteral("the machine may have its power from it");
    for (const Net &n : s.nets) {
        if (n.id == t.ids.net && !n.busy.isEmpty())
            return n.busy;
    }
    if (!t.ids.sd.isEmpty())
        return QStringLiteral("the card may be in use");
    const auto another = [&](const QStringList &list) { return std::any_of(list.begin(), list.end(), [&](const QString &dev) { return !t.holds(dev); }); };
    const bool keyboard = all.keyboard && !another(s.keyboards), pointer = all.pointer && !another(s.pointers);
    if (keyboard || pointer) {
        // (another that says it is one, but can't be counted on)
        bool perhaps = false;
        for (auto it = s.needs.cbegin(); it != s.needs.cend(); ++it)
            perhaps = perhaps || (!t.holds(it.key()) && ((keyboard && it->keyboard) || (pointer && it->pointer)));
        return QStringLiteral("it %1 the only %2").arg(perhaps ? QStringLiteral("may be") : QStringLiteral("is"), keyboard && pointer ? QStringLiteral("keyboard and mouse") : keyboard ? QStringLiteral("keyboard") : QStringLiteral("mouse"));
    }
    // (that another one works is no more than likely: a security key, a pad
    // of a few keys and a scanner all call themselves keyboards)
    if (all.input)
        return QStringLiteral("something may be typed or pointed with it");
    if (all.radio)
        return QStringLiteral("a wireless keyboard or mouse may be on it");
    return {};
}

bool DeskCalibration::screensTold() const
{
    bool any = false;
    for (const Video &v : m_ports->scan().videos) {
        if (v.on && v.shape == QLatin1String("displayport") && v.typec.isEmpty())
            return false;
        any = any || v.on;
    }
    return any;
}

QString DeskCalibration::unsure(const Thing &t) const
{
    const Scan &s = m_ports->scan();
    const QString cable = QStringLiteral("a screen or the power may come by the same cable");
    const QString nobody = QStringLiteral("what hangs on it can't be told");
    // what is in a USB-C port and is known to be USB and no more
    const auto plain = [&](const TypeC &c) { return c.plain && std::none_of(s.docks.begin(), s.docks.end(), [&](const Dock &d) { return d.typec == c.id; }); };
    const TypeC *in = s.typec(t.typec);
    if (!t.typec.isEmpty() && (!in || t.devs.isEmpty() || (in->partner && !plain(*in))))
        return nobody;
    if (!t.devs.isEmpty()) {
        // One cable can be several things here: the kernel doesn't always
        // say which USB port a USB-C connector or a dock's cable is on.
        bool loose = false;
        for (const TypeC &c : s.typecs) {
            if (!c.partner || c.id == t.typec || std::any_of(s.halves.begin(), s.halves.end(), [&](const Half &h) { return h.typec == c.id; }))
                continue;
            if (!plain(c))
                return cable;
            loose = true;
        }
        if (std::any_of(s.docks.begin(), s.docks.end(), [](const Dock &d) { return d.typec.isEmpty(); })
            || (s.docks.isEmpty() && std::any_of(s.halves.begin(), s.halves.end(), [](const Half &h) { return h.dock; })))
            return QStringLiteral("a dock may hang on the same cable");
        for (const QString &dev : t.devs) {
            if (!s.needs.contains(dev))
                return nobody;
        }
        for (auto it = s.needs.cbegin(); it != s.needs.cend(); ++it) {
            if (t.holds(it.key()) && !it->known)
                return nobody;
        }
        // (a hub is what a screen's or a dock's cable shows as, where no
        // USB-C connector is told of at all, or none that knows of a partner)
        if (t.hub && !(in && in->partner))
            return cable;
        // Many a USB-C controller can't say what else its partner does: with
        // no mode to its name it may be the screen all the same, by its hub or
        // its sound. A lone drive is none.
        const bool drive = !t.hub && std::all_of(t.devs.begin(), t.devs.end(), [&](const QString &dev) { return s.needs.value(dev).drive; });
        if ((!t.typec.isEmpty() || loose) && !drive && !screensTold())
            return cable;
        return {};
    }
    // a jack is sound, a cable that no network uses is only that
    return !t.ids.jack.isEmpty() || !t.ids.net.isEmpty() ? QString() : nobody;
}

QString DeskCalibration::mustStay(const Thing &t) const
{
    const QString why = needed(t);
    return why.isEmpty() ? unsure(t) : why;
}

DeskCalibration::Thing DeskCalibration::traced() const
{
    for (const Thing &t : allThings()) {
        if (t.ids.shares(m_traced))
            return t;
    }
    return {};
}

DeskCalibration::Thing DeskCalibration::asked() const
{
    // (one that is being looked for is asked about until it is told, also
    // while it is out: never the next in the list, under words meant for it)
    if (!m_tracing.isEmpty())
        return traced();
    const QList<Thing> all = allThings();
    for (const Thing &t : all) {
        if (!m_asked.isEmpty() && t.key == m_asked)
            return t;
    }
    for (const Thing &t : all) {
        if (!holder(t.ids) && !m_later.contains(t.key))
            return t;
    }
    return {};
}

QString DeskCalibration::asking() const
{
    return m_step != QLatin1String("occupied") ? QString() : m_tracing == QLatin1String("gone") ? m_asked : asked().key;
}

QVariantList DeskCalibration::things() const
{
    QVariantList out;
    if (!QStringList{QStringLiteral("occupied"), QStringLiteral("empty"), QStringLiteral("review")}.contains(m_step))
        return out;
    for (const Thing &t : allThings()) {
        const Drawn *d = holder(t.ids);
        const QString why = mustStay(t);
        bool link = !t.link.isEmpty(), drive = false, printer = false;
        for (auto it = m_ports->scan().needs.cbegin(); it != m_ports->scan().needs.cend(); ++it) {
            link = link || (it->link && t.holds(it.key()));
            drive = drive || (it->drive && t.holds(it.key()));
            printer = printer || (it->printer && t.holds(it.key()));
        }
        // (it is in one of the ports that are taken for empty ones)
        const bool among = !d && std::any_of(m_drawn.begin(), m_drawn.end(), [&](const Drawn &o) { return numberable(o) && !o.passed && takes(o, t.ids); });
        out << QVariantMap{{QStringLiteral("key"), t.key},
                           {QStringLiteral("name"), t.name},
                           {QStringLiteral("port"), d ? d->port.label : QString()},
                           {QStringLiteral("portKey"), d ? d->key : 0},
                           {QStringLiteral("hub"), t.hub},
                           {QStringLiteral("screen"), t.screen},
                           {QStringLiteral("connector"), t.connector},
                           {QStringLiteral("later"), m_later.contains(t.key)},
                           {QStringLiteral("traces"), why.isEmpty()},
                           {QStringLiteral("why"), why},
                           {QStringLiteral("among"), among},
                           // (who writes to a drive past its file systems is
                           // not to be seen without root)
                           {QStringLiteral("warn"), link ? QStringLiteral("A network goes with it until it is back in.") : drive ? QStringLiteral("Not while something is being copied onto it.") : printer ? QStringLiteral("Not while it is printing.") : QString()}};
    }
    return out;
}

void DeskCalibration::ask(const QString &thing)
{
    m_asked = thing;
    m_later.remove(thing);
    m_tracing.clear();
    m_error.clear();
    Q_EMIT changed();
}

void DeskCalibration::answer(int port)
{
    Drawn *d = drawn(port);
    if (m_step != QLatin1String("occupied") || !d)
        return;
    SavedPort ids = asked().ids;
    QString name = asked().name;
    // (still out, and told from memory)
    if (m_tracing == QLatin1String("gone") || (m_tracing == QLatin1String("back") && ids.ids().isEmpty())) {
        ids.fill(m_traced);
        name.clear();
    }
    if (ids.ids().isEmpty())
        return;
    if (!takes(*d, ids)) {
        const Module *of = m_desk.module(moduleOf(ids, m_ports->scan(), m_desk, m_view));
        const Module *m = m_desk.module(d->port.module);
        const bool elsewhere = of && m && of->id != m->id && (of->kind == QLatin1String("card") || m->kind == QLatin1String("card")) && m->kind != QLatin1String("panel");
        m_error = elsewhere ? QStringLiteral("That can't be: the kernel has it on “%1”, and “%2” is on “%3”.").arg(of->name, d->port.label, m->name)
                            : QStringLiteral("That can't be: it doesn't go into “%1” (%2).").arg(d->port.label, typeName(d->port.type));
        Q_EMIT changed();
        return;
    }
    link(*d, ids);
    if (!name.isEmpty())
        d->heard = name;
    m_asked.clear();
    m_tracing.clear();
    touched();
    Q_EMIT said(QStringLiteral("linked"));
}

void DeskCalibration::isInside()
{
    const Thing t = asked();
    if (m_step != QLatin1String("occupied") || t.key.isEmpty())
        return;
    // a hub on the board has ports of its own that count; anything else on
    // a header (lights, a pump) is not to be seen
    (t.hub ? m_desk.internal : m_desk.hidden) << t.ids.ids();
    for (Drawn &d : m_drawn) {
        if (d.port.shares(t.ids)) {
            for (const auto &[_, field] : idFields())
                (d.port.*field).clear();
        }
    }
    m_asked.clear();
    m_tracing.clear();
    touched();
}

void DeskCalibration::notInside(const QString &id)
{
    // (both its halves)
    const Half *h = m_ports ? m_ports->scan().half(id) : nullptr;
    for (const QString &one : {id, h ? h->peer : QString()}) {
        m_desk.hidden.removeAll(one);
        m_desk.internal.removeAll(one);
    }
    touched();
}

QVariantList DeskCalibration::inside() const
{
    QVariantList out;
    if (!m_ports || m_step != QLatin1String("occupied"))
        return out;
    const Scan &s = m_ports->scan();
    for (const Half &h : s.halves) {
        const Half *peer = s.half(h.peer);
        const bool said = m_desk.hidden.contains(h.id) || m_desk.internal.contains(h.id);
        if (said && h.occupied && !(h.side == 3 && peer && peer->occupied))
            out << QVariantMap{{QStringLiteral("id"), h.id}, {QStringLiteral("name"), h.device}};
    }
    for (const Video &v : s.videos) {
        if (v.on && m_desk.hidden.contains(v.id))
            out << QVariantMap{{QStringLiteral("id"), v.id}, {QStringLiteral("name"), v.screen.isEmpty() ? v.name : v.screen}};
    }
    for (const Jack &j : s.jacks) {
        if (j.on && m_desk.hidden.contains(j.id))
            out << QVariantMap{{QStringLiteral("id"), j.id}, {QStringLiteral("name"), j.name}};
    }
    return out;
}

void DeskCalibration::later()
{
    const QString key = asked().key;
    if (key.isEmpty())
        return;
    m_later << key;
    m_asked.clear();
    m_tracing.clear();
    Q_EMIT changed();
}

void DeskCalibration::trace()
{
    const Thing t = asked();
    if (m_step != QLatin1String("occupied") || t.key.isEmpty() || !mustStay(t).isEmpty())
        return;
    m_asked = t.key;
    m_traced = t.ids;
    // (not by what was read some time ago: heardScan goes on from here)
    m_tracing = QStringLiteral("looking");
    m_doubt = -1;
    m_error.clear();
    m_ports->rescan();
    Q_EMIT changed();
}

// ---- the empty ones --------------------------------------------------------

bool DeskCalibration::numberable(const Drawn &d) const
{
    // (a screen can't be carried from port to port; the rest say nothing)
    static const QStringList types{QStringLiteral("usb-a"), QStringLiteral("usb-c"), QStringLiteral("audio"), QStringLiteral("ethernet"), QStringLiteral("sd")};
    const Module *m = m_desk.module(d.port.module);
    return types.contains(d.port.type) && d.port.ids().isEmpty() && m && m->in(m_view);
}

// the empty ports a hand comes by one after the other: a face at a time, a
// part at a time, down and across
QList<int> DeskCalibration::numbers() const
{
    struct Spot {
        int key;
        qsizetype face;
        double part;
        QString module;
        int row;
        double x;
    };
    QList<Spot> spots;
    for (const Drawn &d : m_drawn) {
        if (!numberable(d) || d.passed)
            continue;
        const Module *m = m_desk.module(d.port.module);
        const QPointF at = m->onFace(d.port.x, d.port.y);
        // (five millimetres are one row)
        spots << Spot{d.key, deskFaces().indexOf(m->face), m->at.y(), m->id, int(std::lround(at.y() * faceSize(m_view, m->face).height() / 5)), at.x()};
    }
    std::sort(spots.begin(), spots.end(), [](const Spot &a, const Spot &b) { return std::tie(a.face, a.part, a.module, a.row, a.x) < std::tie(b.face, b.part, b.module, b.row, b.x); });
    QList<int> out;
    for (const Spot &s : std::as_const(spots))
        out << s.key;
    return out;
}

int DeskCalibration::nextKey() const
{
    return m_order.value(m_at);
}

int DeskCalibration::next() const
{
    if (m_listening.isEmpty())
        return 0;
    return m_at < m_order.size() ? m_at + 1 : 0;
}

void DeskCalibration::listen()
{
    if (m_step != QLatin1String("empty") || !m_listening.isEmpty())
        return;
    // (from where it was, where it was stopped in the middle)
    if (m_said.isEmpty() || m_at >= m_order.size()) {
        m_order = numbers();
        m_at = 0;
    }
    if (m_order.isEmpty())
        return;
    m_said.clear();
    m_inside.clear();
    const QSet<QString> now = on();
    for (const QString &id : now) {
        if (m_desk.hidden.contains(id))
            m_inside << id;
    }
    // Nor is a keyboard or a drive in use that starts anew one: with no port
    // told it would be heard as the thing somebody carries round.
    for (const Thing &t : allThings()) {
        if (!holder(t.ids) && !needed(t).isEmpty()) {
            for (const QString &id : t.ids.ids())
                m_inside << id;
        }
    }
    m_base = onByHand();
    m_last = 0;
    m_lastIds.clear();
    m_replugs.clear();
    m_lastOut = false;
    m_listening = QStringLiteral("waiting");
    m_reminders = 0;
    m_remind.start(m_remindMs);
    Q_EMIT changed();
}

void DeskCalibration::stop()
{
    if (m_listening.isEmpty())
        return;
    m_listening.clear();
    m_settle.stop();
    m_remind.stop();
    if (m_said.isEmpty())
        m_said = {{QStringLiteral("what"), QStringLiteral("stopped")}};
    Q_EMIT changed();
}

void DeskCalibration::say(const QString &what, const QString &name, int key)
{
    const Drawn *d = drawn(key);
    m_said = {{QStringLiteral("what"), what},
              {QStringLiteral("name"), name},
              {QStringLiteral("number"), d ? int(m_order.indexOf(key)) + 1 : 0},
              {QStringLiteral("label"), d ? d->port.label : QString()}};
    m_reminders = 0;
    if (!m_listening.isEmpty())
        m_remind.start(m_remindMs);
    Q_EMIT changed();
    Q_EMIT said(what);
}

void DeskCalibration::skip()
{
    if (m_listening.isEmpty() || m_at >= m_order.size())
        return;
    const int key = nextKey();
    ++m_at;
    if (Drawn *d = drawn(key))
        d->passed = true;
    say(QStringLiteral("skipped"), {}, key);
    if (m_at >= m_order.size()) {
        stop();
        say(QStringLiteral("done"));
    }
}

void DeskCalibration::leaveOut(int key)
{
    Drawn *d = drawn(key);
    if (!d || !m_listening.isEmpty())
        return;
    d->passed = !d->passed;
    m_order = numbers();
    m_at = 0;
    m_said.clear();
    Q_EMIT changed();
}

// Nobody goes round with a screen, and one may fall asleep meanwhile; and a
// thing inside the machine that starts anew is no plug.
QSet<QString> DeskCalibration::onByHand() const
{
    QSet<QString> out = on() - m_inside;
    for (const Video &v : m_ports->scan().videos)
        out.remove(v.id);
    return out;
}

void DeskCalibration::hearkens()
{
    const QSet<QString> now = onByHand();
    const QSet<QString> gone = m_base - now;
    m_base -= gone;
    if (gone.intersects(m_lastIds)) {
        m_lastOut = true;
        if (m_again) {
            m_again = false;
            m_settle.stop();
            m_listening = QStringLiteral("waiting");
        }
    }
    QSet<QString> came = now - m_base;
    if (m_lastOut && came.intersects(m_lastIds)) {
        // out of the port that was done last and in again: twice is a sign
        m_lastOut = false;
        m_base += came & m_lastIds;
        came -= m_lastIds;
        const qint64 at = m_clock.elapsed();
        m_replugs.removeIf([&](qint64 t) { return at - t > ReplugMs; });
        m_replugs << at;
        if (m_replugs.size() >= 2) {
            m_replugs.clear();
            m_settle.stop();
            m_again = false;
            m_listening = QStringLiteral("waiting");
            skip();
            return;
        }
        if (came.isEmpty()) {
            m_again = true;
            m_listening = QStringLiteral("settling");
            m_settle.start(m_settleMs);
            return;
        }
    }
    if (came.isEmpty()) {
        if (!m_again && m_listening != QLatin1String("waiting")) {
            m_settle.stop();
            m_listening = QStringLiteral("waiting");
        }
    } else if (m_listening == QLatin1String("waiting") || m_again) {
        m_again = false;
        m_listening = QStringLiteral("settling");
        m_settle.start(m_settleMs);
    }
}

void DeskCalibration::settled()
{
    if (m_listening != QLatin1String("settling"))
        return;
    m_listening = QStringLiteral("waiting");
    if (m_again) {
        m_again = false;
        say(QStringLiteral("already"), {}, m_last);
        return;
    }
    const Scan &s = m_ports->scan();
    const QSet<QString> came = onByHand() - m_base;
    const Plug plug = onePlug(s, came);
    if (!plug.any) {
        Q_EMIT changed();
        return;
    }
    if (plug.several) {
        m_listening = QStringLiteral("several");
        say(QStringLiteral("several"));
        return;
    }
    Row live;
    live.port = plug.ids;
    bringToLife(live, s, true);
    const QString name = live.device.isEmpty() ? QStringLiteral("a device") : live.device;
    m_base += came;

    // the slower half of what was linked last
    Drawn *last = drawn(m_last);
    if (last && !m_lastOut && last->heard == name && last->port.fits(plug.ids)) {
        last->port.fill(plug.ids);
        for (const QString &id : plug.ids.ids())
            m_lastIds << id;
        touched();
        return;
    }
    if (const Drawn *there = holder(plug.ids)) {
        // (its other half may be news)
        Drawn *d = drawn(there->key);
        SavedPort more = plug.ids;
        for (const Drawn &o : std::as_const(m_drawn)) {
            for (const auto &[_, field] : idFields()) {
                if (o.key != d->key && o.port.*field == more.*field)
                    (more.*field).clear();
            }
        }
        d->port.fill(more);
        m_last = d->key;
        const QStringList ids = d->port.ids();
        m_lastIds = QSet<QString>(ids.begin(), ids.end());
        m_lastOut = false;
        touched();
        say(QStringLiteral("already"), name, d->key);
        return;
    }

    // whose turn it is, or the next that such a thing goes into at all: what
    // is passed over has a shape of its own to try
    int at = m_at;
    while (at < m_order.size() && !(drawn(m_order.at(at)) && takes(*drawn(m_order.at(at)), plug.ids)))
        ++at;
    if (at >= m_order.size()) {
        // one passed over before, then
        for (at = 0; at < m_at; ++at) {
            const Drawn *d = drawn(m_order.at(at));
            if (d && d->port.ids().isEmpty() && !d->passed && takes(*d, plug.ids))
                break;
        }
        if (at >= m_at) {
            say(QStringLiteral("odd"), name);
            return;
        }
    }
    Drawn *d = drawn(m_order.at(at));
    link(*d, plug.ids);
    d->heard = name;
    m_last = d->key;
    const QStringList ids = d->port.ids();
    m_lastIds = QSet<QString>(ids.begin(), ids.end());
    m_lastOut = false;
    m_replugs.clear();
    if (at >= m_at)
        m_at = at + 1;
    touched();
    say(QStringLiteral("linked"), name, d->key);
    const bool left = std::any_of(m_order.begin(), m_order.end(), [&](int key) {
        const Drawn *o = drawn(key);
        return o && o->port.ids().isEmpty() && !o->passed;
    });
    if (!left) {
        stop();
        say(QStringLiteral("done"), name, d->key);
    }
}

QVariantList DeskCalibration::sequence() const
{
    QVariantList out;
    if (m_step != QLatin1String("empty"))
        return out;
    const QList<int> order = m_listening.isEmpty() && m_said.isEmpty() ? numbers() : m_order;
    for (qsizetype i = 0; i < order.size(); ++i) {
        const Drawn *d = drawn(order.at(i));
        if (!d)
            continue;
        const Module *m = m_desk.module(d->port.module);
        out << QVariantMap{{QStringLiteral("key"), d->key},
                           {QStringLiteral("number"), int(i) + 1},
                           {QStringLiteral("label"), d->port.label},
                           {QStringLiteral("module"), m ? m->name : QString()},
                           {QStringLiteral("type"), d->port.type},
                           {QStringLiteral("linked"), !d->port.ids().isEmpty()},
                           {QStringLiteral("heard"), d->heard},
                           {QStringLiteral("passed"), d->passed}};
    }
    return out;
}

void DeskCalibration::moveHeard(int from, int to)
{
    const Drawn *source = drawn(from);
    if (from == to || !source || source->port.ids().isEmpty() || !m_order.contains(to))
        return;
    struct Found {
        SavedPort ids;
        QString heard;
    };
    // along the ports it could have been in
    QList<int> keys;
    QList<std::optional<Found>> found;
    for (const int key : std::as_const(m_order)) {
        const Drawn *d = drawn(key);
        if (!d || !takes(*d, source->port))
            continue;
        keys << key;
        SavedPort ids;
        ids.fill(d->port);
        found << (ids.ids().isEmpty() ? std::nullopt : std::optional(Found{ids, d->heard}));
    }
    const qsizetype f = keys.indexOf(from), t = keys.indexOf(to);
    if (f < 0 || t < 0) {
        m_error = QStringLiteral("It doesn't go into that one.");
        Q_EMIT changed();
        return;
    }
    // What is in its new place moves one on, and the next, up to an empty
    // one: a port that was missed out is put right by one move. With none
    // empty that way, those between close up behind it.
    const std::optional<Found> it = found.at(f);
    found[f].reset();
    const qsizetype way = t > f ? 1 : -1;
    qsizetype free = t;
    while (free >= 0 && free < found.size() && found.at(free))
        free += way;
    if (free >= 0 && free < found.size()) {
        for (qsizetype i = free; i != t; i -= way)
            found[i] = found.at(i - way);
    } else {
        for (qsizetype i = f; i != t; i += way)
            found[i] = found.at(i + way);
    }
    found[t] = it;
    for (qsizetype i = 0; i < keys.size(); ++i) {
        Drawn *d = drawn(keys.at(i));
        for (const auto &[_, field] : idFields())
            d->port.*field = found.at(i) ? found.at(i)->ids.*field : QString();
        d->heard = found.at(i) ? found.at(i)->heard : QString();
        if (found.at(i))
            d->passed = false;
    }
    touched();
}

// ---- what is left over -----------------------------------------------------

QStringList DeskCalibration::rest() const
{
    QStringList out;
    if (!m_ports || m_step != QLatin1String("review"))
        return out;
    Desk d = together();
    d.complete = true; // (what only might be a port is off the map then)
    for (const Row &r : resolveDesk(m_ports->scan(), d, m_view).rows) {
        if (r.port.module.isEmpty() && !r.connected && !r.port.ids().isEmpty())
            out << r.port.label;
    }
    return out;
}

void DeskCalibration::hideRest()
{
    if (!m_ports || m_step != QLatin1String("review"))
        return;
    Desk d = together();
    d.complete = true;
    for (const Row &r : resolveDesk(m_ports->scan(), d, m_view).rows) {
        if (r.port.module.isEmpty() && !r.connected)
            m_desk.hidden << r.port.ids();
    }
    touched();
}

// ---- what comes and goes ---------------------------------------------------

void DeskCalibration::heardScan()
{
    if (m_step == QLatin1String("idle"))
        return;
    if (!m_listening.isEmpty()) {
        hearkens();
    } else if (!m_tracing.isEmpty()) {
        const QSet<QString> now = on();
        const QStringList ids = m_traced.ids();
        const bool there = std::any_of(ids.begin(), ids.end(), [&](const QString &id) { return now.contains(id); });
        if (m_tracing == QLatin1String("looking")) {
            const bool may = there && mustStay(traced()).isEmpty();
            m_tracing = may ? QStringLiteral("out") : QString();
            if (there && !may)
                Q_EMIT said(QStringLiteral("stays"));
        } else if (m_tracing == QLatin1String("out") && there) {
            // Mounted since, or the way the network goes now; or it can't be
            // told any more, and that for a while: a thing half out is that
            // for a moment.
            const Thing t = traced();
            const bool must = !needed(t).isEmpty(), doubt = must || !unsure(t).isEmpty();
            const qint64 at = m_clock.elapsed();
            if (doubt && m_doubt < 0)
                m_doubt = at;
            else if (!doubt)
                m_doubt = -1;
            if (must || (doubt && at - m_doubt >= WatchMs / 2)) {
                m_tracing.clear();
                Q_EMIT said(QStringLiteral("stays"));
            }
        } else if (m_tracing == QLatin1String("out") && !there) {
            m_tracing = QStringLiteral("gone");
            Q_EMIT said(QStringLiteral("traced"));
        } else if (m_tracing == QLatin1String("gone") && there) {
            m_tracing = QStringLiteral("back");
        } else if (m_tracing == QLatin1String("back") && !there) {
            m_tracing = QStringLiteral("gone");
        }
        if (m_tracing == QLatin1String("out"))
            m_watch.start();
    }
    Q_EMIT changed();
}
