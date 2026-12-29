// plugin/src/laptopports.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "portdesk.h"
#include "portlayout.h"
#include "portresolve.h"
#include "portscan.h"

#include <QAbstractListModel>
#include <QSizeF>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <initializer_list>
#include <memory>

class JackWatch;
class QSocketNotifier;
struct udev;
struct udev_monitor;

// The machine's own sockets, one row each: what kind it is, where on the
// case, and what is plugged into it now (modules/hardware/PortMap.qml).
// Read from sysfs off the GUI thread (portscan.h), put together with the
// layouts (portlayout.h, portresolve.h). While `running` it is read again
// when something comes or goes: udev says so for USB, USB-C, screens and
// cards, ALSA for the jacks, the kernel's routing socket for a network
// cable, and for a desktop the kernel for what is mounted and for swap.
// Nothing is polled (but for DeskCalibration, while something is wanted
// out), and shut it holds nothing open.
// (By its name for laptops, which came first: a desktop is shown by its
// parts, `modules`, portdesk.h.)
class LaptopPorts : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)
    // "" for this machine; a directory with a sys/, a proc/ and a `jacks`
    // file for a made-up one (the checks), which says nothing by itself:
    // rescan() reads it
    Q_PROPERTY(QString root READ root WRITE setRoot NOTIFY placesChanged)
    // where the layouts are: the shell's own, and the user's
    Q_PROPERTY(QString shippedDir READ shippedDir WRITE setShippedDir NOTIFY placesChanged)
    Q_PROPERTY(QString userDir READ userDir WRITE setUserDir NOTIFY placesChanged)

    // how many times it has been read (0: nothing to show yet)
    Q_PROPERTY(int reads READ reads NOTIFY scanned)
    Q_PROPERTY(int count READ count NOTIFY scanned)
    // the rows as a list of maps, for what draws them all at once
    Q_PROPERTY(QVariantList ports READ ports NOTIFY scanned)
    // what can't be told to be a socket: { id, kind, what, connected, deviceName }
    Q_PROPERTY(QVariantList unresolved READ unresolved NOTIFY scanned)
    // devices on a dock whose socket isn't known
    Q_PROPERTY(QStringList viaDock READ viaDock NOTIFY scanned)
    Q_PROPERTY(bool laptop READ laptop NOTIFY scanned)
    Q_PROPERTY(QString machine READ machine NOTIFY scanned)
    // how the machine is drawn: "laptop", "tower" or "compact" (a small box),
    // guessed from its kind of case until the user picks one (chooseView)
    Q_PROPERTY(QString view READ view NOTIFY scanned)
    Q_PROPERTY(bool viewChosen READ viewChosen NOTIFY scanned)
    // the firmware says outright that it is a laptop: nothing to ask
    Q_PROPERTY(bool viewSure READ viewSure NOTIFY scanned)
    // It has a battery of its own: only then can it be asked to do without all
    // that is plugged into it (a desktop's case can be called a laptop's)
    Q_PROPERTY(bool battery READ battery NOTIFY scanned)
    // no laptop: the parts of the case, each { id, kind, name, face, x, y, w,
    // h (of its face), turn, source, state, there, what, ports, exports }
    Q_PROPERTY(QVariantList modules READ modules NOTIFY scanned)
    // the user has placed at least one port
    Q_PROPERTY(bool calibrated READ calibrated NOTIFY scanned)
    // a layout of this machine's that is there and can't be used, in words
    Q_PROPERTY(QString layoutError READ layoutError NOTIFY scanned)

