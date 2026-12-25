// plugin/src/workorderrows.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "workorderrows.h"

#include <QHash>
#include <QMetaObject>
#include <QRegularExpression>
#include <QSet>

#include <algorithm>

namespace {

// the fewest characters of an id's start that name it (ShiftLog.idStart)
constexpr int IdStart = 4;

QString about(const QString &title)
{
    const qsizetype at = title.indexOf(QLatin1Char(':'));
    return at > 0 ? title.left(at).trimmed() : QString();
}

} // namespace

WorkOrderRows::WorkOrderRows(QObject *parent)
    : QAbstractListModel(parent)
{
}

int WorkOrderRows::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant WorkOrderRows::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_rows.size())
        return {};
    const Row &r = m_rows.at(index.row());
    switch (role) {
    case HeadRole:
        return r.head;
    case GroupRole:
        return r.group;
    case NameRole:
        return r.name;
    case SizeRole:
        return r.size;
    case HangingRole:
        return r.hanging;
    case ShutRole:
        return r.shut;
    case FirstRole:
        return r.first;
    case OrdersRole:
        return r.orders;
    default:
        return {};
    }
}

QHash<int, QByteArray> WorkOrderRows::roleNames() const
{
    return {
        {HeadRole, "head"},
        {GroupRole, "group"},
        {NameRole, "name"},
        {SizeRole, "size"},
        {HangingRole, "hanging"},
        {ShutRole, "shut"},
        {FirstRole, "first"},
        {OrdersRole, "orders"},
    };
}

void WorkOrderRows::componentComplete()
{
    m_complete = true;
    parse();
    m_dirty = true;
    settle();
}

// ---- the properties: each change makes the rows again, once, a moment
// later (several set together are one change) ----

void WorkOrderRows::setOrders(const QVariantList &orders)
{
    m_source = orders;
    if (m_complete)
        parse();
    emit ordersChanged();
    later();
}

void WorkOrderRows::setPriorities(const QVariantList &priorities)
{
    if (priorities == m_priorities)
        return;
    m_priorities = priorities;
    if (m_complete)
        parse();
    emit prioritiesChanged();
    later();
}

void WorkOrderRows::setWords(const QString &words)
{
    if (words == m_words)
        return;
    m_words = words;
    emit wordsChanged();
    later();
}

void WorkOrderRows::setView(const QString &view)
{
    if (view == m_view)
        return;
    m_view = view;
    emit viewChanged();
    later();
}

void WorkOrderRows::setGrouped(bool grouped)
{
    if (grouped == m_grouped)
        return;
    m_grouped = grouped;
    emit groupedChanged();
    later();
}

void WorkOrderRows::setColumns(int columns)
{
    columns = std::max(1, columns);
    if (columns == m_columns)
        return;
    m_columns = columns;
    emit columnsChanged();
    later();
}

void WorkOrderRows::setGroups(const QStringList &groups)
{
    if (groups == m_groups)
        return;
    m_groups = groups;
    emit groupsChanged();
    later();
}

void WorkOrderRows::setFolded(const QVariantMap &folded)
{
    if (folded == m_folded)
        return;
    m_folded = folded;
    emit foldedChanged();
    later();
}

void WorkOrderRows::later()
{
    m_dirty = true;
    if (!m_complete || m_posted)
        return;
    m_posted = true;
    QMetaObject::invokeMethod(this, [this] {
        m_posted = false;
        settle();
    }, Qt::QueuedConnection);
}

void WorkOrderRows::settle()
{
    if (!m_complete || !m_dirty)
        return;
    m_dirty = false;
    int found = 0;
    QList<Row> rows = make(&found);
    const bool foundMoved = found != m_found;
    m_found = found;
    apply(std::move(rows));
    if (foundMoved)
        emit foundChanged();
}

// ---- the orders, sorted ----

