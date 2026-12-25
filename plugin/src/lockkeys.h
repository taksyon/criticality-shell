// plugin/src/lockkeys.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QList>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

// Caps Lock and Num Lock state, read from the keyboard LEDs in sysfs.
// (The Criticality SDDM theme's Criticality.Input module has a copy.)
// SDDM's keyboard model only tracks them under X11 (its Wayland backend is
// a stub), but the compositor still drives every keyboard's lock LEDs, and
// /sys/class/leds/<input>::capslock|numlock/brightness is world-readable.
// A lock counts as on if any keyboard shows it. `available` is false when
// no keyboard has lock LEDs; fall back to SDDM's values then.
class LockKeys : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool capsLock READ capsLock NOTIFY changed)
    Q_PROPERTY(bool numLock READ numLock NOTIFY changed)
    // polled only while true (whoever shows the lamps can see them); on
    // turning true it reads at once, so a lamp is right the moment it shows
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)
    // where to look; only worth changing for tests
    Q_PROPERTY(QString ledsPath READ ledsPath WRITE setLedsPath NOTIFY ledsPathChanged)

public:
    explicit LockKeys(QObject *parent = nullptr);
    ~LockKeys() override;

    bool available() const { return !m_caps.isEmpty() || !m_num.isEmpty(); }
    bool capsLock() const { return m_capsOn; }
    bool numLock() const { return m_numOn; }
    QString ledsPath() const { return m_path; }
    void setLedsPath(const QString &path);
    bool running() const { return m_timer.isActive(); }
    void setRunning(bool running);

Q_SIGNALS:
    void changed();
    void ledsPathChanged();
    void runningChanged();

private:
    void rescan();
    void poll();

    QString m_path = QStringLiteral("/sys/class/leds");
    QStringList m_caps;
    QStringList m_num;
    // their brightness files, held open
    QList<int> m_capsFds;
    QList<int> m_numFds;
    bool m_capsOn = false;
    bool m_numOn = false;
    int m_sinceScan = 0;
    QTimer m_timer;
};
