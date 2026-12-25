// plugin/src/transcript.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "transcript.h"

int Transcript::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : count();
}

QVariant Transcript::field(const Row &r, int role)
{
    switch (role) {
    case RoleRole:
        return r.role;
    case BodyRole:
        return r.body;
    case TagRole:
        return r.tag;
    case OutcomeRole:
        return r.outcome;
    case RefRole:
        return r.ref;
    case AtRole:
        return r.at;
    case WhyRole:
        return r.why;
    case PicsRole:
        return r.pics;
    }
    return {};
}

QVariant Transcript::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= count())
        return {};
    return field(m_rows[size_t(index.row())], role);
}

QHash<int, QByteArray> Transcript::roleNames() const
{
    return {
        {RoleRole, "role"}, {BodyRole, "body"}, {TagRole, "tag"}, {OutcomeRole, "outcome"},
        {RefRole, "ref"},   {AtRole, "at"},     {WhyRole, "why"}, {PicsRole, "pics"},
    };
}

int Transcript::roleOf(const QString &key)
{
    static const QHash<QString, int> by = {
        {QStringLiteral("role"), RoleRole}, {QStringLiteral("body"), BodyRole},
        {QStringLiteral("tag"), TagRole},   {QStringLiteral("outcome"), OutcomeRole},
        {QStringLiteral("ref"), RefRole},   {QStringLiteral("at"), AtRole},
        {QStringLiteral("why"), WhyRole},   {QStringLiteral("pics"), PicsRole},
    };
    return by.value(key, -1);
}

QVariantMap Transcript::get(int i) const
{
    if (i < 0 || i >= count())
        return {};
    const Row &r = m_rows[size_t(i)];
    return {
        {QStringLiteral("role"), r.role}, {QStringLiteral("body"), r.body},
        {QStringLiteral("tag"), r.tag},   {QStringLiteral("outcome"), r.outcome},
        {QStringLiteral("ref"), r.ref},   {QStringLiteral("at"), r.at},
        {QStringLiteral("why"), r.why},   {QStringLiteral("pics"), r.pics},
    };
}

void Transcript::setProperty(int i, const QString &key, const QVariant &value)
{
    const int role = roleOf(key);
    if (i < 0 || i >= count() || role < 0)
        return;
    Row &r = m_rows[size_t(i)];
    if (role == AtRole) {
        const double at = value.toDouble();
        if (at == r.at)
            return;
        r.at = at;
    } else {
        QString *f = role == RoleRole      ? &r.role
                     : role == BodyRole    ? &r.body
                     : role == TagRole     ? &r.tag
                     : role == OutcomeRole ? &r.outcome
                     : role == RefRole     ? &r.ref
                     : role == WhyRole     ? &r.why
                                           : &r.pics;
        const QString s = value.toString();
        if (s == *f)
            return;
        *f = s;
    }
    const QModelIndex at = index(i);
    emit dataChanged(at, at, {role});
}

void Transcript::append(const QVariantMap &row)
{
    Row r;
    r.role = row.value(QStringLiteral("role")).toString();
    r.body = row.value(QStringLiteral("body")).toString();
    r.tag = row.value(QStringLiteral("tag")).toString();
    r.outcome = row.value(QStringLiteral("outcome")).toString();
    r.ref = row.value(QStringLiteral("ref")).toString();
    r.at = row.value(QStringLiteral("at")).toDouble();
    r.why = row.value(QStringLiteral("why")).toString();
    r.pics = row.value(QStringLiteral("pics")).toString();
    const int n = count();
    beginInsertRows({}, n, n);
    m_rows.push_back(std::move(r));
    endInsertRows();
    emit countChanged();
}

void Transcript::remove(int i, int n)
{
    if (i < 0 || n <= 0 || i >= count())
        return;
    n = qMin(n, count() - i);
    beginRemoveRows({}, i, i + n - 1);
    m_rows.erase(m_rows.begin() + i, m_rows.begin() + i + n);
    endRemoveRows();
    emit countChanged();
}

void Transcript::clear()
{
    if (m_rows.empty())
        return;
    beginResetModel();
    m_rows.clear();
    endResetModel();
    emit countChanged();
}
