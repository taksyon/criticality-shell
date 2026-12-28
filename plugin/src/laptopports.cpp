// plugin/src/laptopports.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "laptopports.h"

#include "jackwatch.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QPointer>
#include <QSaveFile>
#include <QSocketNotifier>
#include <QThreadPool>

#include <algorithm>
#include <cmath>
#include <cstring>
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
            {QStringLiteral("missingHalf"), missingHalf(r.port)}};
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
    if (!m.known())
        return QStringLiteral("Unknown machine");
    // (a maker that puts a code in the product's name has the words in the
    // version, and the other way round)
    const bool code = !m.product.contains(QLatin1Char(' ')) && m.version.contains(QLatin1Char(' '));
    return QStringLiteral("%1 %2").arg(m.vendor, code ? m.version : m.product).simplified();
}

QString LaptopPorts::layoutError() const
{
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
    return r;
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
    ++m_reads;
    show();
}

void LaptopPorts::show()
{
    Resolved next = resolve(m_scan, m_user, m_shipped);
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

QString LaptopPorts::hide(const QString &id)
{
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

QString LaptopPorts::dump() const
{
    QList<RawJack> raw = m_jacks->jacks();
    if (m_root.isEmpty() && raw.isEmpty()) {
        JackWatch once;
        once.open();
        raw = once.jacks();
    }
    const Read r = readAll(m_root, raw, m_userDir, m_shippedDir);
    const Resolved now = resolve(r.scan, r.user, r.shipped);
    const Machine &m = r.scan.machine;
    const auto layoutLine = [](const Layout &l) {
        return !l.error.isEmpty() ? QStringLiteral("not used, %1 (%2)").arg(l.error, l.file) : l.found ? QStringLiteral("%1 ports (%2)").arg(l.ports.size()).arg(l.file) : QStringLiteral("none");
    };
    QStringList out;
    out << QStringLiteral("machine: %1 | %2 | %3 | chassis %4 | %5").arg(m.vendor, m.product, m.version).arg(m.chassis).arg(m.laptop() ? QStringLiteral("laptop") : QStringLiteral("not a laptop"));
    out << QStringLiteral("your layout: ") + layoutLine(r.user);
    out << QStringLiteral("shipped layout: ") + layoutLine(r.shipped);
    out << QString() << QStringLiteral("ports (%1)").arg(now.rows.size());
    for (const Row &row : now.rows) {
        const SavedPort &p = row.port;
        out << QStringLiteral("  %1 [%2] %3 | position: %4%5 | %6")
                   .arg(p.label, p.type, row.possible ? QStringLiteral("possible port") : row.mapped ? QStringLiteral("mapped") : QStringLiteral("no live state"),
                        p.side.isEmpty() ? QStringLiteral("unknown") : QStringLiteral("%1 %2 (%3)").arg(p.side).arg(p.position, 0, 'f', 2).arg(row.source),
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
    return out.join(QLatin1Char('\n'));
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
    for (int i = 0; i < 2; ++i) {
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

void LaptopPorts::listen()
{
    deafen();
    if (!m_root.isEmpty())
        return; // (a made-up machine's events are not this one's)
    m_jacks->open();

    m_udev = udev_new();
    for (int i = 0; m_udev && i < 2; ++i) {
        udev_monitor *monitor = m_monitors[i] = udev_monitor_new_from_netlink(m_udev, i == 0 ? "kernel" : "udev");
        if (!monitor)
            continue;
        for (const char *subsystem : {"usb", "typec", "drm", "power_supply", "mmc", "net", "sound", "thunderbolt"})
            udev_monitor_filter_add_match_subsystem_devtype(monitor, subsystem, nullptr);
        if (udev_monitor_enable_receiving(monitor) >= 0) {
            m_udevHeard[i] = std::make_unique<QSocketNotifier>(udev_monitor_get_fd(monitor), QSocketNotifier::Read);
            connect(m_udevHeard[i].get(), &QSocketNotifier::activated, this, [this, i] { udevSaid(i); });
        }
    }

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
