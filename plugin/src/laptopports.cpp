// plugin/src/laptopports.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "laptopports.h"

#include "jackwatch.h"
#include "portleaders.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QPointer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSocketNotifier>
#include <QThreadPool>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <fcntl.h>
#include <libudev.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <numeric>
#include <sys/socket.h>
#include <unistd.h>

using namespace portmap;

namespace {
// well inside the second a plug may take to show, and long enough for a
// hub's burst
constexpr int PortsSettleMs = 150;
} // namespace

LaptopPorts::LaptopPorts(QObject *parent)
    : QAbstractListModel(parent)
    , m_jacks(std::make_unique<JackWatch>())
{
    m_soon.setSingleShot(true);
    m_soon.setInterval(PortsSettleMs);
    connect(&m_soon, &QTimer::timeout, this, &LaptopPorts::rescan);
    connect(m_jacks.get(), &JackWatch::changed, this, &LaptopPorts::rescan);
}

LaptopPorts::~LaptopPorts()
{
    deafen();
}

// ---- the model -------------------------------------------------------------

int LaptopPorts::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : count();
}

QHash<int, QByteArray> LaptopPorts::roleNames() const
{
    return {{IdRole, "id"},
            {LabelRole, "label"},
            {TypeRole, "type"},
            {SideRole, "side"},
            {PositionRole, "position"},
            {CalibratedRole, "calibrated"},
            {PositionSourceRole, "positionSource"},
            {MappedRole, "mapped"},
            {ConnectedRole, "connected"},
            {DeviceNameRole, "deviceName"},
            {SpeedRole, "speed"},
            {PossibleRole, "possible"},
            {OrderKnownRole, "orderKnown"},
            {HintRole, "hint"},
            {MissingHalfRole, "missingHalf"}};
}

QVariantMap LaptopPorts::asMap(const Row &r)
{
    return {{QStringLiteral("id"), r.id},
            {QStringLiteral("label"), r.port.label},
            {QStringLiteral("type"), r.port.type},
            {QStringLiteral("side"), r.port.side},
            {QStringLiteral("position"), r.port.position},
            {QStringLiteral("calibrated"), r.source == QLatin1String("user")},
            {QStringLiteral("positionSource"), r.source},
            {QStringLiteral("mapped"), r.mapped},
            {QStringLiteral("connected"), r.connected},
            {QStringLiteral("deviceName"), r.device},
            {QStringLiteral("speed"), r.speed},
            {QStringLiteral("possible"), r.possible},
            {QStringLiteral("orderKnown"), r.orderKnown},
            {QStringLiteral("hint"), r.hint},
            // (what is on the half that isn't known won't show here)
            {QStringLiteral("missingHalf"), missingHalf(r.port)},
            // a desktop's: the module it is on, and where: `placed` on its
            // drawn part, `fx` and `fy` on the face (`side`), turned `turn`
            {QStringLiteral("module"), r.owner},
            {QStringLiteral("placed"), !r.port.module.isEmpty()},
            {QStringLiteral("x"), r.port.x},
            {QStringLiteral("y"), r.port.y},
            {QStringLiteral("fx"), r.fx},
            {QStringLiteral("fy"), r.fy},
            {QStringLiteral("turn"), r.turn}};
}

QVariantMap LaptopPorts::moduleMap(const Module &m)
{
    return {{QStringLiteral("id"), m.id},
            {QStringLiteral("kind"), m.kind},
            {QStringLiteral("name"), m.name},
            {QStringLiteral("face"), m.face},
            {QStringLiteral("x"), m.at.x()},
            {QStringLiteral("y"), m.at.y()},
            {QStringLiteral("w"), m.at.width()},
            {QStringLiteral("h"), m.at.height()},
            {QStringLiteral("turn"), m.turn},
            {QStringLiteral("source"), m.source},
            {QStringLiteral("state"), m.state},
            {QStringLiteral("absent"), m.absent()},
            {QStringLiteral("there"), m.there},
            {QStringLiteral("what"), m.what},
            {QStringLiteral("ports"), int(m.ports.size())},
            // (a part with no name of its own would match nobody else's)
            {QStringLiteral("exports"), m.source == QLatin1String("user") && !m.is.isEmpty() && m.state.isEmpty()}};
}

