// plugin/src/appcatalogue.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "appcatalogue.h"

#include <QMetaMethod>
#include <QMetaProperty>
#include <QSet>

#include <algorithm>
#include <cmath>

namespace {

// a word break in a name (split by /[\s\-_.:]+/, as the JavaScript did)
bool nameBreak(QChar c)
{
    return c.isSpace() || c == u'-' || c == u'_' || c == u'.' || c == u':';
}

// a word break in a generic name, and before a subsequence's word start
// (/[\s\-_.]/: no colon)
bool plainBreak(QChar c)
{
    return c.isSpace() || c == u'-' || c == u'_' || c == u'.';
}

// a break between the words of a typed line (/\s+/)
bool spaceBreak(QChar c)
{
    return c.isSpace();
}

QStringList words(const QString &s, bool (*isBreak)(QChar))
{
    QStringList out;
    qsizetype from = -1;
    for (qsizetype i = 0; i <= s.size(); i++) {
        const bool br = i == s.size() || isBreak(s[i]);
        if (br && from >= 0) {
            out << s.mid(from, i - from);
            from = -1;
        } else if (!br && from < 0) {
            from = i;
        }
    }
    return out;
}

bool anyStarts(const QStringList &list, const QString &w)
{
    for (const QString &s : list)
        if (s.startsWith(w))
            return true;
    return false;
}

// `w`'s letters in order in `name`; tighter matches and word starts score
// higher. 0 if not there.
double subsequence(const QString &name, const QString &w)
{
    if (w.size() < 2)
        return 0;
    qsizetype i = 0, last = -2;
    double score = 0;
    for (qsizetype j = 0; j < name.size() && i < w.size(); j++) {
        if (name[j] != w[i])
            continue;
        const bool wordStart = j == 0 || plainBreak(name[j - 1]);
        score += wordStart ? 12 : j == last + 1 ? 8 : 2;
        last = j;
        i++;
    }
    return i == w.size() ? score : 0;
}

QHash<QString, double> numbers(const QVariantMap &m)
{
    QHash<QString, double> out;
    out.reserve(m.size());
    for (auto it = m.cbegin(); it != m.cend(); ++it)
        out.insert(it.key(), it.value().toDouble());
    return out;
}

// what is searched in an entry: when one of these changes, it is read again
const char *const SEARCHED[] = {"name", "genericName", "keywords", "comment"};

} // namespace

AppCatalogue::AppCatalogue(QObject *parent)
    : QObject(parent)
{
    m_later.setSingleShot(true);
    m_later.setInterval(0);
    connect(&m_later, &QTimer::timeout, this, &AppCatalogue::announce);
}

QList<QObject *> AppCatalogue::entries() const
{
    QList<QObject *> out;
    out.reserve(m_entries.size());
    for (const Entry &e : m_entries)
        if (e.obj)
            out << e.obj.data();
    return out;
}

void AppCatalogue::setSource(const QList<QObject *> &source)
{
    m_source = source;
    m_unsorted = true;
    m_later.start();
    emit sourceChanged();
}

// the source changed: `entries` once, for every change since the last
void AppCatalogue::announce()
{
    settle();
    if (m_unsaid) {
        m_unsaid = false;
        emit entriesChanged();
    }
}

// the source in name order (as JavaScript's localeCompare puts it), each
// entry's search fields kept from before when it was there before
void AppCatalogue::settle()
{
    if (!m_unsorted)
        return;
    m_unsorted = false;
    m_unsaid = true;
    QHash<QObject *, Entry> before;
    before.reserve(m_entries.size());
    for (const Entry &e : std::as_const(m_entries))
        if (e.obj)
            before.insert(e.obj.data(), e);
    QList<QPair<QString, QObject *>> named;
    named.reserve(m_source.size());
    for (QObject *o : std::as_const(m_source))
        if (o)
            named.append({o->property("name").toString(), o});
    std::stable_sort(named.begin(), named.end(), [](const auto &a, const auto &b) { return a.first.localeAwareCompare(b.first) < 0; });

    const QMetaMethod changed = metaObject()->method(metaObject()->indexOfSlot("entryChanged()"));
    QSet<QObject *> now;
    now.reserve(named.size());
    for (const auto &n : std::as_const(named))
        now.insert(n.second);
    for (auto it = before.cbegin(); it != before.cend(); ++it)
        if (!now.contains(it.key()))
            disconnect(it.key(), nullptr, this, nullptr);
    m_entries.clear();
    m_at.clear();
    m_entries.reserve(named.size());
    for (const auto &[name, o] : std::as_const(named)) {
        m_at.insert(o, int(m_entries.size()));
        const auto was = before.constFind(o);
        if (was != before.cend()) {
            m_entries << *was;
            continue;
        }
        Entry e;
        e.obj = o;
        m_entries << e;
        const QMetaObject *mo = o->metaObject();
        for (const char *prop : SEARCHED) {
            const QMetaProperty p = mo->property(mo->indexOfProperty(prop));
            if (p.isValid() && p.hasNotifySignal())
                connect(o, p.notifySignal(), this, changed, Qt::UniqueConnection);
        }
    }
}

