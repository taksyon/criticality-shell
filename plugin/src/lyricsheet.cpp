// plugin/src/lyricsheet.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "lyricsheet.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QList>
#include <QRegularExpression>
#include <QStringList>
#include <algorithm>

namespace {

struct LyricWord
{
    double start = -1;
    double end = -1;
    QString text;
};

struct LyricLine
{
    double start = -1;
    double end = -1;
    QString text;
    QString part;
    QList<LyricWord> words;
};

// a sheet is not a book: what a player sends is cut off here
const qsizetype kMostText = 256 * 1024;
const qsizetype kMostLines = 4000;

// "12:34.56", "12:34", "1:02:03.5": seconds, or -1
double lyricStamp(const QString &s)
{
    static const QRegularExpression re(QStringLiteral("^\\s*(?:(\\d{1,3}):)?(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\s*$"));
    const QRegularExpressionMatch m = re.match(s);
    if (!m.hasMatch())
        return -1;
    double t = m.captured(1).toDouble() * 3600 + m.captured(2).toDouble() * 60 + m.captured(3).toDouble();
    const QString frac = m.captured(4);
    if (!frac.isEmpty())
        t += QStringLiteral("0.%1").arg(frac).toDouble();
    return t;
}

QVariantMap lyricSheetOf(QList<LyricLine> lines, bool timed)
{
    if (timed) {
        std::stable_sort(lines.begin(), lines.end(), [](const LyricLine &a, const LyricLine &b) { return a.start < b.start; });
        // a break at the very end lights nothing and says nothing
        while (!lines.isEmpty() && lines.last().text.isEmpty())
            lines.removeLast();
        for (qsizetype i = 0; i < lines.size(); ++i) {
            LyricLine &l = lines[i];
            if (l.end < l.start)
                l.end = i + 1 < lines.size() ? lines[i + 1].start : -1;
            for (qsizetype w = 0; w < l.words.size(); ++w)
                if (l.words[w].end < l.words[w].start)
                    l.words[w].end = w + 1 < l.words.size() ? l.words[w + 1].start : l.end;
        }
    }
    bool anyWords = false;
    QVariantList out;
    out.reserve(lines.size());
    for (const LyricLine &l : lines) {
        // where in the line each word ends: the words one after another in
        // its text (applesauce's are syllables, with no space where a word
        // goes on). A line that does not hold its words in order has none.
        QVariantList words;
        QVariantList marks;
        qsizetype at = 0;
        for (const LyricWord &w : l.words) {
            const qsizetype found = l.text.indexOf(w.text, at);
            if (found < 0) {
                words.clear();
                marks.clear();
                break;
            }
            at = found + w.text.size();
            marks.append(int(at));
            words.append(QVariantMap{{QStringLiteral("start"), w.start}, {QStringLiteral("end"), w.end}, {QStringLiteral("text"), w.text}});
        }
        anyWords = anyWords || !words.isEmpty();
        out.append(QVariantMap{{QStringLiteral("start"), l.start},
                               {QStringLiteral("end"), l.end},
                               {QStringLiteral("text"), l.text},
                               {QStringLiteral("part"), l.part},
                               {QStringLiteral("words"), words},
                               {QStringLiteral("marks"), marks}});
    }
    return QVariantMap{{QStringLiteral("synced"), !timed || out.isEmpty() ? QStringLiteral("none") : anyWords ? QStringLiteral("word") : QStringLiteral("line")},
                       {QStringLiteral("lines"), out}};
}

// the words after a line's stamps: "<00:01.00>one <00:01.50>two" gives the
// line "one two" and a word for each stamp; with no stamp inside, no words
void lyricWords(const QString &rest, LyricLine &line)
{
    static const QRegularExpression re(QStringLiteral("<([0-9:.]+)>"));
    QRegularExpressionMatchIterator it = re.globalMatch(rest);
    if (!it.hasNext()) {
        line.text = rest.simplified();
        return;
    }
    QStringList said;
    qsizetype from = 0;
    double at = line.start;
    const auto take = [&](qsizetype to) {
        const QString part = rest.mid(from, to - from).simplified();
        if (part.isEmpty())
            return;
        said.append(part);
        LyricWord w;
        w.start = at;
        w.text = part;
        line.words.append(w);
    };
    while (it.hasNext()) {
        const QRegularExpressionMatch m = it.next();
        const double t = lyricStamp(m.captured(1));
        if (t < 0)
            continue;
        take(m.capturedStart());
        // (a stamp after the last word is where that word ends)
        if (!line.words.isEmpty() && line.words.last().end < 0)
            line.words.last().end = t;
        at = t;
        from = m.capturedEnd();
    }
    take(rest.size());
    line.text = said.join(QLatin1Char(' '));
}

} // namespace

