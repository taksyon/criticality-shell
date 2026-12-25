// plugin/src/journalmodel.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "journalmodel.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>

#include <algorithm>

namespace {

// a message longer than this is cut (a dump of a whole file into the
// journal is not for reading in a row)
constexpr int MostChars = 4000;

QString field(const QJsonObject &o, const char *key)
{
    const QJsonValue v = o.value(QLatin1String(key));
    if (v.isString())
        return v.toString();
    // journalctl gives a field that is not valid UTF-8 as an array of its
    // bytes
    if (v.isArray()) {
        QByteArray bytes;
        for (const QJsonValue b : v.toArray())
            bytes.append(char(b.toInt() & 0xff));
        return QString::fromUtf8(bytes);
    }
    return {};
}

} // namespace

JournalModel::JournalModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int JournalModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant JournalModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= int(m_rows.size()))
        return {};
    const Entry &e = bySeq(m_rows[size_t(index.row())]);
    switch (role) {
    case TimeRole:
        return e.usec > 0 ? QDateTime::fromMSecsSinceEpoch(e.usec / 1000).toString(QStringLiteral("HH:mm:ss")) : QString();
    case DateRole:
        return e.usec > 0 ? QDateTime::fromMSecsSinceEpoch(e.usec / 1000).toString(QStringLiteral("yyyy-MM-dd")) : QString();
    case UnitRole:
        return e.unit;
    case PriorityRole:
        return e.priority;
    case Qt::DisplayRole:
    case MessageRole:
        return e.message;
    case PidRole:
        return e.pid;
    case HostRole:
        return e.host;
    case SeqRole:
        return double(e.seq);
    }
    return {};
}

QHash<int, QByteArray> JournalModel::roleNames() const
{
    return {
        {TimeRole, "time"},
        {DateRole, "date"},
        {UnitRole, "unit"},
        {PriorityRole, "priority"},
        {MessageRole, "message"},
        {PidRole, "pid"},
        {HostRole, "host"},
        {SeqRole, "seq"},
    };
}

void JournalModel::setCapacity(int n)
{
    n = std::max(1, n);
    if (n == m_capacity)
        return;
    m_capacity = n;
    trim();
    while (int(m_held.size()) > m_capacity) {
        m_held.pop_front();
        ++m_dropped;
    }
    Q_EMIT capacityChanged();
    Q_EMIT countChanged();
}

void JournalModel::setUnit(const QString &u)
{
    if (u == m_unit)
        return;
    m_unit = u;
    rebuild();
    Q_EMIT filterChanged();
}

void JournalModel::setPriority(int p)
{
    p = std::clamp(p, 0, 7);
    if (p == m_priority)
        return;
    m_priority = p;
    rebuild();
    Q_EMIT filterChanged();
}

void JournalModel::setText(const QString &t)
{
    if (t == m_text)
        return;
    m_text = t;
    rebuild();
    Q_EMIT filterChanged();
}

void JournalModel::setPaused(bool p)
{
    if (p == m_paused)
        return;
    m_paused = p;
    if (!p && !m_held.empty()) {
        // what waited goes in all at once
        beginResetModel();
        // (numbered as they go in, so the buffer's numbers run on
        // without a gap where held lines were dropped)
        for (Entry &e : m_held) {
            e.seq = m_next++;
            m_all.push_back(std::move(e));
        }
        m_held.clear();
        while (int(m_all.size()) > m_capacity) {
            m_all.pop_front();
            ++m_dropped;
        }
        m_rows.clear();
        for (const Entry &e : m_all)
            if (passes(e))
                m_rows.push_back(e.seq);
        endResetModel();
        Q_EMIT countChanged();
    }
    Q_EMIT pausedChanged();
}

bool JournalModel::passes(const Entry &e) const
{
    if (e.priority > m_priority)
        return false;
    if (!m_unit.isEmpty() && e.unit != m_unit)
        return false;
    if (!m_text.isEmpty() && !e.message.contains(m_text, Qt::CaseInsensitive) && !e.unit.contains(m_text, Qt::CaseInsensitive))
        return false;
    return true;
}

void JournalModel::rebuild()
{
    beginResetModel();
    m_rows.clear();
    for (const Entry &e : m_all)
        if (passes(e))
            m_rows.push_back(e.seq);
    endResetModel();
    Q_EMIT countChanged();
}

void JournalModel::trim()
{
    while (int(m_all.size()) > m_capacity) {
        if (!m_rows.empty() && m_rows.front() == m_all.front().seq) {
            beginRemoveRows(QModelIndex(), 0, 0);
            m_rows.pop_front();
            m_all.pop_front();
            endRemoveRows();
        } else {
            m_all.pop_front();
        }
        ++m_dropped;
    }
}