void AppCatalogue::entryChanged()
{
    const int i = m_at.value(sender(), -1);
    if (i < 0)
        return;
    m_entries[i].stale = true;
    // (renamed, it may stand elsewhere by name)
    m_unsorted = true;
    m_later.start();
}

void AppCatalogue::setCounts(const QVariantMap &counts)
{
    m_counts = counts;
    m_countBy = numbers(counts);
    emit countsChanged();
}

void AppCatalogue::setLast(const QVariantMap &last)
{
    m_last = last;
    m_lastBy = numbers(last);
    emit lastChanged();
}

void AppCatalogue::setSort(const QString &sort)
{
    if (sort == m_sort)
        return;
    m_sort = sort;
    emit sortChanged();
}

void AppCatalogue::read(Entry &e)
{
    e.stale = false;
    QObject *o = e.obj;
    if (!o)
        return;
    e.id = o->property("id").toString();
    e.name = o->property("name").toString().toLower();
    e.nameWords = words(e.name, nameBreak);
    e.generic = o->property("genericName").toString().toLower();
    e.genericWords = words(e.generic, plainBreak);
    e.keywords.clear();
    for (const QString &k : o->property("keywords").toStringList())
        e.keywords << k.toLower();
    e.idLow = e.id.toLower();
    e.comment = o->property("comment").toString().toLower();
}

double AppCatalogue::scoreWord(const Entry &e, const QString &w) const
{
    if (e.name == w)
        return 1000;
    if (e.name.startsWith(w))
        return 800;
    if (anyStarts(e.nameWords, w))
        return 650;
    if (e.name.contains(w))
        return 500;
    if (anyStarts(e.genericWords, w))
        return 380;
    if (anyStarts(e.keywords, w))
        return 340;
    // the id often has the name people know it by (org.gnome.Nautilus)
    if (e.idLow.contains(w))
        return 300;
    if (e.generic.contains(w))
        return 250;
    const double sub = subsequence(e.name, w);
    if (sub > 0)
        return 100 + sub;
    if (e.comment.contains(w))
        return 60;
    return 0;
}

double AppCatalogue::usage(const Entry &e) const
{
    const double n = m_countBy.value(e.id, 0);
    return std::min(160.0, 32 * std::log2(1 + n));
}

QList<int> AppCatalogue::order(const QString &text)
{
    settle();
    for (Entry &e : m_entries)
        if (e.stale)
            read(e);
    const QStringList ws = words(text.toLower(), spaceBreak);
    QList<int> out;
    // (the entries stand in name order: an index is the tie-break by name)
    if (ws.isEmpty()) {
        out.reserve(m_entries.size());
        for (int i = 0; i < m_entries.size(); i++)
            if (m_entries[i].obj)
                out << i;
        if (m_sort == u"za") {
            std::reverse(out.begin(), out.end());
        } else if (m_sort != u"az") {
            const QHash<QString, double> &by = m_sort == u"recent" ? m_lastBy : m_countBy;
            QList<double> v(m_entries.size());
            for (int i : std::as_const(out))
                v[i] = by.value(m_entries[i].id, 0);
            std::stable_sort(out.begin(), out.end(), [&](int a, int b) { return v[a] > v[b]; });
        }
        return out;
    }
    QList<QPair<double, int>> scored;
    for (int i = 0; i < m_entries.size(); i++) {
        const Entry &e = m_entries[i];
        if (!e.obj)
            continue;
        double s = 0;
        for (const QString &w : ws) {
            const double one = scoreWord(e, w);
            if (one <= 0) {
                s = -1;
                break;
            }
            s += one;
        }
        if (s >= 0)
            scored.append({s + usage(e), i});
    }
    std::stable_sort(scored.begin(), scored.end(), [](const auto &a, const auto &b) { return a.first > b.first; });
    out.reserve(scored.size());
    for (const auto &p : std::as_const(scored))
        out << p.second;
    return out;
}

QList<QObject *> AppCatalogue::ranked(const QString &text, int limit)
{
    const QList<int> at = order(text);
    QList<QObject *> out;
    const qsizetype n = limit < 0 ? at.size() : std::min<qsizetype>(limit, at.size());
    out.reserve(n);
    for (qsizetype i = 0; i < n; i++)
        out << m_entries[at[i]].obj.data();
    return out;
}

QVariantList AppCatalogue::query(const QString &text)
{
    QVariantList out;
    for (QObject *o : ranked(text))
        out << QVariant::fromValue(o);
    return out;
}
