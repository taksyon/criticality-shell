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
    m_unitsSoon.setSingleShot(true);
    m_unitsSoon.setInterval(0);
    connect(&m_unitsSoon, &QTimer::timeout, this, &JournalModel::unitsChanged);
}

void JournalModel::count(const QString &unit, int by)
{
    auto it = m_unitLines.find(unit);
    if (it == m_unitLines.end()) {
        if (by <= 0)
            return;
        m_unitLines.insert(unit, by);
    } else {
        *it += by;
        // a line more or less of a unit already there changes nothing
        // listed, unless there are more units than room, when the ones
        // with the most lines may now be others
        if (*it > 0 && m_unitLines.size() <= UnitCap)
            return;
        if (*it <= 0)
            m_unitLines.erase(it);
    }
    m_unitsStale = true;
    m_unitsSoon.start();
}

QStringList JournalModel::units() const
{
    if (!m_unitsStale)
        return m_unitList;
    m_unitsStale = false;
    std::vector<std::pair<int, QString>> all;
    all.reserve(size_t(m_unitLines.size()));
    for (auto it = m_unitLines.cbegin(); it != m_unitLines.cend(); ++it)
        if (it.key() != m_unit)
            all.emplace_back(it.value(), it.key());
    const size_t room = size_t(UnitCap - (m_unit.isEmpty() ? 0 : 1));
    if (all.size() > room) {
        // the most lines first, and by name among the same count, so the
        // list does not change between two asks with the same lines
        std::nth_element(all.begin(), all.begin() + qsizetype(room), all.end(),
                         [](const auto &a, const auto &b) { return a.first != b.first ? a.first > b.first : a.second < b.second; });
        all.resize(room);
    }
    m_unitList.clear();
    m_unitList.reserve(qsizetype(all.size()) + 1);
    for (auto &u : all)
        m_unitList.append(std::move(u.second));
    if (!m_unit.isEmpty())
        m_unitList.append(m_unit);
    std::sort(m_unitList.begin(), m_unitList.end());
    return m_unitList;
}

// the oldest line of the buffer goes
void JournalModel::dropFront()
{
    count(m_all.front().unit, -1);
    m_all.pop_front();
    ++m_dropped;
}

// the oldest waiting line goes
void JournalModel::dropHeld()
{
    count(m_held.front().unit, -1);
    m_held.pop_front();
    ++m_dropped;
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
    while (int(m_held.size()) > m_capacity)
        dropHeld();
    Q_EMIT capacityChanged();
    Q_EMIT countChanged();
}

void JournalModel::setUnit(const QString &u)
{
    if (u == m_unit)
        return;
    m_unit = u;
    // the unit shown is always listed
    m_unitsStale = true;
    m_unitsSoon.start();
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
        while (int(m_all.size()) > m_capacity)
            dropFront();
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
            dropFront();
            endRemoveRows();
        } else {
            dropFront();
        }
    }
}

void JournalModel::take(Entry &&e)
{
    count(e.unit, 1);
    if (m_paused) {
        m_held.push_back(std::move(e));
        while (int(m_held.size()) > m_capacity)
            dropHeld();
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
    m_unitLines.clear();
    m_unitList.clear();
    // (made again on the next ask: the unit shown, which clear() keeps, is
    // still listed)
    m_unitsStale = true;
    m_unitsSoon.stop();
    Q_EMIT unitsChanged();
    Q_EMIT countChanged();
}

void JournalModel::takeFrom(const JournalModel *other)
{
    if (!other || other == this)
        return;
    beginResetModel();
    m_all.clear();
    m_held.clear();
    m_rows.clear();
    m_unitLines.clear();
    const auto copy = [this](const std::deque<Entry> &from, size_t skip) {
        for (size_t i = skip; i < from.size(); ++i) {
            Entry e = from[i];
            e.seq = m_next++;
            count(e.unit, 1);
            if (passes(e))
                m_rows.push_back(e.seq);
            m_all.push_back(std::move(e));
        }
    };
    const size_t there = other->m_all.size() + other->m_held.size();
    const size_t over = there > size_t(m_capacity) ? there - size_t(m_capacity) : 0;
    copy(other->m_all, std::min(over, other->m_all.size()));
    copy(other->m_held, over > other->m_all.size() ? over - other->m_all.size() : 0);
    m_cursor = other->m_cursor;
    endResetModel();
    m_unitsStale = true;
    m_unitsSoon.start();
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
    // a message of megabytes: only its start can be shown, so only that
    // much is looked at (with room for escapes and controls taken out)
    QString t = s.left(MostChars * 16);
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
        if (u < 0x20 || (u >= 0x7f && u <= 0x9f) || (u >= 0x202a && u <= 0x202e) || (u >= 0x2066 && u <= 0x2069) || u == 0x200e || u == 0x200f
            || u == 0x061c
            // (and what cannot be seen at all, or breaks the line by itself:
            // zero-width marks, the line and paragraph separators, a BOM)
            || (u >= 0x200b && u <= 0x200d) || u == 0x2028 || u == 0x2029 || u == 0x2060 || u == 0xfeff)
            continue;
        out.append(c);
        // (never cut between the two halves of a character)
        if (out.size() >= MostChars && !c.isHighSurrogate()) {
            out.append(QChar(0x2026));
            break;
        }
    }
    while (!out.isEmpty() && out.back().isSpace())
        out.chop(1);
    return out;
}
