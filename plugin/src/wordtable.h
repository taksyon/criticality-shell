// plugin/src/wordtable.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QByteArray>
#include <QFile>
#include <QHash>
#include <QMutex>
#include <QRegularExpression>
#include <QString>

#include <memory>
#include <utility>

// One table of assets/docs, read once and kept as its bytes: an entry is
// made of its line when it is asked for (worddocs.h).
// (in the header: worddocs.cpp alone includes it)
namespace criticality::words {

struct Entry
{
    QString key, kind, of, signature, text;
    bool isValid() const { return !key.isEmpty(); }
};

class Table
{
public:
    explicit Table(const QString &path)
    {
        QFile f(path);
        if (!f.open(QIODevice::ReadOnly))
            return;
        m_bytes = f.readAll();
        qsizetype at = 0, before = -1;
        while (at < m_bytes.size()) {
            qsizetype end = m_bytes.indexOf('\n', at);
            if (end < 0)
                end = m_bytes.size();
            const qsizetype tab = m_bytes.indexOf('\t', at);
            if (m_bytes.at(at) == '#') {
                static const QRegularExpression qt(QStringLiteral(R"(Qt (\d+\.\d+))"));
                const auto m = qt.match(QString::fromUtf8(m_bytes.mid(at, end - at)));
                if (m.hasMatch())
                    m_version = m.captured(1);
            } else if (tab > at && tab < end) {
                QByteArray key = m_bytes.mid(at, tab - at);
                // "c,cpp:int": a word of several languages
                const qsizetype colon = key.indexOf(':');
                if (colon > 0) {
                    const QByteArray word = key.mid(colon);
                    const QList<QByteArray> langs = key.left(colon).split(',');
                    for (const QByteArray &lang : langs)
                        m_lines.insert(lang + word, {at, before});
                } else {
                    m_lines.insert(key, {at, before});
                }
                // words of "=" are the line's before (which may say "=" too)
                if (!m_bytes.mid(at, end - at).endsWith("\t="))
                    before = at;
            }
            at = end + 1;
        }
    }

    bool isEmpty() const { return m_lines.isEmpty(); }
    QString version() const { return m_version; }

    // every entry of a name, in the file's order
    QList<Entry> all(const QString &key) const
    {
        QList<Entry> out;
        const auto places = m_lines.values(key.toUtf8());
        for (auto it = places.crbegin(); it != places.crend(); ++it)
            out << read(it->first, it->second);
        return out;
    }
    Entry one(const QString &key) const
    {
        const QList<Entry> found = all(key);
        return found.isEmpty() ? Entry() : found.first();
    }
    // the first member of `owner` ("" of any type) whose words hold `text`
    Entry naming(const QString &owner, const QString &text) const
    {
        const QByteArray needle = text.toUtf8();
        const QByteArray prefix = owner.isEmpty() ? QByteArray() : owner.toUtf8() + '.';
        qsizetype at = m_bytes.indexOf(needle);
        Entry fixed; // (a property only to be read is not where it is set)
        while (at >= 0) {
            const qsizetype start = m_bytes.lastIndexOf('\n', at) + 1;
            if (m_bytes.mid(start, prefix.size()) == prefix) {
                const Entry e = read(start, -1);
                if (!e.signature.contains(QLatin1String("[read-only]")))
                    return e;
                if (!fixed.isValid())
                    fixed = e;
                // (the lines after it that have its words)
                for (qsizetype l = m_bytes.indexOf('\n', start) + 1; l > 0 && m_bytes.mid(l, prefix.size()) == prefix; l = m_bytes.indexOf('\n', l) + 1) {
                    if (line(l).value(4) != "=")
                        break;
                    const Entry same = read(l, start);
                    if (!same.signature.contains(QLatin1String("[read-only]")))
                        return same;
                }
            }
            const qsizetype end = m_bytes.indexOf('\n', at);
            if (end < 0)
                break;
            at = m_bytes.indexOf(needle, end);
        }
        return fixed;
    }

private:
    Entry read(qsizetype at, qsizetype before) const
    {
        const QList<QByteArray> f = line(at);
        if (f.size() < 5)
            return Entry();
        QByteArray words = f.at(4);
        if (words == "=" && before >= 0)
            words = line(before).value(4);
        QByteArray key = f.at(0);
        key = key.mid(key.indexOf(':') + 1);
        return {QString::fromUtf8(key), QString::fromUtf8(f.at(1)), QString::fromUtf8(f.at(2)), plain(f.at(3)), plain(words)};
    }
    QList<QByteArray> line(qsizetype at) const
    {
        const qsizetype end = m_bytes.indexOf('\n', at);
        return m_bytes.mid(at, end < 0 ? -1 : end - at).split('\t');
    }
    static QString plain(const QByteArray &field)
    {
        const QString s = QString::fromUtf8(field);
        QString out;
        out.reserve(s.size());
        for (qsizetype i = 0; i < s.size(); ++i) {
            if (s.at(i) == u'\\' && i + 1 < s.size()) {
                ++i;
                out += s.at(i) == u'n' ? u'\n' : s.at(i);
            } else {
                out += s.at(i);
            }
        }
        return out;
    }

    QByteArray m_bytes;
    QString m_version;
    // (where a line starts, the last line before it with words of its own)
    QMultiHash<QByteArray, std::pair<qsizetype, qsizetype>> m_lines;
};

inline std::shared_ptr<const Table> table(const QString &folder, const char *name)
{
    static QMutex lock;
    static QHash<QString, std::shared_ptr<const Table>> kept;
    const QString path = folder + u'/' + QLatin1String(name);
    QMutexLocker hold(&lock);
    std::shared_ptr<const Table> &t = kept[path];
    if (!t)
        t = std::make_shared<Table>(path);
    return t;
}

} // namespace criticality::words