void WorkOrderRows::parse()
{
    QHash<QString, int> rank;
    for (int i = 0; i < m_priorities.size(); ++i)
        rank.insert(m_priorities.at(i).toMap().value(QStringLiteral("key")).toString(), i);
    m_orders.clear();
    m_orders.reserve(m_source.size());
    for (const QVariant &v : std::as_const(m_source)) {
        Order o;
        o.map = v.toMap();
        o.id = o.map.value(QStringLiteral("id")).toString();
        o.idLower = o.id.toLower();
        const QString title = o.map.value(QStringLiteral("title")).toString();
        o.hay = (title + QLatin1Char('\n') + o.map.value(QStringLiteral("description")).toString()).toLower();
        o.about = about(title).toLower();
        o.priority = o.map.value(QStringLiteral("priority")).toString();
        o.rank = rank.value(o.priority, -1);
        o.open = o.map.value(QStringLiteral("open")).toBool();
        o.created = o.map.value(QStringLiteral("created")).toDouble();
        o.closed = o.map.value(QStringLiteral("closed")).toDouble();
        m_orders.append(std::move(o));
    }
    std::stable_sort(m_orders.begin(), m_orders.end(), [](const Order &a, const Order &b) {
        if (a.open != b.open)
            return a.open;
        if (a.open)
            return a.rank != b.rank ? a.rank > b.rank : a.created > b.created;
        return a.closed > b.closed;
    });
}

// the orders the words keep, by place in m_orders (in its order)
QList<int> WorkOrderRows::kept() const
{
    static const QRegularExpression space(QStringLiteral("\\s+"));
    const QStringList want = m_words.toLower().split(space, Qt::SkipEmptyParts);
    QList<int> out;
    out.reserve(m_orders.size());
    for (int i = 0; i < m_orders.size(); ++i) {
        const Order &o = m_orders.at(i);
        const bool all = std::all_of(want.begin(), want.end(), [&o](const QString &w) {
            return o.hay.contains(w) || w == o.idLower || (w.size() >= IdStart && o.idLower.startsWith(w));
        });
        if (all)
            out.append(i);
    }
    return out;
}

QList<WorkOrderRows::Group> WorkOrderRows::overviewGroups(const QList<int> &kept) const
{
    // (a name as it may be typed in the settings: "Panels:" is "panels",
    // and one written twice is one group)
    static const QRegularExpression colon(QStringLiteral(":\\s*$"));
    QStringList names;
    for (const QString &g : m_groups) {
        const QString n = QString(g).remove(colon).trimmed().toLower();
        if (!n.isEmpty() && !names.contains(n))
            names.append(n);
    }
    if (names.isEmpty()) {
        QSet<QString> seen;
        for (int i : kept) {
            const QString &a = m_orders.at(i).about;
            if (!a.isEmpty() && !seen.contains(a)) {
                seen.insert(a);
                names.append(a);
            }
        }
        std::sort(names.begin(), names.end());
    }
    QList<Group> out;
    QSet<QString> taken;
    for (const QString &n : std::as_const(names)) {
        if (n == QLatin1String("other"))
            continue;
        Group g;
        g.name = n.toUpper();
        g.key = g.name;
        for (int i : kept)
            if (m_orders.at(i).about == n)
                g.members.append(i);
        taken.insert(g.name.toLower());
        out.append(g);
    }
    Group other;
    other.name = QStringLiteral("OTHER");
    other.key = other.name;
    for (int i : kept)
        if (!taken.contains(m_orders.at(i).about))
            other.members.append(i);
    out.append(other);
    out.erase(std::remove_if(out.begin(), out.end(), [](const Group &g) { return g.members.isEmpty(); }), out.end());
    return out;
}

QList<WorkOrderRows::Row> WorkOrderRows::make(int *found) const
{
    const QList<int> keep = kept();
    const bool overview = m_view == QLatin1String("overview");
    QList<Group> groups;
    if (overview)
        groups = overviewGroups(keep);
    else if (m_grouped) {
        for (qsizetype p = m_priorities.size() - 1; p >= 0; --p) {
            const QVariantMap pm = m_priorities.at(p).toMap();
            Group g;
            g.key = pm.value(QStringLiteral("key")).toString();
            g.name = pm.value(QStringLiteral("name")).toString();
            for (int i : keep)
                if (m_orders.at(i).priority == g.key)
                    g.members.append(i);
            groups.append(g);
        }
    } else {
        Group g;
        g.members = keep;
        groups.append(g);
    }

    const QString prefix = overview ? QStringLiteral("o:") : QStringLiteral("t:");
    const bool heads = overview || m_grouped;
    QList<Row> rows;
    for (const Group &g : std::as_const(groups)) {
        int hanging = 0;
        for (int i : g.members)
            hanging += m_orders.at(i).open ? 1 : 0;
        const bool shut = overview && m_folded.value(g.name).toBool();
        if (heads) {
            Row h;
            h.key = prefix + QStringLiteral("h:") + g.key;
            h.head = true;
            h.group = g.key;
            h.name = g.name;
            h.size = int(g.members.size());
            h.hanging = hanging;
            h.shut = shut;
            rows.append(h);
        }
        if (shut)
            continue;
        for (qsizetype from = 0, n = 0; from < g.members.size(); from += m_columns, ++n) {
            Row r;
            r.key = prefix + QStringLiteral("c:") + g.key + QLatin1Char(':') + QString::number(n);
            r.group = g.key;
            r.name = g.name;
            r.size = int(g.members.size());
            r.hanging = hanging;
            r.first = n == 0;
            for (qsizetype k = from; k < std::min(from + m_columns, g.members.size()); ++k) {
                const Order &o = m_orders.at(g.members.at(k));
                r.orders.append(o.map);
                r.ids.append(o.id);
            }
            rows.append(r);
        }
    }

    *found = int(keep.size());
    return rows;
}

