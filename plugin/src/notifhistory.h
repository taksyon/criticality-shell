// plugin/src/notifhistory.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QList>
#include <QObject>
#include <QtQml/qqmlregistration.h>

// The event log's record: the notifications on record as the QML objects
// services/Notifs.qml makes for them, newest first, kept to `limit`. The
// log's ListView takes its rows from here, so one notification more is one
// row inserted, not the whole list handed over again. What the bar and
// the popups need (how many wait unread, whether a critical one does, the
// first few popping up) is counted here as each entry's `read`, `critical`
// and `popup` change, so marking 500 read is 500 small steps, not 500
// passes over the list.
class NotifHistory : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    // entries kept at most: prepend() lets the oldest go past it
    Q_PROPERTY(int limit READ limit WRITE setLimit NOTIFY limitChanged)
    // entries popping up that `popups` holds at most
    Q_PROPERTY(int popupLimit READ popupLimit WRITE setPopupLimit NOTIFY popupLimitChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    // entries not read yet
    Q_PROPERTY(int unread READ unread NOTIFY unreadChanged)
    // an unread critical one is on record
    Q_PROPERTY(bool alarm READ alarm NOTIFY alarmChanged)
    // every entry, newest first, as a list (for scripts: views take the rows)
    Q_PROPERTY(QList<QObject *> values READ values NOTIFY valuesChanged)
    // the newest entries popping up, popupLimit at most
    Q_PROPERTY(QList<QObject *> popups READ popups NOTIFY popupsChanged)

public:
    enum Roles {
        EntryRole = Qt::UserRole + 1,
    };
    Q_ENUM(Roles)

    explicit NotifHistory(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int limit() const { return m_limit; }
    void setLimit(int n);
    int popupLimit() const { return m_popupLimit; }
    void setPopupLimit(int n);
    int count() const { return int(m_rows.size()); }
    int unread() const { return m_unread; }
    bool alarm() const { return m_alarm > 0; }
    QList<QObject *> values() const { return m_rows; }
    QList<QObject *> popups() const { return m_popups; }

    // puts an entry on top; gives back the ones that fell off the end
    // (the caller lets their notifications go and destroys them)
    Q_INVOKABLE QList<QObject *> prepend(QObject *entry);
    // takes one off the record: false if it was not on it
    Q_INVOKABLE bool remove(QObject *entry);
    // takes every entry off; gives them back
    Q_INVOKABLE QList<QObject *> clear();
    Q_INVOKABLE QObject *get(int row) const;
    Q_INVOKABLE int indexOf(QObject *entry) const { return int(m_rows.indexOf(entry)); }
    // the newest n entries
    Q_INVOKABLE QList<QObject *> head(int n) const { return m_rows.mid(0, qMax(0, n)); }
    // every entry read
    Q_INVOKABLE void markAllRead();
    // no entry pops up any more, or none but the critical ones
    Q_INVOKABLE void endPopups(bool keepCritical);

signals:
    void limitChanged();
    void popupLimitChanged();
    void countChanged();
    void unreadChanged();
    void alarmChanged();
    void valuesChanged();
    void popupsChanged();

private slots:
    // one of an entry's read, critical or popup changed
    void entryChanged();

private:
    struct Flags {
        bool read = false;
        bool critical = false;
        bool popup = false;
    };

    static Flags flagsOf(const QObject *entry);
    void watch(QObject *entry);
    void tally(const Flags &f, int sign);
    void forget(QObject *entry);
    void refreshPopups();
    void announce(int unread, int alarm);

    QList<QObject *> m_rows;
    QHash<QObject *, Flags> m_flags;
    QList<QObject *> m_popups;
    int m_limit = 100;
    int m_popupLimit = 4;
    int m_unread = 0;
    // unread critical entries
    int m_alarm = 0;
    // setting a property on every entry: counted, said once at the end
    bool m_batch = false;
};
