// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// This login session, as logind sees it. `loginctl lock-session` (and
// hypridle, and anything else that asks logind) reaches a lock screen as the
// session's Lock signal, so the shell listens for it here, along with Unlock
// and the manager's PrepareForSleep. `lockedHint` is published back to
// logind, so `loginctl show-session` and other tools see the lock.
class LogindSession : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(QString path READ path NOTIFY availableChanged)
    Q_PROPERTY(bool lockedHint READ lockedHint WRITE setLockedHint NOTIFY lockedHintChanged)

public:
    explicit LogindSession(QObject *parent = nullptr);

    bool available() const { return !m_path.isEmpty(); }
    QString path() const { return m_path; }
    bool lockedHint() const { return m_lockedHint; }
    void setLockedHint(bool locked);

Q_SIGNALS:
    void availableChanged();
    void lockedHintChanged();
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
};
