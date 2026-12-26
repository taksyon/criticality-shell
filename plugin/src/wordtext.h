// plugin/src/wordtext.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QString>
#include <QStringList>

#include <vector>

// The tokens of a text, a light scan for finding what a word is written in
// (worddocs.h): names, numbers, strings, comments and marks, with
// JavaScript's templates and regular expressions and Python's strings.
// (in the header: worddocs.cpp alone includes it)
namespace criticality::words {

enum Kind { Name, Number, String, Regex, Comment, Mark };

struct Token
{
    Kind kind;
    int start;
    int length;
    int end() const { return start + length; }
};

inline bool nameStart(QChar c)
{
    return c.isLetter() || c == u'_' || c == u'$';
}
inline bool nameChar(QChar c)
{
    return c.isLetterOrNumber() || c == u'_' || c == u'$';
}

class Text
{
public:
    Text(const QString &text, const QString &languageId) : m_text(text), m_lang(languageId)
    {
        m_python = languageId == QLatin1String("python");
        m_js = languageId == QLatin1String("qml") || languageId.startsWith(QLatin1String("javascript"))
               || languageId.startsWith(QLatin1String("typescript"));
        scan(0, text.size(), false);
    }

    const std::vector<Token> &tokens() const { return m_tokens; }
    int size() const { return int(m_tokens.size()); }
    QStringView at(int i) const
    {
        if (i < 0 || i >= size())
            return QStringView();
        const Token &t = m_tokens[size_t(i)];
        return QStringView(m_text).mid(t.start, t.length);
    }
    Kind kind(int i) const { return i < 0 || i >= size() ? Mark : m_tokens[size_t(i)].kind; }
    bool is(int i, const char *mark) const { return i >= 0 && i < size() && at(i) == QLatin1String(mark); }
    bool isName(int i) const { return i >= 0 && i < size() && kind(i) == Name; }
    // the token over a place, -1 for none
    int over(int pos) const
    {
        const auto it = std::upper_bound(m_tokens.begin(), m_tokens.end(), pos,
                                         [](int p, const Token &t) { return p < t.start; });
        if (it == m_tokens.begin())
            return -1;
        const Token &t = *(it - 1);
        return pos < t.end() ? int(it - m_tokens.begin()) - 1 : -1;
    }

private:
    void add(Kind k, qsizetype from, qsizetype to) { m_tokens.push_back({k, int(from), int(to - from)}); }

    // to the end of a quoted run begun at i: a line at most, unless it is
    // `long` (three quotes, a template)
    qsizetype quoted(qsizetype i, QStringView close, bool lines) const
    {
        const qsizetype n = m_text.size();
        i += close.size();
        while (i < n) {
            const QChar c = m_text.at(i);
            if (c == u'\\') {
                i += 2;
                continue;
            }
            if (c == u'\n' && !lines)
                return i;
            if (QStringView(m_text).mid(i, close.size()) == close)
                return i + close.size();
            ++i;
        }
        return n;
    }

    // a `/` begins a regular expression where a value may stand
    bool valueNext() const
    {
        if (m_tokens.empty())
            return true;
        const Token &t = m_tokens.back();
        const QStringView s = QStringView(m_text).mid(t.start, t.length);
        if (t.kind == Name)
            return s == u"return" || s == u"typeof" || s == u"case" || s == u"in" || s == u"of";
        if (t.kind != Mark)
            return false;
        return s != u")" && s != u"]" && s != u"}";
    }

