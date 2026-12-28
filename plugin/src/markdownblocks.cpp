// plugin/src/markdownblocks.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "markdownblocks.h"

#include <QRegularExpression>

namespace {

// what JavaScript's \s and trim() take for space (QChar::isSpace differs:
// it leaves out U+FEFF and takes U+0085)
bool jsSpace(QChar c)
{
    const char16_t u = c.unicode();
    return u == 0x20 || (u >= 0x09 && u <= 0x0d) || u == 0xa0 || u == 0x1680 || (u >= 0x2000 && u <= 0x200a)
           || u == 0x2028 || u == 0x2029 || u == 0x202f || u == 0x205f || u == 0x3000 || u == 0xfeff;
}

bool blank(QStringView t)
{
    for (QChar c : t)
        if (!jsSpace(c))
            return false;
    return true;
}

QString jsTrim(QStringView t)
{
    qsizetype a = 0, b = t.size();
    while (a < b && jsSpace(t[a]))
        a++;
    while (b > a && jsSpace(t[b - 1]))
        b--;
    return t.mid(a, b - a).toString();
}

// leading newlines and trailing space off
QString tidy(QStringView t)
{
    qsizetype a = 0, b = t.size();
    while (a < b && t[a] == u'\n')
        a++;
    while (b > a && jsSpace(t[b - 1]))
        b--;
    return t.mid(a, b - a).toString();
}

// Whether `t` holds a run of that many letters with no space in it. Qt's
// word wrap (Wrap: at a word's edge, else anywhere) looks for the edge
// across the whole run for every line it lays out, so one run of 20,000
// letters (a key, a blob, a line of minified code) stopped the shell for a
// second: such a paragraph is wrapped anywhere instead.
bool unbroken(QStringView t, int most)
{
    int run = 0;
    for (QChar c : t) {
        const char16_t u = c.unicode();
        if (u == 32 || u == 10 || u == 9 || u == 13)
            run = 0;
        else if (++run >= most)
            return true;
    }
    return false;
}

// a fence at the start of a line, to its end or the text's so far
const QRegularExpression &fence()
{
    static const QRegularExpression re(QStringLiteral("(^|\\n)[ \\t]*(`{3,}|~{3,})([^\\n`]*)\\n([\\s\\S]*?)(?:\\n[ \\t]*\\2[`~]*[ \\t]*(?=\\n|\\z)|\\z)"));
    return re;
}

const QRegularExpression &gap()
{
    static const QRegularExpression re(QStringLiteral("\\n[ \\t]*\\n"));
    return re;
}

int count(const QString &t, const QRegularExpression &re)
{
    int n = 0;
    for (auto it = re.globalMatch(t); it.hasNext(); it.next())
        n++;
    return n;
}

struct Piece {
    QString text;
    qsizetype start;
};

// With `html`, paragraphs as they are laid out: one an HTML comment, a
// <div>, <p>, <center> or <table> is open at runs on into the next
// (MarkdownInk reads tags one paragraph at a time), and one of only
// comments and the tags round a block (a lone </details>) is none. Tags in
// inline code are not counted (`<div>` in a sentence about HTML opens
// nothing): a run of backticks to the next run as long, as Markdown has it.
std::vector<Piece> held(const std::vector<Piece> &paras)
{
    // (\s as JavaScript has it, which the patterns were first written in)
#define SP "[\\t\\n\\x{0b}\\f\\r \\x{a0}\\x{1680}\\x{2000}-\\x{200a}\\x{2028}\\x{2029}\\x{202f}\\x{205f}\\x{3000}\\x{feff}]"
    static const QRegularExpression code(QStringLiteral("(^|[^`])(`+)(?!`)([\\s\\S]*?[^`])\\2(?!`)"));
    static const QRegularExpression open(QStringLiteral("<(div|p|center|table)(" SP "[^>]*)?>"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression close(QStringLiteral("<\\/(div|p|center|table)" SP "*>"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression tagsOnly(QStringLiteral("^" SP "*((<!--[\\s\\S]*?-->|<\\/?(details|div|p|center|picture)(" SP "[^>]*)?>)" SP "*)*\\z"),
                                             QRegularExpression::CaseInsensitiveOption);
#undef SP
    std::vector<Piece> out;
    QString run, bare;
    qsizetype from = 0;
    for (const Piece &p : paras) {
        QString b = p.text;
        b.replace(code, QStringLiteral("\\1"));
        bare = run.isEmpty() ? b : bare + QStringLiteral("\n\n") + b;
        if (run.isEmpty()) {
            run = p.text;
            from = p.start;
        } else {
            run += QStringLiteral("\n\n") + p.text;
        }
        const bool opened = bare.lastIndexOf(QStringLiteral("<!--")) > bare.lastIndexOf(QStringLiteral("-->")) || count(bare, open) > count(bare, close);
        if (opened)
            continue;
        if (!tagsOnly.match(run).hasMatch())
            out.push_back({run, from});
        run.clear();
    }
    if (!run.isEmpty())
        out.push_back({run, from});
    return out;
}

} // namespace

std::vector<MarkdownBlocks::Part> MarkdownBlocks::cut(const QString &md, qsizetype from, bool html)
{
    std::vector<Part> out;
    const QStringView all = QStringView(md).mid(from);
    // a stretch of prose, [a, b) of `all`, by its paragraphs
    const auto prose = [&](qsizetype a, qsizetype b) {
        const QStringView t = all.mid(a, b - a);
        std::vector<Piece> paras;
        qsizetype at = 0;
        for (auto it = gap().globalMatchView(t); it.hasNext();) {
            const auto m = it.next();
            paras.push_back({t.mid(at, m.capturedStart() - at).toString(), from + a + at});
            at = m.capturedEnd();
        }
        paras.push_back({t.mid(at).toString(), from + a + at});
        for (const Piece &p : html ? held(paras) : paras)
            if (!blank(p.text))
                out.push_back({false, tidy(p.text), QString(), unbroken(p.text, 1000), p.start});
    };
    qsizetype at = 0;
    for (auto it = fence().globalMatchView(all); it.hasNext();) {
        const auto m = it.next();
        prose(at, m.capturedStart());
        out.push_back({true, m.captured(4), jsTrim(m.capturedView(3)), false, from + m.capturedEnd(1)});
        at = m.capturedEnd();
    }
    prose(at, all.size());
    return out;
}

int MarkdownBlocks::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : count();
}

QVariant MarkdownBlocks::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= count())
        return {};
    const Part &p = m_parts[size_t(index.row())];
    switch (role) {
    case CodeRole:
        return p.code;
    case TextRole:
        return p.text;
    case LangRole:
        return p.lang;
    case LongRole:
        return p.long_;
    }
    return {};
}

QHash<int, QByteArray> MarkdownBlocks::roleNames() const
{
    return {{CodeRole, "code"}, {TextRole, "text"}, {LangRole, "lang"}, {LongRole, "long"}};
}

QString MarkdownBlocks::plain(QString md)
{
    if (md.contains(QLatin1Char('\r')))
        md.replace(QLatin1String("\r\n"), QLatin1String("\n"));
    return md;
}

void MarkdownBlocks::setText(const QString &given)
{
    const QString t = plain(given);
    if (t == m_text)
        return;
    const QString was = m_text;
    m_text = t;
    if (m_html) {
        refresh();
    } else {
        // the first letter that differs, and the part before the last one
        // that begins at or before it: what comes before that part is the
        // same, and so is where that part begins (a part's end and kind
        // are said by what follows it up to the next part's start, which
        // is before the change)
        const qsizetype n = qMin(was.size(), t.size());
        qsizetype p = 0;
        const QChar *a = was.constData(), *b = t.constData();
        while (p < n && a[p] == b[p])
            p++;
        int k = -1;
        for (int i = count() - 1; i >= 0; i--)
            if (m_parts[size_t(i)].start <= p) {
                k = i;
                break;
            }
        const int keep = qMax(0, k - 1);
        const qsizetype from = k >= 1 ? m_parts[size_t(keep)].start : 0;
        m_recut = int(t.size() - from);
        m_touched = 0;
        fill(keep, cut(t, from, false));
    }
    emit textChanged();
}

void MarkdownBlocks::setHtml(bool on)
{
    if (on == m_html)
        return;
    m_html = on;
    refresh();
    emit htmlChanged();
    emit textChanged();
}

void MarkdownBlocks::setBudget(PictureBudget *b)
{
    if (b == m_budget)
        return;
    m_budget = b;
    emit budgetChanged();
}

void MarkdownBlocks::refresh()
{
    m_recut = int(m_text.size());
    m_touched = 0;
    const std::vector<Part> now = cut(m_text, 0, m_html);
    if (!m_html) {
        fill(0, now);
        return;
    }
    // A paragraph about to change or go is emptied first, so it gives back
    // what it drew of the page's pictures before any other takes; and once
    // some were refused, every paragraph from the first change on is laid
    // out again, so the room goes to the first ones. What nothing refused
    // before may refuse now (an earlier paragraph grown while a later one
    // kept its share): then the paragraphs from the first change are laid
    // out once more, in order.
    const bool all = m_budget && m_budget->refused() > 0;
    int first = 0;
    while (first < count() && size_t(first) < now.size() && m_parts[size_t(first)].code == now[size_t(first)].code
           && m_parts[size_t(first)].text == now[size_t(first)].text)
        first++;
    empty(first, now, all);
    fill(0, now);
    if (!all && m_budget && m_budget->refused() > 0) {
        empty(first, now, true);
        fill(0, now);
    }
}

void MarkdownBlocks::empty(int from, const std::vector<Part> &now, bool all)
{
    for (int i = from; i < count(); i++) {
        Part &was = m_parts[size_t(i)];
        const Part *p = size_t(i) < now.size() ? &now[size_t(i)] : nullptr;
        if (!was.code && (all || !p || p->code || was.text != p->text) && !was.text.isEmpty()) {
            was.text.clear();
            emit dataChanged(index(i), index(i), {TextRole});
        }
    }
}

void MarkdownBlocks::fill(int at, const std::vector<Part> &now)
{
    const int was = count();
    const int want = at + int(now.size());
    for (int i = 0; i < int(now.size()); i++) {
        const int row = at + i;
        const Part &p = now[size_t(i)];
        if (row >= count()) {
            // the rest are new: added in one go
            beginInsertRows({}, row, want - 1);
            m_parts.insert(m_parts.end(), now.begin() + i, now.end());
            endInsertRows();
            m_touched += want - row;
            break;
        }
        Part &old = m_parts[size_t(row)];
        // (the kind first: a part turned to code is made again as code,
        // not filled in as prose a moment)
        if (old.code != p.code) {
            beginRemoveRows({}, row, row);
            m_parts.erase(m_parts.begin() + row);
            endRemoveRows();
            beginInsertRows({}, row, row);
            m_parts.insert(m_parts.begin() + row, p);
            endInsertRows();
            m_touched++;
            continue;
        }
        QList<int> roles;
        if (old.text != p.text) {
            old.text = p.text;
            roles << TextRole;
        }
        if (old.lang != p.lang) {
            old.lang = p.lang;
            roles << LangRole;
        }
        if (old.long_ != p.long_) {
            old.long_ = p.long_;
            roles << LongRole;
        }
        old.start = p.start;
        if (!roles.isEmpty()) {
            emit dataChanged(index(row), index(row), roles);
            m_touched++;
        }
    }
    if (count() > want) {
        m_touched += count() - want;
        beginRemoveRows({}, want, count() - 1);
        m_parts.erase(m_parts.begin() + want, m_parts.end());
        endRemoveRows();
    }
    if (count() != was)
        emit countChanged();
}
