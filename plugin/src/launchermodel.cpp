// plugin/src/launchermodel.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "launchermodel.h"

#include "appcatalogue.h"

#include <QSet>

namespace {

// past this many rows kept, a change of their order resets the list (a
// move each would cost more than the delegates a reset makes again)
constexpr qsizetype MOVES_AT_MOST = 64;

} // namespace

LauncherModel::LauncherModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int LauncherModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant LauncherModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size())
        return {};
    const Row &r = m_rows[index.row()];
    switch (role) {
    case KindRole:
        return r.kind;
    case KeyRole:
        return r.key;
    case EntryRole:
        return QVariant::fromValue(r.entry.data());
    case TitleRole:
        return r.fields.value(QStringLiteral("title")).toString();
    case DetailRole:
        return r.fields.value(QStringLiteral("detail")).toString();
    case IconRole:
        return r.fields.value(QStringLiteral("icon")).toString();
    case CopyRole:
        return r.fields.value(QStringLiteral("copy")).toString();
    }
    return {};
}

QHash<int, QByteArray> LauncherModel::roleNames() const
{
    return {{KindRole, "kind"}, {KeyRole, "key"}, {EntryRole, "entry"}, {TitleRole, "title"},
            {DetailRole, "detail"}, {IconRole, "icon"}, {CopyRole, "copy"}};
}

void LauncherModel::setCatalogue(AppCatalogue *catalogue)
{
    if (catalogue == m_catalogue)
        return;
    m_catalogue = catalogue;
    emit catalogueChanged();
}

int LauncherModel::hits() const
{
    int n = 0;
    for (const Row &r : m_rows)
        if (r.kind != u"web")
            n++;
    return n;
}

LauncherModel::Row LauncherModel::fromMap(const QVariantMap &m)
{
    Row r;
    r.fields = m;
    r.key = m.value(QStringLiteral("key")).toString();
    r.kind = m.value(QStringLiteral("kind")).toString();
    r.entry = m.value(QStringLiteral("entry")).value<QObject *>();
    r.fields.remove(QStringLiteral("key"));
    r.fields.remove(QStringLiteral("kind"));
    r.fields.remove(QStringLiteral("entry"));
    return r;
}

LauncherModel::Row LauncherModel::fromEntry(QObject *entry)
{
    Row r;
    r.kind = QStringLiteral("app");
    r.key = QStringLiteral("app:") + entry->property("id").toString();
    r.entry = entry;
    // (the delegate reads the entry itself, so a renamed one shows its new
    // name; these are for get())
    r.fields.insert(QStringLiteral("title"), entry->property("name"));
    const QString generic = entry->property("genericName").toString();
    r.fields.insert(QStringLiteral("detail"), generic.isEmpty() ? entry->property("comment").toString() : generic);
    return r;
}

void LauncherModel::show(const QString &text, const QVariantList &head, const QVariantList &tail, int apps)
{
    QList<Row> next;
    QSet<QString> keys;
    const auto add = [&](Row r) {
        // (a key twice would leave the rows ambiguous: the first one wins)
        if (r.key.isEmpty() || keys.contains(r.key))
            return;
        keys.insert(r.key);
        next << std::move(r);
    };
    for (const QVariant &v : head)
        add(fromMap(v.toMap()));
    if (m_catalogue)
        for (QObject *e : m_catalogue->ranked(text, apps))
            if (e)
                add(fromEntry(e));
    for (const QVariant &v : tail)
        add(fromMap(v.toMap()));
    apply(std::move(next));
}

void LauncherModel::clear()
{
    apply({});
}

void LauncherModel::apply(QList<Row> next)
{
    bool touched = false;
    QSet<QString> want;
    want.reserve(next.size());
    for (const Row &r : std::as_const(next))
        want.insert(r.key);

    // out: what the new rows have no place for, a run at a time
    for (qsizetype i = m_rows.size() - 1; i >= 0;) {
        if (want.contains(m_rows[i].key)) {
            i--;
            continue;
        }
        qsizetype j = i;
        while (j > 0 && !want.contains(m_rows[j - 1].key))
            j--;
        beginRemoveRows({}, int(j), int(i));
        m_rows.remove(j, i - j + 1);
        endRemoveRows();
        touched = true;
        i = j - 1;
    }

    QSet<QString> have;
    have.reserve(m_rows.size());
    for (const Row &r : std::as_const(m_rows))
        have.insert(r.key);

    // a long list in another order: one reset, not a move a row
    if (m_rows.size() > MOVES_AT_MOST) {
        qsizetype k = 0;
        bool inOrder = true;
        for (const Row &r : std::as_const(next)) {
            if (!have.contains(r.key))
                continue;
            if (m_rows[k++].key != r.key) {
                inOrder = false;
                break;
            }
        }
        if (!inOrder) {
            beginResetModel();
            m_rows = std::move(next);
            endResetModel();
            m_revision++;
            emit changed();
            return;
        }
    }

    for (qsizetype i = 0; i < next.size(); i++) {
        if (i < m_rows.size() && m_rows[i].key == next[i].key) {
            if (!m_rows[i].same(next[i])) {
                m_rows[i] = next[i];
                emit dataChanged(index(int(i)), index(int(i)));
                touched = true;
            }
            continue;
        }
        if (!have.contains(next[i].key)) {
            qsizetype k = i;
            while (k < next.size() && !have.contains(next[k].key))
                k++;
            beginInsertRows({}, int(i), int(k - 1));
            for (qsizetype n = i; n < k; n++)
                m_rows.insert(n, next[n]);
            endInsertRows();
            touched = true;
            i = k - 1;
            continue;
        }
        // kept, further down: brought up to here
        qsizetype j = i + 1;
        while (m_rows[j].key != next[i].key)
            j++;
        beginMoveRows({}, int(j), int(j), {}, int(i));
        m_rows.move(j, i);
        endMoveRows();
        touched = true;
        if (!m_rows[i].same(next[i])) {
            m_rows[i] = next[i];
            emit dataChanged(index(int(i)), index(int(i)));
        }
    }

    if (touched) {
        m_revision++;
        emit changed();
    }
}

QVariantMap LauncherModel::get(int row) const
{
    if (row < 0 || row >= m_rows.size())
        return {};
    const Row &r = m_rows[row];
    QVariantMap m = r.fields;
    m.insert(QStringLiteral("key"), r.key);
    m.insert(QStringLiteral("kind"), r.kind);
    m.insert(QStringLiteral("entry"), QVariant::fromValue(r.entry.data()));
    return m;
}

QVariantList LauncherModel::list() const
{
    QVariantList out;
    out.reserve(m_rows.size());
    for (int i = 0; i < m_rows.size(); i++)
        out << get(i);
    return out;
}

QString LauncherModel::keyAt(int row) const
{
    return row >= 0 && row < m_rows.size() ? m_rows[row].key : QString();
}

QString LauncherModel::kindAt(int row) const
{
    return row >= 0 && row < m_rows.size() ? m_rows[row].kind : QString();
}

int LauncherModel::indexOf(const QString &key) const
{
    for (int i = 0; i < m_rows.size(); i++)
        if (m_rows[i].key == key)
            return i;
    return -1;
}