    // the tokens from i to n; in a template's ${ }, to the brace that ends it
    qsizetype scan(qsizetype i, qsizetype n, bool nested)
    {
        int depth = 0;
        while (i < n) {
            const QChar c = m_text.at(i);
            const QChar next = i + 1 < n ? m_text.at(i + 1) : QChar();
            if (c.isSpace()) {
                ++i;
                continue;
            }
            if (m_python ? c == u'#' : (c == u'/' && next == u'/')) {
                const qsizetype end = m_text.indexOf(u'\n', i);
                const qsizetype to = end < 0 ? n : end;
                add(Comment, i, to);
                i = to;
                continue;
            }
            if (!m_python && c == u'/' && next == u'*') {
                const qsizetype end = m_text.indexOf(QLatin1String("*/"), i + 2);
                const qsizetype to = end < 0 ? n : end + 2;
                add(Comment, i, to);
                i = to;
                continue;
            }
            if (c == u'"' || c == u'\'') {
                qsizetype to;
                if (m_python && i + 2 < n && next == c && m_text.at(i + 2) == c) {
                    to = quoted(i, QString(3, c), true);
                } else if (c == u'\'' && m_lang == QLatin1String("rust")
                           && !(next == u'\\' || (i + 2 < n && m_text.at(i + 2) == u'\''))) {
                    // a lifetime ('a), not a character
                    to = i + 1;
                } else {
                    to = quoted(i, QString(c), m_lang == QLatin1String("rust"));
                }
                add(to == i + 1 ? Mark : String, i, to);
                i = to;
                continue;
            }
            if (m_js && c == u'`') {
                // a template: its words are a string, what is in ${ } is code
                qsizetype from = i;
                ++i;
                while (i < n && m_text.at(i) != u'`') {
                    if (m_text.at(i) == u'\\') {
                        i += 2;
                    } else if (m_text.at(i) == u'$' && i + 1 < n && m_text.at(i + 1) == u'{') {
                        add(String, from, i);
                        add(Mark, i, i + 2);
                        i = scan(i + 2, n, true);
                        from = i;
                        if (i < n) {
                            add(Mark, i, i + 1);
                            from = ++i;
                        }
                    } else {
                        ++i;
                    }
                }
                i = std::min(i + 1, n);
                add(String, std::min(from, i), i);
                continue;
            }
            if (m_js && c == u'/' && valueNext()) {
                qsizetype k = i + 1;
                bool set = false;
                while (k < n && m_text.at(k) != u'\n' && (set || m_text.at(k) != u'/')) {
                    if (m_text.at(k) == u'\\')
                        ++k;
                    else if (m_text.at(k) == u'[')
                        set = true;
                    else if (m_text.at(k) == u']')
                        set = false;
                    ++k;
                }
                if (k < n && m_text.at(k) == u'/') {
                    ++k;
                    while (k < n && m_text.at(k).isLetter())
                        ++k;
                    add(Regex, i, k);
                    i = k;
                    continue;
                }
            }
            if (nameStart(c)) {
                qsizetype k = i + 1;
                while (k < n && nameChar(m_text.at(k)))
                    ++k;
                // (r"...", b'...', f"""...""": the letters are the string's)
                if (m_python && k - i <= 2 && k < n && (m_text.at(k) == u'"' || m_text.at(k) == u'\'')) {
                    i = k;
                    continue;
                }
                add(Name, i, k);
                i = k;
                continue;
            }
            if (c.isDigit()) {
                qsizetype k = i + 1;
                while (k < n && (nameChar(m_text.at(k)) || (m_text.at(k) == u'.' && k + 1 < n && m_text.at(k + 1).isDigit())))
                    ++k;
                add(Number, i, k);
                i = k;
                continue;
            }
            if (nested) {
                if (c == u'{')
                    ++depth;
                else if (c == u'}' && depth-- == 0)
                    return i;
            }
            const bool pair = (c == u'=' && next == u'>') || (c == u':' && next == u':') || (c == u'?' && next == u'.')
                              || (c == u'-' && next == u'>');
            add(Mark, i, i + (pair ? 2 : 1));
            i += pair ? 2 : 1;
        }
        return i;
    }

    QString m_text;
    QString m_lang;
    bool m_python = false;
    bool m_js = false;
    std::vector<Token> m_tokens;
};

// the names before the one at i, joined by dots: ["os", "path"] of
// os.path.join; `literal` says what the chain begins with when it is not a
// name ("" a name, "string", "array", "regex", "number", "?" something else)
inline QStringList chainBefore(const Text &t, int i, QString *literal)
{
    QStringList out;
    literal->clear();
    while (t.is(i - 1, ".") || t.is(i - 1, "?.")) {
        const int b = i - 2;
        if (t.isName(b)) {
            out.prepend(t.at(b).toString());
            i = b;
            continue;
        }
        const Kind k = t.kind(b);
        *literal = b < 0                ? QStringLiteral("?")
                   : k == String        ? QStringLiteral("string")
                   : k == Regex         ? QStringLiteral("regex")
                   : k == Number        ? QStringLiteral("number")
                                        : QStringLiteral("?");
        if (t.is(b, "]")) {
            // [1, 2].map: an array; xs[0].map: who knows
            int depth = 0, k2 = b;
            for (; k2 >= 0; --k2) {
                if (t.is(k2, "]"))
                    ++depth;
                else if (t.is(k2, "[") && --depth == 0)
                    break;
            }
            if (!t.isName(k2 - 1) && !t.is(k2 - 1, ")") && !t.is(k2 - 1, "]"))
                *literal = QStringLiteral("array");
        }
        break;
    }
    return out;
}

} // namespace criticality::words