QVariantList LaptopPorts::modules() const
{
    QVariantList out;
    for (const Module &m : m_here.modules) {
        if (!laptop() && m.in(m_view))
            out << moduleMap(m);
    }
    return out;
}

bool LaptopPorts::calibrated() const
{
    if (laptop())
        return !m_user.ports.isEmpty();
    return std::any_of(m_here.modules.begin(), m_here.modules.end(), [&](const Module &m) { return m.in(m_view) && m.source == QLatin1String("user"); });
}

QVariant LaptopPorts::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= count())
        return {};
    return asMap(m_now.rows.at(index.row())).value(QString::fromLatin1(roleNames().value(role)));
}

QVariantList LaptopPorts::ports() const
{
    QVariantList out;
    for (const Row &r : m_now.rows)
        out << asMap(r);
    return out;
}

QVariantList LaptopPorts::unresolved() const
{
    QVariantList out;
    for (const Loose &l : m_now.loose) {
        out << QVariantMap{{QStringLiteral("id"), l.id},
                           {QStringLiteral("kind"), l.kind},
                           {QStringLiteral("what"), l.what},
                           {QStringLiteral("connected"), l.connected},
                           {QStringLiteral("deviceName"), l.device}};
    }
    return out;
}

QString LaptopPorts::machine() const
{
    const Machine &m = m_scan.machine;
    if (!laptop()) {
        // (a machine somebody built is known by its board)
        const QString product = realWords(m.product);
        const QString maker = product.isEmpty() ? realWords(m.boardVendor) : realWords(m.vendor), model = product.isEmpty() ? realWords(m.boardName) : product;
        // (some makers begin the product's name with their own)
        const QString name = model.startsWith(maker, Qt::CaseInsensitive) ? model : maker + QLatin1Char(' ') + model;
        return name.trimmed().isEmpty() ? QStringLiteral("Unknown machine") : name.simplified();
    }
    if (!m.known())
        return QStringLiteral("Unknown machine");
    // (a maker that puts a code in the product's name has the words in the
    // version, and the other way round)
    const bool code = !m.product.contains(QLatin1Char(' ')) && m.version.contains(QLatin1Char(' '));
    return QStringLiteral("%1 %2").arg(m.vendor, code ? m.version : m.product).simplified();
}

QString LaptopPorts::layoutError() const
{
    if (!m_desk.error.isEmpty())
        return QStringLiteral("Your port layout %1 is not used: %2.").arg(m_desk.file, m_desk.error);
    if (!laptop())
        return {};
    if (!m_user.error.isEmpty())
        return QStringLiteral("Your port layout %1 is not used: %2.").arg(m_user.file, m_user.error);
    if (!m_shipped.error.isEmpty())
        return QStringLiteral("The shell's port layout for this machine is not used: %1.").arg(m_shipped.error);
    return {};
}

// ---- reading ---------------------------------------------------------------

LaptopPorts::Read LaptopPorts::readAll(const QString &root, const QList<RawJack> &raw, const QString &userDir, const QString &shippedDir)
{
    Read r;
    r.scan = portmap::scan(root, raw);
    r.user = loadLayout(userDir, r.scan.machine);
    r.shipped = loadLayout(shippedDir, r.scan.machine);
    readDesk(r, userDir);
    if (r.view != QLatin1String("laptop")) {
        // (the user's own first: a file somebody gave them)
        r.known = loadModules(userDir + QStringLiteral("/modules")) + loadModules(shippedDir + QStringLiteral("/modules"));
        readNeeds(r.scan, root);
    }
    return r;
}

void LaptopPorts::readDesk(Read &r, const QString &userDir)
{
    r.desk = userDir.isEmpty() ? Desk() : loadDesk(userDir + QStringLiteral("/desktop"), r.scan.machine);
    r.view = r.desk.view.isEmpty() ? guessView(r.scan.machine) : r.desk.view;
    // What an older shell kept for this machine, until a layout made of
    // modules is saved. The old file stays as it is, whatever comes of it.
    if (r.view != QLatin1String("laptop") && r.desk.error.isEmpty() && r.desk.modules.isEmpty() && !r.desk.complete && r.user.found) {
        Desk old = fromLaptop(r.user, r.view);
        old.view = r.desk.view;
        old.hidden << r.desk.hidden;
        old.hidden.removeDuplicates();
        r.desk = old;
    }
}