QVariantMap LyricSheet::fromText(const QString &given)
{
    static const QRegularExpression tag(QStringLiteral("^\\s*\\[([^\\]\\n]*)\\]"));
    static const QRegularExpression named(QStringLiteral("^\\s*([A-Za-z#][A-Za-z_]*)\\s*:(.*)$"));
    QString text = given.left(kMostText);
    text.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    text.replace(QLatin1Char('\r'), QLatin1Char('\n'));
    const QStringList rows = text.split(QLatin1Char('\n'));

    QList<LyricLine> timed;
    bool anyStamp = false;
    double offset = 0;
    double last = 0;
    for (const QString &row : rows) {
        if (timed.size() >= kMostLines)
            break;
        QString rest = row;
        QList<double> stamps;
        bool wasTag = false;
        for (;;) {
            const QRegularExpressionMatch m = tag.match(rest);
            if (!m.hasMatch())
                break;
            const double t = lyricStamp(m.captured(1));
            if (t >= 0) {
                stamps.append(t);
            } else {
                const QRegularExpressionMatch n = named.match(m.captured(1));
                if (!n.hasMatch())
                    break;
                wasTag = true;
                // (a positive offset brings the words forward)
                if (n.captured(1).compare(QStringLiteral("offset"), Qt::CaseInsensitive) == 0)
                    offset = n.captured(2).trimmed().toDouble() / 1000.0;
            }
            rest = rest.mid(m.capturedEnd());
        }
        if (stamps.isEmpty()) {
            // a tag's line, or words with no time of their own: those are
            // sung with the line before
            if (wasTag || rest.trimmed().isEmpty())
                continue;
            LyricLine l;
            l.start = last;
            lyricWords(rest, l);
            timed.append(l);
            continue;
        }
        anyStamp = true;
        for (const double t : std::as_const(stamps)) {
            LyricLine l;
            l.start = t;
            lyricWords(rest, l);
            timed.append(l);
            last = t;
        }
    }

    if (!anyStamp) {
        // plain: every row a line as it is written, a blank one between two
        // verses kept, those at either end not
        QList<LyricLine> plain;
        for (const QString &row : rows) {
            if (plain.size() >= kMostLines)
                break;
            LyricLine l;
            l.text = row.simplified();
            if (l.text.isEmpty() && (plain.isEmpty() || plain.last().text.isEmpty()))
                continue;
            plain.append(l);
        }
        while (!plain.isEmpty() && plain.last().text.isEmpty())
            plain.removeLast();
        return lyricSheetOf(plain, false);
    }
    if (offset != 0) {
        for (LyricLine &l : timed) {
            l.start = std::max(0.0, l.start - offset);
            for (LyricWord &w : l.words) {
                w.start = std::max(0.0, w.start - offset);
                if (w.end >= 0)
                    w.end = std::max(0.0, w.end - offset);
            }
        }
    }
    return lyricSheetOf(timed, true);
}

QVariantMap LyricSheet::fromApplesauce(const QString &json)
{
    const QJsonObject top = QJsonDocument::fromJson(json.left(4 * kMostText).toUtf8()).object();
    QList<LyricLine> lines;
    if (top.value(QStringLiteral("status")).toString() != QStringLiteral("ok")) {
        QVariantMap none = lyricSheetOf(lines, false);
        none.insert(QStringLiteral("id"), QString());
        return none;
    }
    const auto time = [](const QJsonValue &v) { return v.isDouble() && v.toDouble() >= 0 ? v.toDouble() : -1.0; };
    bool timed = false;
    const QJsonArray rows = top.value(QStringLiteral("lines")).toArray();
    for (const QJsonValue &rowValue : rows) {
        if (lines.size() >= kMostLines)
            break;
        const QJsonObject row = rowValue.toObject();
        LyricLine l;
        l.start = time(row.value(QStringLiteral("start")));
        l.end = time(row.value(QStringLiteral("end")));
        l.text = row.value(QStringLiteral("text")).toString().simplified();
        l.part = row.value(QStringLiteral("part")).toString().simplified();
        const QJsonArray words = row.value(QStringLiteral("words")).toArray();
        for (const QJsonValue &wordValue : words) {
            const QJsonObject word = wordValue.toObject();
            LyricWord w;
            w.start = time(word.value(QStringLiteral("start")));
            w.end = time(word.value(QStringLiteral("end")));
            w.text = word.value(QStringLiteral("text")).toString().simplified();
            if (w.start >= 0 && !w.text.isEmpty())
                l.words.append(w);
        }
        if (l.text.isEmpty() && l.words.isEmpty())
            continue;
        timed = timed || l.start >= 0;
        lines.append(l);
    }
    if (timed) {
        // one line with no time among timed ones goes with the line before
        double last = 0;
        for (LyricLine &l : lines) {
            if (l.start < 0)
                l.start = last;
            last = l.start;
        }
    } else {
        for (LyricLine &l : lines)
            l.words.clear();
    }
    QVariantMap sheet = lyricSheetOf(lines, timed);
    const QJsonValue id = top.value(QStringLiteral("id"));
    sheet.insert(QStringLiteral("id"), id.isString() ? id.toString() : id.isDouble() ? QString::number(qint64(id.toDouble())) : QString());
    return sheet;
}
