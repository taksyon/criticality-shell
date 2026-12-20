// plugin/src/logindsession.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "logindsession.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusReply>
#include <QDBusUnixFileDescriptor>
#include <QDebug>

namespace {
const QString Service = QStringLiteral("org.freedesktop.login1");
const QString ManagerPath = QStringLiteral("/org/freedesktop/login1");
const QString ManagerIface = QStringLiteral("org.freedesktop.login1.Manager");
const QString SessionIface = QStringLiteral("org.freedesktop.login1.Session");
} // namespace

LogindSession::LogindSession(QObject *parent)
    : QObject(parent)
{
    auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        qWarning() << "LogindSession: no system bus; lock only over IPC";
        return;
    }

    bus.connect(Service, ManagerPath, ManagerIface, QStringLiteral("PrepareForSleep"), this,
                SLOT(onPrepareForSleep(bool)));

    // "auto" is the caller's own session or, for a process outside one (a
    // systemd user service), the user's graphical session
    auto call = QDBusMessage::createMethodCall(Service, ManagerPath, ManagerIface, QStringLiteral("GetSession"));
    call << QStringLiteral("auto");
    const QDBusReply<QDBusObjectPath> reply = bus.call(call);
    if (!reply.isValid()) {
        qWarning() << "LogindSession: no logind session:" << reply.error().message();
        return;
    }

    m_path = reply.value().path();
    bus.connect(Service, m_path, SessionIface, QStringLiteral("Lock"), this, SLOT(onLock()));
    bus.connect(Service, m_path, SessionIface, QStringLiteral("Unlock"), this, SLOT(onUnlock()));
    Q_EMIT availableChanged();
}

void LogindSession::setLockedHint(bool locked)
{
    if (locked == m_lockedHint)
        return;
    m_lockedHint = locked;
    Q_EMIT lockedHintChanged();

    if (m_path.isEmpty())
        return;
    auto call = QDBusMessage::createMethodCall(Service, m_path, SessionIface, QStringLiteral("SetLockedHint"));
    call << locked;
    QDBusConnection::systemBus().asyncCall(call);
}

void LogindSession::holdSleep()
{
    if (m_sleepLock.isValid())
        return;
    auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected())
        return;
    auto call = QDBusMessage::createMethodCall(Service, ManagerPath, ManagerIface, QStringLiteral("Inhibit"));
    call << QStringLiteral("sleep") << QStringLiteral("Criticality Shell") << QStringLiteral("Shutting the lock's doors")
         << QStringLiteral("delay");
    const QDBusReply<QDBusUnixFileDescriptor> reply = bus.call(call, QDBus::Block, 2000);
    if (!reply.isValid()) {
        qWarning() << "LogindSession: no sleep inhibitor:" << reply.error().message();
        return;
    }
    // (a copy holds its own descriptor; closing it is the release)
    m_sleepLock = reply.value();
    Q_EMIT holdingSleepChanged();
}

void LogindSession::releaseSleep()
{
    if (!m_sleepLock.isValid())
        return;
    m_sleepLock = QDBusUnixFileDescriptor();
    Q_EMIT holdingSleepChanged();
}

void LogindSession::onLock()
{
    Q_EMIT lockRequested();
}

void LogindSession::onUnlock()
{
    Q_EMIT unlockRequested();
}

void LogindSession::onPrepareForSleep(bool sleeping)
{
    Q_EMIT prepareForSleep(sleeping);
}