public:
    enum Roles {
        IdRole = Qt::UserRole + 1,
        LabelRole,
        TypeRole,
        SideRole,
        PositionRole,
        CalibratedRole,
        PositionSourceRole,
        MappedRole,
        ConnectedRole,
        DeviceNameRole,
        SpeedRole,
        PossibleRole,
        OrderKnownRole,
        HintRole,
        MissingHalfRole,
    };
    Q_ENUM(Roles)

    explicit LaptopPorts(QObject *parent = nullptr);
    ~LaptopPorts() override;

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    bool running() const { return m_running; }
    void setRunning(bool on);
    QString root() const { return m_root; }
    void setRoot(const QString &r);
    QString shippedDir() const { return m_shippedDir; }
    void setShippedDir(const QString &d);
    QString userDir() const { return m_userDir; }
    void setUserDir(const QString &d);
    int reads() const { return m_reads; }
    int count() const { return int(m_now.rows.size()); }
    QVariantList ports() const;
    QVariantList unresolved() const;
    QStringList viaDock() const { return m_now.viaDock; }
    bool laptop() const { return m_view == QLatin1String("laptop"); }
    QString view() const { return m_view; }
    bool viewChosen() const { return !m_desk.view.isEmpty(); }
    bool viewSure() const { return m_desk.view.isEmpty() && m_scan.machine.chassis > 2 && m_scan.machine.laptop() && (battery() || m_scan.machine.screen); }
    bool battery() const { return m_scan.machine.battery; }
    QVariantList modules() const;
    QString machine() const;
    bool calibrated() const;
    QString layoutError() const;

    // read it all again now (off the GUI thread; `scanned` when it is in)
    Q_INVOKABLE void rescan();
    // everything as text, read there and then: for a terminal
    Q_INVOKABLE QString dump() const;
    // the port isn't one: not listed again. "" or what went wrong
    Q_INVOKABLE QString hide(const QString &id);
    // the calibrated layout for others with this model, written to `path`
    // (a whole path, or a directory). "" or what went wrong
    Q_INVOKABLE QString exportLayout(const QString &path) const;
    Q_INVOKABLE QString exportName() const;
    // draw it as "laptop", "tower" or "compact" from now on ("": as its case
    // says). "" or what went wrong
    Q_INVOKABLE QString chooseView(const QString &view);
    // one part's calibrated layout, for others who have the same part
    Q_INVOKABLE QString exportModule(const QString &id, const QString &path) const;
    Q_INVOKABLE QString exportModuleName(const QString &id) const;
    // a face of a case in millimetres
    Q_INVOKABLE static QSizeF faceSize(const QString &face, const QString &view) { return portmap::faceSize(view, face); }
    // Lines and labels for ports on a face (portleaders.h). `ports`: { x, y,
    // module } in px; `room`: LeaderRoom's by name. For each { left, y, high,
    // heads, line }
    Q_INVOKABLE static QVariantList leaders(const QVariantList &ports, const QVariantMap &room);
    Q_INVOKABLE static double leaderHeight(int ports, int modules, double high, double gap, double heading);
    // Where labels go beside anchors along an edge: each as near its anchor
    // as it can be, `gap` apart at least, inside lo..hi, in the anchors'
    // order (so no two lines cross). `anchors` in any order; a centre for
    // each comes back.
    Q_INVOKABLE static QVariantList spread(const QVariantList &anchors, double gap, double lo, double hi);

    // for the wizard (PortCalibration)
    const portmap::Scan &scan() const { return m_scan; }
    const portmap::Layout &userLayout() const { return m_user; }
    const portmap::Layout &shippedLayout() const { return m_shipped; }
    const portmap::Resolved &resolved() const { return m_now; }
    // write the user's layout and show it at once; "" or what went wrong
    QString keep(const portmap::Layout &l);
    // a desktop's layout, as it fits the machine now (ids as the scan has them)
    const portmap::Desk &desk() const { return m_here; }
    const QList<portmap::Module> &knownModules() const { return m_known; }
    QString deskDir() const { return m_userDir + QStringLiteral("/desktop"); }
    QString keepDesk(const portmap::Desk &d);

    static QVariantMap asMap(const portmap::Row &r);
    static QVariantMap moduleMap(const portmap::Module &m);

Q_SIGNALS:
    void runningChanged();
    void placesChanged();
    void scanned();

private:
    struct Read {
        portmap::Scan scan;
        portmap::Layout user;
        portmap::Layout shipped;
        portmap::Desk desk;
        QString view;
        QList<portmap::Module> known;
    };
    static Read readAll(const QString &root, const QList<portmap::RawJack> &raw, const QString &userDir, const QString &shippedDir);
    static void readDesk(Read &r, const QString &userDir);
    void take(Read &&r);
    void show();
    void listen();
    void deafen();
    void hearUdev(int which, const char *source, std::initializer_list<const char *> subsystems);
    void udevSaid(int which);
    void heedNeeds();
    void ignoreNeeds();

    bool m_running = false;
    QString m_root;
    QString m_shippedDir;
    QString m_userDir;
    int m_reads = 0;
    bool m_busy = false;
    bool m_again = false;
    portmap::Scan m_scan;
    portmap::Layout m_user;
    portmap::Layout m_shipped;
    portmap::Resolved m_now;
    // a desktop's: as the file has it, as it is on the machine now, and what
    // is known of parts like its own
    portmap::Desk m_desk;
    portmap::Desk m_here;
    QString m_view; // ("" until it is read)
    QList<portmap::Module> m_known;

    // a hub brings a burst of events: read once they pause
    QTimer m_soon;
    std::unique_ptr<JackWatch> m_jacks;
    udev *m_udev = nullptr;
    // the kernel's own events, which come at once, and udev's of the same,
    // which come when its rules are done (up to a second later) and are what
    // a sound card's permissions wait for; the third is a desktop's alone
    udev_monitor *m_monitors[3] = {nullptr, nullptr, nullptr};
    std::unique_ptr<QSocketNotifier> m_udevHeard[3];
    // /proc's own files of what is mounted and of swap, a desktop's alone
    bool m_needsHeard = false;
    int m_held[2] = {-1, -1};
    std::unique_ptr<QSocketNotifier> m_heldHeard[2];
    int m_route = -1;
    std::unique_ptr<QSocketNotifier> m_routeHeard;
};