void LaptopPorts::rescan()
{
    if (m_busy) {
        m_again = true; // (what is being read may be from before the change)
        return;
    }
    m_busy = true;
    const QPointer<LaptopPorts> self(this);
    QThreadPool::globalInstance()->start([self, root = m_root, raw = m_jacks->jacks(), user = m_userDir, shipped = m_shippedDir] {
        auto read = std::make_shared<Read>(readAll(root, raw, user, shipped));
        QMetaObject::invokeMethod(qApp, [self, read, root] {
            if (!self)
                return;
            self->m_busy = false;
            if (self->m_again || self->m_root != root) {
                self->m_again = false;
                self->rescan();
                return;
            }
            self->take(std::move(*read));
        });
    });
}

void LaptopPorts::take(Read &&r)
{
    m_scan = std::move(r.scan);
    m_user = std::move(r.user);
    m_shipped = std::move(r.shipped);
    m_desk = std::move(r.desk);
    m_view = r.view;
    m_known = std::move(r.known);
    ++m_reads;
    heedNeeds();
    show();
}

void LaptopPorts::show()
{
    m_here = laptop() ? Desk() : fit(m_desk, m_scan, m_view, m_known);
    Resolved next = laptop() ? resolve(m_scan, m_user, m_shipped) : resolveDesk(m_scan, m_here, m_view);
    const bool same = next.rows.size() == m_now.rows.size()
        && std::equal(next.rows.begin(), next.rows.end(), m_now.rows.begin(), [](const Row &a, const Row &b) { return a.id == b.id; });
    if (same) {
        m_now = std::move(next);
        if (count() > 0)
            Q_EMIT dataChanged(index(0), index(count() - 1));
    } else {
        beginResetModel();
        m_now = std::move(next);
        endResetModel();
    }
    Q_EMIT scanned();
}

QString LaptopPorts::keep(const Layout &l)
{
    Layout next = l;
    next.found = true;
    next.error.clear();
    const QString wrong = saveLayout(m_userDir, next, m_scan.machine);
    if (!wrong.isEmpty())
        return wrong;
    // one being read now may have the file from before
    if (m_busy)
        m_again = true;
    m_user = next;
    show();
    return {};
}

QString LaptopPorts::keepDesk(const Desk &d)
{
    const QString wrong = saveDesk(deskDir(), d, m_scan);
    if (!wrong.isEmpty())
        return wrong;
    if (m_busy)
        m_again = true;
    Read again;
    again.scan.machine = m_scan.machine;
    again.user = m_user;
    readDesk(again, m_userDir);
    const bool other = again.view != m_view;
    m_desk = again.desk;
    m_view = again.view;
    show();
    // (another way to draw it wants other things read)
    if (other)
        rescan();
    return {};
}

QString LaptopPorts::chooseView(const QString &view)
{
    if (!view.isEmpty() && !QStringList{QStringLiteral("laptop"), QStringLiteral("tower"), QStringLiteral("compact")}.contains(view))
        return QStringLiteral("laptop, tower or compact");
    if (m_reads == 0)
        return QStringLiteral("the ports are not read yet");
    if (!m_desk.error.isEmpty())
        return QStringLiteral("%1 can't be used: %2").arg(m_desk.file, m_desk.error);
    if (view == m_desk.view)
        return {};
    // (what an older shell kept is only carried over once there is more to
    // write than this)
    Desk next = m_desk.found && !m_desk.file.isEmpty() ? m_desk : Desk();
    next.view = view;
    return keepDesk(next);
}

QString LaptopPorts::hide(const QString &id)
{
    if (!laptop()) {
        Desk next = m_desk;
        for (const Row &r : std::as_const(m_now.rows)) {
            if (r.id != id)
                continue;
            if (r.port.ids().isEmpty() && r.source != QLatin1String("user"))
                return QStringLiteral("this port is from a layout file");
            next.hidden << r.port.ids();
            // (one that was placed comes off its module)
            if (Module *m = next.module(r.port.module)) {
                m->ports.removeIf([&](const SavedPort &p) { return p.label == r.port.label && p.x == r.port.x && p.y == r.port.y; });
            }
            return keepDesk(next);
        }
        for (const Loose &l : std::as_const(m_now.loose)) {
            if (l.id == id) {
                next.hidden << id;
                return keepDesk(next);
            }
        }
        return QStringLiteral("no such port");
    }
    for (const Row &r : std::as_const(m_now.rows)) {
        if (r.id != id || r.source == QLatin1String("user"))
            continue;
        Layout next = m_user;
        // (one put in by hand in a shipped layout has no id to go by)
        if (r.port.ids().isEmpty())
            return QStringLiteral("this port is from the shell's layout");
        next.hidden << r.port.ids();
        return keep(next);
    }
    for (const Loose &l : std::as_const(m_now.loose)) {
        if (l.id == id) {
            Layout next = m_user;
            next.hidden << id;
            return keep(next);
        }
    }
    return QStringLiteral("no such port");
}

