// plugin/src/markdowntasks.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "markdowntasks.h"
#include "markdownblocks.h"
#include "markdownhtml.h"

#include <QTextBlock>
#include <QTextDocument>
#include <QTextList>

namespace {

// round the number of what may be a box: noncharacters, as MarkdownHtml's
// (one the text holds itself is made U+FFFD in the copy that is signed)
const QChar kBoxOpen(0xFDE3);
const QChar kBoxClose(0xFDE4);

// (as MarkdownInk lays a page out)
const QTextDocument::MarkdownFeatures kTaskFeatures = QTextDocument::MarkdownFeatures::fromInt(int(QTextDocument::MarkdownDialectGitHub) | int(QTextDocument::MarkdownNoHTML));

struct Signed
{
    QString text;
    // where in the text as given the letter between the brackets is, by number
    QList<qsizetype> marks;
};

// The text with a sign after each "[ ]" that follows a list's mark at the
// head of a line and has words after it (one with none is not laid out).
// Read once from left to right: a line is no place for a pattern that could
// go back over a long run of marks.
Signed sign(const QString &text)
{
    Signed out;
    if (!text.contains(QLatin1Char('[')))
        return out;
    const qsizetype n = text.size();
    const auto blank = [&](qsizetype i) { return i < n && (text[i] == u' ' || text[i] == u'\t'); };
    const auto end = [&](qsizetype i) { return i >= n || text[i] == u'\n' || text[i] == u'\r'; };
    qsizetype taken = 0;
    for (qsizetype line = 0; line < n;) {
        qsizetype i = line;
        bool item = false;
        for (;;) {
            if (blank(i)) {
                i++;
                continue;
            }
            if (i < n && text[i] == u'>') {
                i++;
                item = false;
                continue;
            }
            qsizetype k = i;
            if (k < n && (text[k] == u'-' || text[k] == u'*' || text[k] == u'+')) {
                k++;
            } else {
                while (k < n && k - i < 9 && text[k] >= u'0' && text[k] <= u'9')
                    k++;
                if (k == i || k >= n || (text[k] != u'.' && text[k] != u')'))
                    break;
                k++;
            }
            if (!blank(k))
                break;
            i = k;
            item = true;
        }
        if (item && i + 3 < n && text[i] == u'[' && (text[i + 1] == u' ' || text[i + 1] == u'x' || text[i + 1] == u'X') && text[i + 2] == u']' && blank(i + 3)) {
            qsizetype words = i + 3;
            while (blank(words))
                words++;
            if (!end(words)) {
                out.text += QStringView(text).mid(taken, i + 4 - taken);
                out.text += kBoxOpen + QString::number(out.marks.size()) + kBoxClose + QLatin1Char(' ');
                out.marks << i + 1;
                taken = i + 4;
            }
        }
        const qsizetype next = text.indexOf(QLatin1Char('\n'), i);
        line = next < 0 ? n : next + 1;
    }
    if (out.marks.isEmpty())
        return out;
    out.text += QStringView(text).mid(taken);
    return out;
}

QString unsign(QString text)
{
    text.replace(kBoxOpen, QChar(0xFFFD));
    text.replace(kBoxClose, QChar(0xFFFD));
    return text;
}

struct Sign
{
    int block;
    int number;
};

// the signs at the head of a list's items in one signed part, laid out
QList<Sign> signsIn(const QString &part, bool html)
{
    QList<Sign> out;
    if (!part.contains(kBoxOpen))
        return out;
    QTextDocument doc;
    doc.setUndoRedoEnabled(false);
    doc.setMarkdown(html ? MarkdownHtml::unpicture(MarkdownHtml::mark(part)) : part, kTaskFeatures);
    for (QTextBlock b = doc.begin(); b.isValid(); b = b.next()) {
        const QString words = b.text();
        if (!words.startsWith(kBoxOpen) || !b.textList() || b.blockFormat().marker() == QTextBlockFormat::MarkerType::NoMarker)
            continue;
        out << Sign{b.blockNumber(), QStringView(words).mid(1, words.indexOf(kBoxClose) - 1).toInt()};
    }
    return out;
}

// where in `text` the letter of each of the page's boxes is, in order
QList<qsizetype> marksOf(const QString &text, bool html)
{
    const Signed s = sign(unsign(text));
    QList<qsizetype> out;
    if (s.marks.isEmpty())
        return out;
    const std::vector<MarkdownBlocks::Part> parts = MarkdownBlocks::cut(MarkdownBlocks::plain(s.text), 0, html);
    for (const MarkdownBlocks::Part &p : parts) {
        if (p.code)
            continue;
        for (const Sign &box : signsIn(p.text, html))
            out << s.marks.value(box.number);
    }
    return out;
}

} // namespace

QString MarkdownTasks::toggled(const QString &text, int box, bool on, bool html)
{
    const QList<qsizetype> marks = marksOf(text, html);
    if (box < 0 || box >= marks.size() || (text[marks[box]] != u' ') == on)
        return text;
    QString out = text;
    out[marks[box]] = on ? u'x' : u' ';
    return out;
}

QVariantList MarkdownTasks::states(const QString &text, bool html)
{
    QVariantList out;
    for (const qsizetype at : marksOf(text, html))
        out << (text[at] != u' ');
    return out;
}

QList<MarkdownTasks::Box> MarkdownTasks::inPart(const QString &part, bool html)
{
    QList<Box> out;
    const Signed s = sign(unsign(part));
    if (s.marks.isEmpty())
        return out;
    for (const Sign &box : signsIn(s.text, html))
        out << Box{box.block, part[s.marks.value(box.number)] != u' '};
    return out;
}
