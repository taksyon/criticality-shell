// plugin/src/laptopports.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "portlayout.h"
#include "portresolve.h"
#include "portscan.h"

#include <QAbstractListModel>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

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
// cable. Nothing is polled, and shut it holds nothing open.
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
    bool laptop() const { return m_scan.machine.laptop(); }
    QString machine() const;
    bool calibrated() const { return !m_user.ports.isEmpty(); }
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

    static QVariantMap asMap(const portmap::Row &r);

Q_SIGNALS:
    void runningChanged();
    void placesChanged();
    void scanned();

private:
    struct Read {
        portmap::Scan scan;
        portmap::Layout user;
        portmap::Layout shipped;
    };
    static Read readAll(const QString &root, const QList<portmap::RawJack> &raw, const QString &userDir, const QString &shippedDir);
    void take(Read &&r);
    void show();
    void listen();
    void deafen();
    void udevSaid(int which);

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

    // a hub brings a burst of events: read once they pause
    QTimer m_soon;
    std::unique_ptr<JackWatch> m_jacks;
    udev *m_udev = nullptr;
    // the kernel's own events, which come at once, and udev's of the same,
    // which come when its rules are done (up to a second later) and are what
    // a sound card's permissions wait for
    udev_monitor *m_monitors[2] = {nullptr, nullptr};
    std::unique_ptr<QSocketNotifier> m_udevHeard[2];
    int m_route = -1;
    std::unique_ptr<QSocketNotifier> m_routeHeard;
};
