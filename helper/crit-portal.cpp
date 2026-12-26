// helper/crit-portal.cpp
// SPDX-License-Identifier: GPL-3.0-only
//
// The shell's file chooser portal while the shell is away.
//
// xdg-desktop-portal is told of one backend for the file chooser and asks no
// other: with the shell stopped, or files.portal off, every application that
// opens a file would get nothing. So D-Bus starts this in the shell's place
// (org.freedesktop.impl.portal.desktop.criticality, packaging/), and it
// passes each call on as it came to another backend that is installed (GTK's,
// KDE's ...) and its answer back. A shell that comes up takes the name
// (plugin/src/filechooserportal.h); this then ends with the last call it
// has out, as it does half a minute after there is nothing to do.
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusServiceWatcher>
#include <QDBusVirtualObject>
#include <QHash>
#include <QTimer>

#include <climits>

static const QString kPrefix = QStringLiteral("org.freedesktop.impl.portal.desktop.");
static const QString kName = kPrefix + QStringLiteral("criticality");
static const QString kPath = QStringLiteral("/org/freedesktop/portal/desktop");
static const QString kChooser = QStringLiteral("org.freedesktop.impl.portal.FileChooser");
static const QString kRequest = QStringLiteral("org.freedesktop.impl.portal.Request");

class Relay : public QDBusVirtualObject
{
public:
    explicit Relay(const QDBusConnection &bus)
        : m_bus(bus)
    {
        m_callers.setConnection(bus);
        m_callers.setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
        // the portal itself went: nobody waits for what it asked
        connect(&m_callers, &QDBusServiceWatcher::serviceUnregistered, this, [this](const QString &service) {
            m_callers.removeWatchedService(service);
            for (auto it = m_out.cbegin(); it != m_out.cend(); ++it)
                if (it->caller == service)
                    close(it.key(), it->backend);
        });
        m_idle.setSingleShot(true);
        m_idle.setInterval(30000);
        connect(&m_idle, &QTimer::timeout, qApp, &QCoreApplication::quit);
        m_idle.start();
    }

    // the shell has the name now
    void replaced()
    {
        m_replaced = true;
        rest();
    }

    bool handleMessage(const QDBusMessage &message, const QDBusConnection &) override
    {
        if (message.interface() == kRequest && message.member() == QLatin1String("Close")) {
            if (const auto it = m_out.constFind(message.path()); it != m_out.constEnd())
                close(it.key(), it->backend);
            m_bus.send(message.createReply());
            return true;
        }
        if (message.interface() != kChooser || message.path() != kPath)
            return false;
        const QString backend = other();
        if (backend.isEmpty()) {
            m_bus.send(message.createErrorReply(QDBusError::ServiceUnknown, QStringLiteral("the shell is not running, and there is no other file chooser portal")));
            return true;
        }
        const auto args = message.arguments();
        const QString handle = args.isEmpty() ? QString() : args.first().value<QDBusObjectPath>().path();
        QDBusMessage call = QDBusMessage::createMethodCall(backend, kPath, kChooser, message.member());
        call.setArguments(args);
        message.setDelayedReply(true);
        m_idle.stop();
        ++m_waiting;
        m_out.insert(handle, {backend, message.service()});
        m_callers.addWatchedService(message.service());
        // (as long as the user takes)
        auto *watcher = new QDBusPendingCallWatcher(m_bus.asyncCall(call, INT_MAX), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, message, handle] {
            const QDBusMessage reply = watcher->reply();
            m_bus.send(reply.type() == QDBusMessage::ErrorMessage ? message.createErrorReply(reply.errorName(), reply.errorMessage()) : message.createReply(reply.arguments()));
            watcher->deleteLater();
            m_out.remove(handle);
            --m_waiting;
            rest();
        });
        return true;
    }
    QString introspect(const QString &) const override { return {}; }

private:
    struct Out {
        QString backend;
        QString caller;
    };

    void rest()
    {
        if (m_waiting > 0)
            return;
        if (m_replaced)
            // (the last answer is on its way out first)
            QTimer::singleShot(0, qApp, &QCoreApplication::quit);
        else
            m_idle.start();
    }
    void close(const QString &handle, const QString &backend) { m_bus.send(QDBusMessage::createMethodCall(backend, handle, kRequest, QStringLiteral("Close"))); }

    // the backend to pass calls on to: one that runs or can be started, in
    // this order
    QString other() const
    {
        const auto names = m_bus.interface()->registeredServiceNames().value() + m_bus.interface()->activatableServiceNames().value();
        for (const char *desktop : {"gtk", "kde", "lxqt", "gnome", "xapp"})
            if (const QString name = kPrefix + QLatin1String(desktop); names.contains(name))
                return name;
        return {};
    }

    QDBusConnection m_bus;
    QDBusServiceWatcher m_callers;
    QTimer m_idle;
    QHash<QString, Out> m_out;
    int m_waiting = 0;
    bool m_replaced = false;
};

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return 1;
    Relay relay(bus);
    if (!bus.registerVirtualObject(kPath, &relay, QDBusConnection::SubPath))
        return 1;
    QObject::connect(bus.interface(), &QDBusConnectionInterface::serviceUnregistered, &relay, [&relay](const QString &name) {
        if (name == kName)
            relay.replaced();
    });
    // (logged out: a call still out has nobody to come back to)
    bus.connect(QString(), QStringLiteral("/org/freedesktop/DBus/Local"), QStringLiteral("org.freedesktop.DBus.Local"), QStringLiteral("Disconnected"), &app, SLOT(quit()));
    // (the shell has it already: it answers the call this was started for)
    if (bus.interface()->registerService(kName, QDBusConnectionInterface::DontQueueService, QDBusConnectionInterface::AllowReplacement) != QDBusConnectionInterface::ServiceRegistered)
        return 0;
    return app.exec();
}