QString LaptopPorts::exportName() const
{
    return layoutName(m_scan.machine);
}

QString LaptopPorts::exportLayout(const QString &path) const
{
    if (m_user.ports.isEmpty())
        return QStringLiteral("nothing is calibrated yet");
    if (!path.startsWith(QLatin1Char('/')))
        return QStringLiteral("a whole path is needed");
    const QString to = QFileInfo(path).isDir() ? path + QLatin1Char('/') + exportName() : path;
    QSaveFile out(to);
    const QByteArray text = layoutJson(m_user, m_scan.machine, true);
    if (!out.open(QIODevice::WriteOnly) || out.write(text) != text.size() || !out.commit())
        return QStringLiteral("can't write %1: %2").arg(to, out.errorString());
    return {};
}

QString LaptopPorts::exportModuleName(const QString &id) const
{
    const Module *m = m_here.module(id);
    return m ? moduleFile(*m) : QString();
}

QString LaptopPorts::exportModule(const QString &id, const QString &path) const
{
    const Module *m = m_here.module(id);
    if (!m || laptop())
        return QStringLiteral("no such module");
    if (m->source != QLatin1String("user"))
        return QStringLiteral("nothing is calibrated on it yet");
    if (!moduleMap(*m).value(QStringLiteral("exports")).toBool())
        return QStringLiteral("it has no name of its own that another machine could know it by");
    if (!path.startsWith(QLatin1Char('/')))
        return QStringLiteral("a whole path is needed");
    const QString to = QFileInfo(path).isDir() ? path + QLatin1Char('/') + moduleFile(*m) : path;
    QSaveFile out(to);
    const QByteArray text = moduleJson(*m, m_scan, m_view);
    if (!out.open(QIODevice::WriteOnly) || out.write(text) != text.size() || !out.commit())
        return QStringLiteral("can't write %1: %2").arg(to, out.errorString());
    return {};
}