// The new rows set against the old, in one walk: a row whose key is
// still there is changed in place (only if what it holds changed), the
// old rows passed over are taken out, and the new ones put in, a run at a
// time. Keys keep their order between makes (the groups do, and a group's
// rows are numbered), so this is a short list of changes.
void WorkOrderRows::apply(QList<Row> next)
{
    const int wasCount = int(m_rows.size());
    QHash<QString, int> at;
    for (int i = 0; i < m_rows.size(); ++i)
        at.insert(m_rows.at(i).key, i);
    bool shared = false;
    for (const Row &r : std::as_const(next))
        if (at.contains(r.key)) {
            shared = true;
            break;
        }
    if (!shared) {
        if (!m_rows.isEmpty() || !next.isEmpty()) {
            beginResetModel();
            m_rows = std::move(next);
            endResetModel();
        }
    } else {
        int cur = 0;
        for (int i = 0; i < next.size();) {
            int j = -1;
            for (int k = cur; k < m_rows.size(); ++k)
                if (m_rows.at(k).key == next.at(i).key) {
                    j = k;
                    break;
                }
            if (j < 0) {
                // a run of new rows, none of which is among the old ones left
                int end = i + 1;
                while (end < next.size()) {
                    bool old = false;
                    for (int k = cur; k < m_rows.size() && !old; ++k)
                        old = m_rows.at(k).key == next.at(end).key;
                    if (old)
                        break;
                    ++end;
                }
                beginInsertRows(QModelIndex(), cur, cur + (end - i) - 1);
                for (int k = i; k < end; ++k)
                    m_rows.insert(cur + (k - i), next.at(k));
                endInsertRows();
                cur += end - i;
                i = end;
                continue;
            }
            if (j > cur) {
                beginRemoveRows(QModelIndex(), cur, j - 1);
                m_rows.erase(m_rows.begin() + cur, m_rows.begin() + j);
                endRemoveRows();
            }
            if (!m_rows.at(cur).same(next.at(i))) {
                m_rows[cur] = next.at(i);
                const QModelIndex ix = index(cur);
                emit dataChanged(ix, ix);
            }
            ++cur;
            ++i;
        }
        if (cur < m_rows.size()) {
            beginRemoveRows(QModelIndex(), cur, int(m_rows.size()) - 1);
            m_rows.erase(m_rows.begin() + cur, m_rows.end());
            endRemoveRows();
        }
    }
    if (m_rows.size() != wasCount)
        emit countChanged();
}

// ---- asked from QML: the rows made first if a change is waiting ----

int WorkOrderRows::rowOf(const QString &id)
{
    settle();
    for (int i = 0; i < m_rows.size(); ++i)
        if (!m_rows.at(i).head && m_rows.at(i).ids.contains(id))
            return i;
    return -1;
}

QVariantList WorkOrderRows::shown()
{
    settle();
    QVariantList out;
    for (int i : kept())
        out.append(m_orders.at(i).map);
    return out;
}

QVariantList WorkOrderRows::overview()
{
    settle();
    QVariantList out;
    for (const Group &g : overviewGroups(kept())) {
        QVariantList orders;
        for (int i : g.members)
            orders.append(m_orders.at(i).map);
        out.append(QVariantMap{{QStringLiteral("name"), g.name}, {QStringLiteral("orders"), orders}});
    }
    return out;
}
