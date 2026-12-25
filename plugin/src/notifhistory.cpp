// plugin/src/notifhistory.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "notifhistory.h"

#include <QMetaMethod>
#include <QMetaProperty>

namespace {

// the entry's properties counted here, each watched by its change signal
constexpr const char *Watched[] = {"read", "critical", "popup"};

} // namespace

NotifHistory::NotifHistory(QObject *parent)
    : QAbstractListModel(parent)
{
}

int NotifHistory::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant NotifHistory::data(const QModelIndex &index, int role) const
{
    if (role != EntryRole || !index.isValid() || index.row() >= m_rows.size())
        return {};
    return QVariant::fromValue(m_rows.at(index.row()));
}

QHash<int, QByteArray> NotifHistory::roleNames() const
{
    // (one role: a delegate's `modelData` is the entry)
    return {{EntryRole, "entry"}};
}

void NotifHistory::setLimit(int n)
{
    n = qMax(1, n);
    if (n == m_limit)
        return;
    m_limit = n;
    emit limitChanged();
}

void NotifHistory::setPopupLimit(int n)
{
    n = qMax(1, n);
    if (n == m_popupLimit)
        return;
    m_popupLimit = n;
    emit popupLimitChanged();
    refreshPopups();
}

NotifHistory::Flags NotifHistory::flagsOf(const QObject *entry)
{
    Flags f;
    f.read = entry->property("read").toBool();
    f.critical = entry->property("critical").toBool();
    f.popup = entry->property("popup").toBool();
    return f;
}

void NotifHistory::tally(const Flags &f, int sign)
{
    if (!f.read) {
        m_unread += sign;
        if (f.critical)
            m_alarm += sign;
    }
}

void NotifHistory::announce(int unread, int alarm)
{
    if (unread != m_unread)
        emit unreadChanged();
    if ((alarm > 0) != (m_alarm > 0))
        emit alarmChanged();
}

void NotifHistory::watch(QObject *entry)
{
    const QMetaObject *mo = entry->metaObject();
    const QMetaMethod slot = metaObject()->method(metaObject()->indexOfSlot("entryChanged()"));
    for (const char *name : Watched) {
        const int i = mo->indexOfProperty(name);
        if (i >= 0 && mo->property(i).hasNotifySignal())
            connect(entry, mo->property(i).notifySignal(), this, slot);
    }
    // (an entry destroyed while still on record leaves it, rather than
    // a row pointing at nothing)
    connect(entry, &QObject::destroyed, this, [this, entry] { forget(entry); });
}

QList<QObject *> NotifHistory::prepend(QObject *entry)
{
    QList<QObject *> gone;
    if (!entry || m_flags.contains(entry))
        return gone;
    const int unread = m_unread;
    const int alarm = m_alarm;
    beginInsertRows({}, 0, 0);
    m_rows.prepend(entry);
    const Flags f = flagsOf(entry);
    m_flags.insert(entry, f);
    tally(f, 1);
    endInsertRows();
    watch(entry);
    if (m_rows.size() > m_limit) {
        const int from = m_limit;
        const int to = int(m_rows.size()) - 1;
        beginRemoveRows({}, from, to);
        for (int i = from; i <= to; ++i) {
            QObject *old = m_rows.at(i);
            disconnect(old, nullptr, this, nullptr);
            tally(m_flags.take(old), -1);
            gone.append(old);
        }
        m_rows.remove(from, to - from + 1);
        endRemoveRows();
    }
    emit countChanged();
    emit valuesChanged();
    announce(unread, alarm);
    refreshPopups();
    return gone;
}

bool NotifHistory::remove(QObject *entry)
{
    const int row = int(m_rows.indexOf(entry));
    if (!entry || row < 0)
        return false;
    disconnect(entry, nullptr, this, nullptr);
    forget(entry);
    return true;
}

void NotifHistory::forget(QObject *entry)
{
    const int row = int(m_rows.indexOf(entry));
    if (row < 0)
        return;
    const int unread = m_unread;
    const int alarm = m_alarm;
    beginRemoveRows({}, row, row);
    m_rows.removeAt(row);
    tally(m_flags.take(entry), -1);
    endRemoveRows();
    emit countChanged();
    emit valuesChanged();
    announce(unread, alarm);
    refreshPopups();
}

QList<QObject *> NotifHistory::clear()
{
    const QList<QObject *> all = m_rows;
    if (all.isEmpty())
        return all;
    const int unread = m_unread;
    const int alarm = m_alarm;
    // (rows removed, not a reset: the cards in view slide away as one does)
    beginRemoveRows({}, 0, int(all.size()) - 1);
    for (QObject *e : all)
        disconnect(e, nullptr, this, nullptr);
    m_rows.clear();
    m_flags.clear();
    m_unread = 0;
    m_alarm = 0;
    endRemoveRows();
    emit countChanged();
    emit valuesChanged();
    announce(unread, alarm);
    refreshPopups();
    return all;
}

QObject *NotifHistory::get(int row) const
{
    return row >= 0 && row < m_rows.size() ? m_rows.at(row) : nullptr;
}

void NotifHistory::markAllRead()
{
    const int unread = m_unread;
    const int alarm = m_alarm;
    // (the counts are said once at the end, not once an entry)
    m_batch = true;
    for (QObject *e : std::as_const(m_rows))
        if (!m_flags.value(e).read)
            e->setProperty("read", true);
    m_batch = false;
    announce(unread, alarm);
    refreshPopups();
}

void NotifHistory::endPopups(bool keepCritical)
{
    const int unread = m_unread;
    const int alarm = m_alarm;
    m_batch = true;
    for (QObject *e : std::as_const(m_rows)) {
        const Flags f = m_flags.value(e);
        if (f.popup && !(keepCritical && f.critical))
            e->setProperty("popup", false);
    }
    m_batch = false;
    announce(unread, alarm);
    refreshPopups();
}

void NotifHistory::entryChanged()
{
    QObject *entry = sender();
    auto it = m_flags.find(entry);
    if (it == m_flags.end())
        return;
    const Flags now = flagsOf(entry);
    const bool popupMoved = now.popup != it->popup;
    const int unread = m_unread;
    const int alarm = m_alarm;
    tally(*it, -1);
    tally(now, 1);
    *it = now;
    if (m_batch)
        return;
    announce(unread, alarm);
    if (popupMoved)
        refreshPopups();
}

void NotifHistory::refreshPopups()
{
    QList<QObject *> next;
    for (QObject *e : std::as_const(m_rows)) {
        if (next.size() >= m_popupLimit)
            break;
        if (m_flags.value(e).popup)
            next.append(e);
    }
    if (next == m_popups)
        return;
    m_popups = next;
    emit popupsChanged();
}
