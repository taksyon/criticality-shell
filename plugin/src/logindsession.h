// plugin/src/logindsession.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QDBusUnixFileDescriptor>
#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// This login session, as logind sees it. `loginctl lock-session` (and
// hypridle, and anything else that asks logind) reaches a lock screen as the
// session's Lock signal, so the shell listens for it here, along with Unlock
// and the manager's PrepareForSleep. `lockedHint` is published back to
// logind, so `loginctl show-session` and other tools see the lock.
//
// holdSleep() takes a delay inhibitor: logind then waits (up to its
// InhibitDelayMaxSec, 5 s by default) after PrepareForSleep(true) until
// releaseSleep() lets go, which is how the lock gets its doors shut and on
// the screen before the machine stops drawing.
class LogindSession : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(QString path READ path NOTIFY availableChanged)
    Q_PROPERTY(bool lockedHint READ lockedHint WRITE setLockedHint NOTIFY lockedHintChanged)
    Q_PROPERTY(bool holdingSleep READ holdingSleep NOTIFY holdingSleepChanged)

public:
    explicit LogindSession(QObject *parent = nullptr);

    bool available() const { return !m_path.isEmpty(); }
    QString path() const { return m_path; }
    bool lockedHint() const { return m_lockedHint; }
    void setLockedHint(bool locked);
    bool holdingSleep() const { return m_sleepLock.isValid(); }

    Q_INVOKABLE void holdSleep();
    Q_INVOKABLE void releaseSleep();

Q_SIGNALS:
    void availableChanged();
    void lockedHintChanged();
    void holdingSleepChanged();
    void lockRequested();
    void unlockRequested();
    // true just before the machine sleeps, false once it has woken
    void prepareForSleep(bool sleeping);

private Q_SLOTS:
    void onLock();
    void onUnlock();
    void onPrepareForSleep(bool sleeping);

private:
    QString m_path;
    bool m_lockedHint = false;
    QDBusUnixFileDescriptor m_sleepLock;
};