QString LaptopPorts::dump() const
{
    QList<RawJack> raw = m_jacks->jacks();
    if (m_root.isEmpty() && raw.isEmpty()) {
        JackWatch once;
        once.open();
        raw = once.jacks();
    }
    const Read r = readAll(m_root, raw, m_userDir, m_shippedDir);
    const bool folds = r.view == QLatin1String("laptop");
    const Desk here = folds ? Desk() : fit(r.desk, r.scan, r.view, r.known);
    const Resolved now = folds ? resolve(r.scan, r.user, r.shipped) : resolveDesk(r.scan, here, r.view);
    const Machine &m = r.scan.machine;
    const auto layoutLine = [](const Layout &l) {
        return !l.error.isEmpty() ? QStringLiteral("not used, %1 (%2)").arg(l.error, l.file) : l.found ? QStringLiteral("%1 ports (%2)").arg(l.ports.size()).arg(l.file) : QStringLiteral("none");
    };
    QStringList out;
    out << QStringLiteral("machine: %1 | %2 | %3 | chassis %4 | %5").arg(m.vendor, m.product, m.version).arg(m.chassis).arg(folds ? QStringLiteral("laptop") : QStringLiteral("not a laptop"));
    out << QStringLiteral("board: %1 | %2 | built-in display: %3").arg(m.boardVendor, m.boardName, m.screen ? QStringLiteral("yes") : QStringLiteral("no"));
    out << QStringLiteral("drawn as: %1 (%2)").arg(r.view, r.desk.view.isEmpty() ? QStringLiteral("by its kind of case") : QStringLiteral("picked by you"));
    if (folds) {
        out << QStringLiteral("your layout: ") + layoutLine(r.user);
        out << QStringLiteral("shipped layout: ") + layoutLine(r.shipped);
    } else {
        out << QStringLiteral("your layout: ")
                + (!r.desk.error.isEmpty() ? QStringLiteral("not used, %1 (%2)").arg(r.desk.error, r.desk.file)
                       : r.desk.file.isEmpty() ? QStringLiteral("none") + (r.desk.found ? QStringLiteral(" (from the laptop kind: %1)").arg(r.user.file) : QString())
                                               : r.desk.file);
        out << QString() << QStringLiteral("modules (%1)").arg(here.modules.size());
        for (const Module &mod : here.modules) {
            out << QStringLiteral("  %1 [%2] %3%4 | %5 %6,%7 %8x%9").arg(mod.id, mod.kind, mod.name, mod.what.isEmpty() ? QString() : QStringLiteral(" (%1)").arg(mod.what), mod.face)
                       .arg(mod.at.x(), 0, 'f', 2).arg(mod.at.y(), 0, 'f', 2).arg(mod.at.width(), 0, 'f', 2).arg(mod.at.height(), 0, 'f', 2)
                    + QStringLiteral(" turned %1 | %2 ports%3%4").arg(mod.turn).arg(mod.ports.size()).arg(mod.source.isEmpty() ? QString() : QStringLiteral(" (%1)").arg(mod.source),
                                                                                                              mod.state.isEmpty() ? QString() : QStringLiteral(" | ") + mod.state);
            if (!mod.is.isEmpty() || !mod.slot.isEmpty())
                out << QStringLiteral("      ") + mod.is.join(QStringLiteral(" | ")) + (mod.slot.isEmpty() ? QString() : QStringLiteral(" at %1 (%2)").arg(mod.slot, mod.address));
        }
        out << QString() << QStringLiteral("PCI devices with ports (%1)").arg(r.scan.pci.size());
        for (const Pci &p : r.scan.pci)
            out << QStringLiteral("  %1 = %2 | %3:%4 %5:%6 | %7%8").arg(p.address, p.path, p.vendor, p.device, p.subVendor, p.subDevice, p.dock ? QStringLiteral("on a dock") : p.onBoard ? QStringLiteral("on the board") : QStringLiteral("a card"), p.name.isEmpty() ? QString() : QStringLiteral(" | ") + p.name);
        out << QString() << QStringLiteral("keyboards to be counted on: %1, pointers: %2").arg(r.scan.keyboards.size()).arg(r.scan.pointers.size());
        for (auto it = r.scan.needs.cbegin(); it != r.scan.needs.cend(); ++it)
            out << QStringLiteral("  %1:%2%3%4%5%6%7%8").arg(it.key(), it->keyboard ? QStringLiteral(" keyboard") : QString(), it->pointer ? QStringLiteral(" pointer") : QString(), it->drive ? QStringLiteral(" drive") : it->printer ? QStringLiteral(" printer") : QString(),
                                                              it->link ? QStringLiteral(" network") : QString(), it->input && !it->keyboard && !it->pointer ? QStringLiteral(" input") : QString(), it->radio ? QStringLiteral(" bluetooth") : QString(),
                                                              !it->busy.isEmpty() ? QStringLiteral(", must stay in: ") + it->busy : it->known ? QStringLiteral(" known") : QStringLiteral(" not known through and through"));
        for (const Net &n : r.scan.nets)
            out << QStringLiteral("  %1:%2").arg(n.name, n.busy.isEmpty() ? QStringLiteral(" no network uses it") : QStringLiteral(" must stay in: ") + n.busy);
        out << QStringLiteral("the way out goes by: ") + (r.scan.routes.isEmpty() ? QStringLiteral("nothing") : r.scan.routes.join(QStringLiteral(", ")));
    }
    if (!folds && !(here.hidden + here.internal).isEmpty())
        out << QString() << QStringLiteral("inside the machine, by your word: ") + (here.hidden + here.internal).join(QStringLiteral(", "));
    out << QString() << QStringLiteral("ports (%1)").arg(now.rows.size());
    for (const Row &row : now.rows) {
        const SavedPort &p = row.port;
        out << QStringLiteral("  %1 [%2] %3 | position: %4%5 | %6")
                   .arg(p.label, p.type, row.possible ? QStringLiteral("possible port") : row.mapped ? QStringLiteral("mapped") : QStringLiteral("no live state"),
                        p.side.isEmpty()     ? row.owner.isEmpty() ? QStringLiteral("unknown") : QStringLiteral("unknown, on ") + row.owner
                            : !folds         ? QStringLiteral("%1 %2,%3%4 (%5)").arg(p.side).arg(row.fx, 0, 'f', 2).arg(row.fy, 0, 'f', 2).arg(p.module.isEmpty() ? QString() : QStringLiteral(" on ") + p.module, row.source)
                                             : QStringLiteral("%1 %2 (%3)").arg(p.side).arg(p.position, 0, 'f', 2).arg(row.source),
                        !row.hint.isEmpty() ? QStringLiteral(", the codec says ") + row.hint : row.orderKnown ? QString() : QStringLiteral(", order unknown"),
                        row.connected ? QStringLiteral("connected: %1 %2").arg(row.device, row.speed).trimmed() : QStringLiteral("empty"));
        QStringList ids;
        for (const QString &id : p.ids()) {
            const Half *h = r.scan.half(id);
            const TypeC *t = r.scan.typec(id);
            ids << (h ? QStringLiteral("%1 = %2").arg(h->kernel, id) : t ? QStringLiteral("%1 = %2").arg(t->kernel, id) : id);
        }
        out << QStringLiteral("      ") + ids.join(QStringLiteral("; "));
    }
    out << QString() << QStringLiteral("unresolved (%1)").arg(now.loose.size());
    for (const Loose &l : now.loose) {
        const Half *h = r.scan.half(l.id);
        const TypeC *t = r.scan.typec(l.id);
        out << QStringLiteral("  %1 | %2 = %3 | %4").arg(l.what, h ? h->kernel : t ? t->kernel : QString(), l.id, l.connected ? QStringLiteral("connected: ") + l.device : QStringLiteral("empty"));
    }
    if (!now.viaDock.isEmpty())
        out << QString() << QStringLiteral("via dock, port unknown: ") + now.viaDock.join(QStringLiteral(", "));
    out << QString() << QStringLiteral("every kernel USB port (%1)").arg(r.scan.halves.size());
    for (const Half &h : r.scan.halves) {
        const Place &p = h.place;
        out << QStringLiteral("  %1 | %2 | %3 | peer %4 | %5%6")
                   .arg(h.kernel, h.connect.isEmpty() ? QStringLiteral("no connect_type") : h.connect,
                        p.there ? QStringLiteral("panel=%1 horizontal=%2 vertical=%3%4%5").arg(p.panel, p.horizontal, p.vertical, p.lid ? QStringLiteral(" lid") : QString(), p.dock ? QStringLiteral(" dock") : QString())
                                : QStringLiteral("no location"),
                        h.peer.isEmpty() ? QStringLiteral("none") : h.peer, h.occupied ? h.device : QStringLiteral("empty"), h.dock ? QStringLiteral(" | on a dock") : QString());
    }
    // It is to be sent to somebody: no hardware address (udev names some
    // network adapters by theirs, "enx" and twelve digits), and nobody's name
    // by way of their home directory.
    static const QRegularExpression named(QStringLiteral("\\b(en|wl|ww|sl|ib)x[0-9a-f]{12}(?![0-9a-f])"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression address(QStringLiteral("\\b[0-9a-f]{2}([:-][0-9a-f]{2}){5}\\b"), QRegularExpression::CaseInsensitiveOption);
    QString text = out.join(QLatin1Char('\n'));
    text.replace(named, QStringLiteral("\\1x…")).replace(address, QStringLiteral("…"));
    if (const QString home = QDir::homePath(); home.size() > 1)
        text.replace(home + QLatin1Char('/'), QStringLiteral("~/"));
    return text;
}

// ---- hearing of changes ----------------------------------------------------

void LaptopPorts::setRunning(bool on)
{
    if (on == m_running)
        return;
    m_running = on;
    if (on) {
        listen();
        rescan();
    } else {
        deafen();
        m_soon.stop();
        m_again = false;
    }
    Q_EMIT runningChanged();
}

void LaptopPorts::setRoot(const QString &r)
{
    if (r == m_root)
        return;
    m_root = r;
    if (m_running) {
        listen();
        rescan();
    }
    Q_EMIT placesChanged();
}

void LaptopPorts::setShippedDir(const QString &d)
{
    if (d == m_shippedDir)
        return;
    m_shippedDir = d;
    if (m_running)
        rescan();
    Q_EMIT placesChanged();
}

void LaptopPorts::setUserDir(const QString &d)
{
    if (d == m_userDir)
        return;
    m_userDir = d;
    if (m_running)
        rescan();
    Q_EMIT placesChanged();
}

void LaptopPorts::deafen()
{
    m_routeHeard.reset();
    ignoreNeeds();
    for (int i = 0; i < 3; ++i) {
        m_udevHeard[i].reset();
        if (m_monitors[i])
            udev_monitor_unref(m_monitors[i]);
        m_monitors[i] = nullptr;
    }
    if (m_udev)
        udev_unref(m_udev);
    m_udev = nullptr;
    if (m_route >= 0)
        ::close(m_route);
    m_route = -1;
    m_jacks->close();
}

// What a desktop's calibration goes by besides, as it changes: what is
// mounted and what swap is on (the kernel marks both files at a change, and
// udev says nothing of one), and the keyboards and the drives there are.
// Only once it is known to be no laptop, which has no use for it.
void LaptopPorts::heedNeeds()
{
    if (!m_running || laptop()) {
        ignoreNeeds();
        return;
    }
    if (m_needsHeard)
        return;
    m_needsHeard = true;
    const char *const files[2] = {"/proc/self/mountinfo", "/proc/swaps"};
    for (int i = 0; i < 2; ++i) {
        m_held[i] = ::open(QFile::encodeName(m_root + QLatin1String(files[i])).constData(), O_RDONLY | O_CLOEXEC | O_NONBLOCK);
        if (m_held[i] < 0)
            continue;
        m_heldHeard[i] = std::make_unique<QSocketNotifier>(m_held[i], QSocketNotifier::Exception);
        connect(m_heldHeard[i].get(), &QSocketNotifier::activated, this, [this] {
            if (!m_soon.isActive())
                m_soon.start();
        });
    }
    if (m_udev)
        hearUdev(2, "udev", {"block", "input"});
    // (what changed since the reading that said it is no laptop)
    if (m_root.isEmpty())
        m_soon.start();
}

void LaptopPorts::ignoreNeeds()
{
    m_needsHeard = false;
    for (int i = 0; i < 2; ++i) {
        m_heldHeard[i].reset();
        if (m_held[i] >= 0)
            ::close(m_held[i]);
        m_held[i] = -1;
    }
    m_udevHeard[2].reset();
    if (m_monitors[2])
        udev_monitor_unref(m_monitors[2]);
    m_monitors[2] = nullptr;
}

void LaptopPorts::hearUdev(int which, const char *source, std::initializer_list<const char *> subsystems)
{
    udev_monitor *monitor = m_monitors[which] = udev_monitor_new_from_netlink(m_udev, source);
    if (!monitor)
        return;
    for (const char *subsystem : subsystems)
        udev_monitor_filter_add_match_subsystem_devtype(monitor, subsystem, nullptr);
    if (udev_monitor_enable_receiving(monitor) >= 0) {
        m_udevHeard[which] = std::make_unique<QSocketNotifier>(udev_monitor_get_fd(monitor), QSocketNotifier::Read);
        connect(m_udevHeard[which].get(), &QSocketNotifier::activated, this, [this, which] { udevSaid(which); });
    }
}

void LaptopPorts::listen()
{
    deafen();
    if (!m_root.isEmpty())
        return; // (a made-up machine's events are not this one's)
    m_jacks->open();

    m_udev = udev_new();
    for (int i = 0; m_udev && i < 2; ++i)
        hearUdev(i, i == 0 ? "kernel" : "udev", {"usb", "typec", "drm", "power_supply", "mmc", "net", "sound", "thunderbolt"});

    // a network cable: udev says nothing of one, the routing socket does
    m_route = ::socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC | SOCK_NONBLOCK, NETLINK_ROUTE);
    sockaddr_nl to{};
    to.nl_family = AF_NETLINK;
    to.nl_groups = RTMGRP_LINK;
    if (m_route >= 0 && ::bind(m_route, reinterpret_cast<sockaddr *>(&to), sizeof to) == 0) {
        m_routeHeard = std::make_unique<QSocketNotifier>(m_route, QSocketNotifier::Read);
        connect(m_routeHeard.get(), &QSocketNotifier::activated, this, [this] {
            char bin[8192];
            while (::recv(m_route, bin, sizeof bin, 0) > 0) { }
            if (!m_soon.isActive())
                m_soon.start();
        });
    }
}

void LaptopPorts::udevSaid(int which)
{
    bool any = false;
    while (udev_device *d = udev_monitor_receive_device(m_monitors[which])) {
        any = true;
        const char *subsystem = udev_device_get_subsystem(d);
        const char *action = udev_device_get_action(d);
        // a sound card came or went (not a stream on one that is there)
        if (which == 1 && subsystem && action && std::strcmp(subsystem, "sound") == 0 && std::strcmp(action, "change") != 0) {
            const char *name = udev_device_get_sysname(d);
            if (name && std::strncmp(name, "controlC", 8) == 0)
                m_jacks->open();
        }
        udev_device_unref(d);
    }
    // (not started anew at each event: a steady stream of them would hold
    // the reading off for good)
    if (any && !m_soon.isActive())
        m_soon.start();
}

// ---- the labels ------------------------------------------------------------

QVariantList LaptopPorts::leaders(const QVariantList &ports, const QVariantMap &room)
{
    QList<QPointF> at;
    QStringList modules;
    for (const QVariant &v : ports) {
        const QVariantMap p = v.toMap();
        at << QPointF(p.value(QStringLiteral("x")).toDouble(), p.value(QStringLiteral("y")).toDouble());
        modules << p.value(QStringLiteral("module")).toString();
    }
    const auto len = [&](const char *name) { return room.value(QLatin1String(name)).toDouble(); };
    LeaderRoom r;
    r.left = len("left");
    r.right = len("right");
    r.width = len("width");
    r.height = len("height");
    r.labelWide = len("labelWide");
    r.labelHigh = len("labelHigh");
    r.gap = len("gap");
    r.heading = len("heading");
    r.row = len("row");
    r.lane = len("lane");
    QVariantList out;
    for (const Leader &l : portmap::leaders(at, modules, r)) {
        QVariantList line;
        for (const QPointF &p : l.line)
            line << p;
        out << QVariantMap{{QStringLiteral("left"), l.onLeft}, {QStringLiteral("y"), l.y}, {QStringLiteral("high"), l.high}, {QStringLiteral("heads"), l.heads}, {QStringLiteral("line"), line}};
    }
    return out;
}

double LaptopPorts::leaderHeight(int ports, int modules, double high, double gap, double heading)
{
    return portmap::leaderHeight(ports, modules, high, gap, heading);
}

QVariantList LaptopPorts::spread(const QVariantList &anchors, double gap, double lo, double hi)
{
    const qsizetype n = anchors.size();
    QVariantList out(n);
    if (n == 0)
        return out;
    // more than there is room for: closer together, but never out of order
    if (n > 1 && gap * double(n - 1) > hi - lo)
        gap = std::max(0.0, hi - lo) / double(n - 1);
    std::vector<qsizetype> order(static_cast<size_t>(n));
    std::iota(order.begin(), order.end(), 0);
    std::stable_sort(order.begin(), order.end(), [&](qsizetype a, qsizetype b) { return anchors.at(a).toDouble() < anchors.at(b).toDouble(); });
    // Runs of labels pushed up against each other, each at the mean of where
    // its labels would like to be: joined while two overlap. With each
    // label's own offset taken off, that is where they are least far away.
    struct Run {
        double sum;
        qsizetype size;
        double at() const { return sum / double(size); }
    };
    std::vector<Run> runs;
    for (qsizetype k = 0; k < n; ++k) {
        runs.push_back({anchors.at(order[size_t(k)]).toDouble() - gap * double(k), 1});
        while (runs.size() > 1 && runs[runs.size() - 2].at() >= runs.back().at()) {
            runs[runs.size() - 2].sum += runs.back().sum;
            runs[runs.size() - 2].size += runs.back().size;
            runs.pop_back();
        }
    }
    qsizetype k = 0;
    const double top = hi - gap * double(n - 1);
    for (const Run &run : runs) {
        const double base = std::clamp(run.at(), lo, std::max(lo, top));
        for (qsizetype i = 0; i < run.size; ++i, ++k)
            out[order[size_t(k)]] = base + gap * double(k);
    }
    return out;
}