void JournalModel::take(Entry &&e)
{
    if (!m_unitSeen.contains(e.unit)) {
        m_unitSeen.insert(e.unit, 1);
        auto at = std::lower_bound(m_unitList.begin(), m_unitList.end(), e.unit);
        m_unitList.insert(at, e.unit);
        Q_EMIT unitsChanged();
    }
    if (m_paused) {
        m_held.push_back(std::move(e));
        while (int(m_held.size()) > m_capacity) {
            m_held.pop_front();
            ++m_dropped;
        }
        return;
    }
    const bool shown = passes(e);
    e.seq = m_next++;
    m_all.push_back(std::move(e));
    if (shown) {
        const int row = int(m_rows.size());
        beginInsertRows(QModelIndex(), row, row);
        m_rows.push_back(m_all.back().seq);
        endInsertRows();
    }
    trim();
}

void JournalModel::feed(const QString &line)
{
    ++m_received;
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(line.toUtf8(), &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        ++m_unreadable;
        Q_EMIT countChanged();
        return;
    }
    const QJsonObject o = doc.object();
    Entry e;
    e.usec = field(o, "__REALTIME_TIMESTAMP").toLongLong();
    bool ok = false;
    const int p = field(o, "PRIORITY").toInt(&ok);
    e.priority = ok ? std::clamp(p, 0, 7) : 6;
    // the unit a line is from as you would name it: a user unit before
    // the user@ service holding it, the kernel as such, a program run in a
    // session scope by its own name
    QString unit = field(o, "_SYSTEMD_USER_UNIT");
    if (unit.isEmpty() && field(o, "_TRANSPORT") == QLatin1String("kernel"))
        unit = QStringLiteral("kernel");
    if (unit.isEmpty()) {
        unit = field(o, "_SYSTEMD_UNIT");
        const QString ident = field(o, "SYSLOG_IDENTIFIER");
        if ((unit.isEmpty() || unit.endsWith(QLatin1String(".scope"))) && !ident.isEmpty())
            unit = ident;
    }
    if (unit.isEmpty())
        unit = field(o, "_COMM");
    e.unit = plain(unit).simplified();
    if (e.unit.size() > 80)
        e.unit.truncate(80);
    e.message = plain(field(o, "MESSAGE"));
    e.pid = plain(field(o, "_PID")).simplified();
    e.host = plain(field(o, "_HOSTNAME")).simplified();
    const QString cursor = field(o, "__CURSOR");
    if (!cursor.isEmpty())
        m_cursor = cursor;
    take(std::move(e));
    Q_EMIT countChanged();
}

void JournalModel::clear()
{
    beginResetModel();
    m_all.clear();
    m_held.clear();
    m_rows.clear();
    endResetModel();
    m_received = 0;
    m_dropped = 0;
    m_unreadable = 0;
    m_cursor.clear();
    m_unitSeen.clear();
    m_unitList.clear();
    Q_EMIT unitsChanged();
    Q_EMIT countChanged();
}

QString JournalModel::lineAt(int row) const
{
    if (row < 0 || row >= int(m_rows.size()))
        return {};
    const Entry &e = bySeq(m_rows[size_t(row)]);
    const QString when = e.usec > 0 ? QDateTime::fromMSecsSinceEpoch(e.usec / 1000).toString(QStringLiteral("yyyy-MM-dd HH:mm:ss")) : QString();
    return when + QLatin1Char(' ') + e.unit + (e.pid.isEmpty() ? QString() : QLatin1Char('[') + e.pid + QLatin1Char(']')) + QStringLiteral(": ") + e.message;
}

QString JournalModel::plain(const QString &s)
{
    // terminal escapes: CSI and OSC sequences, then any other ESC pair
    static const QRegularExpression escapes(QStringLiteral("\\x1b(?:\\[[0-?]*[ -/]*[@-~]|\\][^\\x07\\x1b]*(?:\\x07|\\x1b\\\\)?|.)?"));
    QString t = s;
    t.remove(escapes);
    QString out;
    out.reserve(std::min<qsizetype>(t.size(), MostChars + 1));
    for (const QChar c : t) {
        const char16_t u = c.unicode();
        if (u == '\t') {
            out.append(QStringLiteral("    "));
            continue;
        }
        if (u == '\n') {
            out.append(c);
            continue;
        }
        // other controls (C0, DEL, C1), and the marks that reorder text
        // as it is drawn
        if (u < 0x20 || (u >= 0x7f && u <= 0x9f) || (u >= 0x202a && u <= 0x202e) || (u >= 0x2066 && u <= 0x2069) || u == 0x200e || u == 0x200f)
            continue;
        out.append(c);
        if (out.size() >= MostChars) {
            out.append(QChar(0x2026));
            break;
        }
    }
    while (!out.isEmpty() && out.back().isSpace())
        out.chop(1);
    return out;
}
