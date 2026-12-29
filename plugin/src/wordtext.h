// plugin/src/wordtext.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QList>
#include <QString>
#include <QStringList>

#include <algorithm>
#include <utility>
#include <vector>

// The tokens of a text, a light scan for finding what a word is written in
// (worddocs.h): names, numbers, strings, comments and marks, with
// JavaScript's templates and regular expressions, Python's and Nix's
// strings, Lua's and CMake's long brackets and the shell's words.
// (in the header: worddocs.cpp and codewithin.cpp include it)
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
        m_nix = languageId == QLatin1String("nix");
        m_lua = languageId == QLatin1String("lua");
        m_go = languageId == QLatin1String("go");
        m_cmake = languageId == QLatin1String("cmake");
        m_sql = languageId == QLatin1String("sql");
        m_sharp = languageId == QLatin1String("csharp");
        m_basic = languageId == QLatin1String("vb");
        m_rust = languageId == QLatin1String("rust");
        if (languageId == QLatin1String("shellscript"))
            shell(0, text.size(), QChar());
        else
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
    int start(int i) const { return i < 0 || i >= size() ? -1 : m_tokens[size_t(i)].start; }
    int end(int i) const { return i < 0 || i >= size() ? -1 : m_tokens[size_t(i)].end(); }
    // nothing stands between the token and the one after it
    bool touches(int i) const { return i >= 0 && i + 1 < size() && end(i) == start(i + 1); }
    // a line ends between the token and the one before it (one that ends
    // in a backslash goes on)
    bool beginsLine(int i) const
    {
        if (i <= 0)
            return true;
        for (int k = end(i - 1); k < start(i); ++k) {
            if (m_text.at(k) == u'\n' && (k == 0 || m_text.at(k - 1) != u'\\'))
                return true;
        }
        return false;
    }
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

    // Lua's [[ ]] and [==[ ]==], CMake's too: the end of one begun at i, or
    // -1 when none begins there
    qsizetype longBracket(qsizetype i) const
    {
        const qsizetype n = m_text.size();
        if (i >= n || m_text.at(i) != u'[')
            return -1;
        qsizetype k = i + 1;
        while (k < n && m_text.at(k) == u'=')
            ++k;
        if (k >= n || m_text.at(k) != u'[')
            return -1;
        const QString close = u']' + QString(k - i - 1, u'=') + u']';
        const qsizetype end = m_text.indexOf(close, k + 1);
        return end < 0 ? n : end + close.size();
    }

    // to the end of a run with no escapes in it
    qsizetype raw(qsizetype i, QChar close) const
    {
        const qsizetype end = m_text.indexOf(close, i + 1);
        return end < 0 ? m_text.size() : end + 1;
    }

    // a comment begun at i ends there, or -1 when none begins
    qsizetype comment(qsizetype i, qsizetype n) const
    {
        const QChar c = m_text.at(i);
        const QChar next = i + 1 < n ? m_text.at(i + 1) : QChar();
        const bool hash = m_python || m_nix || m_cmake, dashes = m_lua || m_sql;
        if (m_basic) {
            if (c != u'\'')
                return -1;
            const qsizetype end = m_text.indexOf(u'\n', i);
            return end < 0 ? n : std::min(end, n);
        }
        if (m_cmake && c == u'#') {
            if (const qsizetype end = longBracket(i + 1); end >= 0)
                return std::min(end, n);
        }
        if (m_lua && c == u'-' && next == u'-') {
            if (const qsizetype end = longBracket(i + 2); end >= 0)
                return std::min(end, n);
        }
        if (hash ? c == u'#' : dashes ? (c == u'-' && next == u'-') : (c == u'/' && next == u'/')) {
            const qsizetype end = m_text.indexOf(u'\n', i);
            return end < 0 ? n : std::min(end, n);
        }
        if (!m_python && !m_cmake && !m_lua && c == u'/' && next == u'*') {
            const qsizetype end = m_text.indexOf(QLatin1String("*/"), i + 2);
            return end < 0 ? n : std::min(end + 2, n);
        }
        return -1;
    }

    // a string with code in its ${ }, begun at i: JavaScript's template,
    // Nix's "..." and (`indented`) its two single quotes. Its words are
    // strings, what is in ${ } is code. The place after it is given.
    qsizetype templated(qsizetype i, qsizetype n, bool indented)
    {
        const QChar close = m_text.at(i);
        qsizetype from = i;
        i += indented ? 2 : 1;
        const auto next = [&](qsizetype by) { return i + by < n ? m_text.at(i + by) : QChar(); };
        while (i < n) {
            const QChar c = m_text.at(i);
            if (indented && c == u'\'' && next(1) == u'\'') {
                // (three quotes, or two before a $ or a backslash: escaped)
                if (next(2) == u'\'' || next(2) == u'$')
                    i += 3;
                else if (next(2) == u'\\')
                    i += 4;
                else
                    break;
            } else if (!indented && c == close) {
                break;
            } else if ((!indented && c == u'\\') || (m_nix && c == u'$' && next(1) == u'$')) {
                i += 2;
            } else if (c == u'$' && next(1) == u'{' && m_depth < MaxDepth) {
                add(String, from, i);
                add(Mark, i, i + 2);
                ++m_depth;
                i = scan(i + 2, n, true);
                --m_depth;
                from = i;
                if (i < n) {
                    add(Mark, i, i + 1);
                    from = ++i;
                }
            } else {
                ++i;
            }
        }
        i = std::min(i + (indented ? 2 : 1), n);
        add(String, std::min(from, i), i);
        return i;
    }

    // C#'s and Visual Basic's strings, with what stands before the quote:
    // "..", @"..", $"..{code}..", and C#'s raw ones (three quotes or more)
    qsizetype netString(qsizetype i, qsizetype n)
    {
        qsizetype from = i;
        int holes = 0;
        bool verbatim = m_basic;
        for (; i < n && (m_text.at(i) == u'$' || m_text.at(i) == u'@'); ++i) {
            holes += m_text.at(i) == u'$';
            verbatim = verbatim || m_text.at(i) == u'@';
        }
        qsizetype quotes = 0;
        while (i + quotes < n && m_text.at(i + quotes) == u'"')
            ++quotes;
        if (quotes == 0) {
            add(Mark, from, i);
            return i;
        }
        const bool raw = m_sharp && quotes >= 3;
        const QString close(raw ? quotes : 1, u'"');
        i += close.size();
        while (i < n) {
            const QChar c = m_text.at(i);
            const QChar next = i + 1 < n ? m_text.at(i + 1) : QChar();
            if (c == u'"' && raw) {
                if (QStringView(m_text).mid(i, close.size()) == close)
                    break;
                ++i;
            } else if (c == u'"') {
                if (!verbatim || next != u'"')
                    break;
                i += 2;
            } else if (c == u'\\' && !verbatim && !raw) {
                i += 2;
            } else if (c == u'\n' && !verbatim && !raw) {
                // (one never closed)
                add(String, from, i);
                return i;
            } else if (c == u'{' && holes == 1 && next == u'{') {
                i += 2;
            } else if (c == u'{' && holes == 1 && m_depth < MaxDepth) {
                add(String, from, i);
                add(Mark, i, i + 1);
                ++m_depth;
                i = scan(i + 1, n, true);
                --m_depth;
                from = i;
                if (i < n) {
                    add(Mark, i, i + 1);
                    from = ++i;
                }
            } else {
                ++i;
            }
        }
        i = std::min(i + close.size(), n);
        add(String, std::min(from, i), i);
        return i;
    }

    // ---- the shell's ----

    static bool shellChar(QChar c)
    {
        return c.isLetterOrNumber() || c == u'_' || c == u'-' || c == u'.' || c == u'/' || c == u'+' || c == u':' || c == u'~'
               || c == u'%' || c == u'@';
    }
    static bool special(QChar c)
    {
        return c == u'?' || c == u'#' || c == u'@' || c == u'*' || c == u'!' || c == u'$' || c == u'-' || (c >= u'0' && c <= u'9');
    }
    // a $ at i begins something
    bool expands(qsizetype i, qsizetype n) const
    {
        const QChar next = i + 1 < n ? m_text.at(i + 1) : QChar();
        return next == u'{' || next == u'(' || next == u'_' || next.isLetter() || special(next);
    }

    // what a $ begins: $name and $? are names, with their $; ${ } and $( )
    // hold code
    qsizetype dollar(qsizetype i, qsizetype n)
    {
        const QChar next = m_text.at(i + 1);
        if (next == u'{' || next == u'(') {
            add(Mark, i, i + 2);
            i += 2;
            if (m_depth >= MaxDepth)
                return i;
            if (next == u'{') {
                // (${#list[@]}, ${!name}: the name is after the mark)
                if (i + 1 < n && (m_text.at(i) == u'#' || m_text.at(i) == u'!') && (nameChar(m_text.at(i + 1)) || m_text.at(i + 1) == u'@'))
                    ++i;
                qsizetype k = i;
                while (k < n && (m_text.at(k).isLetterOrNumber() || m_text.at(k) == u'_'))
                    ++k;
                if (k == i && k < n && special(m_text.at(k)))
                    ++k;
                if (k > i)
                    add(Name, i, k);
                i = k;
            }
            const QChar close = next == u'{' ? u'}' : u')';
            ++m_depth;
            i = shell(i, n, close);
            --m_depth;
            if (i < n) {
                add(Mark, i, i + 1);
                ++i;
            }
            return i;
        }
        qsizetype k = i + 2;
        while (!special(next) && k < n && (m_text.at(k).isLetterOrNumber() || m_text.at(k) == u'_'))
            ++k;
        add(Name, i, k);
        return k;
    }

    // "...": its words are a string, its expansions are not
    qsizetype doubleQuoted(qsizetype i, qsizetype n)
    {
        qsizetype from = i++;
        while (i < n && m_text.at(i) != u'"') {
            if (m_text.at(i) == u'\\') {
                i += 2;
            } else if (m_text.at(i) == u'$' && expands(i, n)) {
                add(String, from, i);
                i = from = dollar(i, n);
            } else {
                ++i;
            }
        }
        i = std::min(i + 1, n);
        add(String, std::min(from, i), i);
        return i;
    }

    // the word that ends a here document, after its << at i
    qsizetype hereWord(qsizetype i, qsizetype n)
    {
        // (in ((1 << n)) it is a shift; looked for no further back than a
        // line is long)
        const qsizetype near = std::max<qsizetype>(0, i - 300);
        const QStringView before = QStringView(m_text).mid(near, i - near);
        if (before.mid(before.lastIndexOf(u'\n') + 1).contains(QLatin1String("((")))
            return i + 2;
        qsizetype k = i + 2;
        const bool tabs = k < n && m_text.at(k) == u'-';
        if (tabs)
            ++k;
        while (k < n && (m_text.at(k) == u' ' || m_text.at(k) == u'\t'))
            ++k;
        QString word;
        while (k < n && (nameChar(m_text.at(k)) || m_text.at(k) == u'\'' || m_text.at(k) == u'"' || m_text.at(k) == u'\\' || m_text.at(k) == u'-')) {
            if (nameChar(m_text.at(k)) || m_text.at(k) == u'-')
                word += m_text.at(k);
            ++k;
        }
        if (word.isEmpty())
            return i + 2;
        m_here.append({word, tabs});
        return k;
    }

    // the here documents asked for on the line that ends at i
    qsizetype hereTexts(qsizetype i, qsizetype n)
    {
        for (const auto &[word, tabs] : std::as_const(m_here)) {
            const qsizetype from = i;
            while (i < n) {
                qsizetype end = m_text.indexOf(u'\n', i);
                if (end < 0 || end > n)
                    end = n;
                QStringView line = QStringView(m_text).mid(i, end - i);
                while (tabs && line.startsWith(u'\t'))
                    line = line.mid(1);
                i = std::min(end + 1, n);
                if (line == word) {
                    // (its newline ends the command: left to be seen)
                    i = end;
                    break;
                }
            }
            add(String, from, i);
        }
        m_here.clear();
        return i;
    }

    // the shell's tokens from i to n, or to the mark that ends a ${ } or
    // $( ). A word is a name whatever is in it (-f, ./run, a-b).
    qsizetype shell(qsizetype i, qsizetype n, QChar until)
    {
        int open = 0;
        while (i < n) {
            const QChar c = m_text.at(i);
            const QChar next = i + 1 < n ? m_text.at(i + 1) : QChar();
            const QChar last = i > 0 ? m_text.at(i - 1) : QChar(u'\n');
            if (!until.isNull() && c == until && open == 0)
                return i;
            if (c == u'\n' && !m_here.isEmpty()) {
                i = hereTexts(i + 1, n);
            } else if (c.isSpace()) {
                ++i;
            } else if (c == u'\\') {
                i += 2;
            } else if (c == u'#' && until != u'}' && (last.isSpace() || last == u';' || last == u'(' || last == u')')) {
                const qsizetype end = m_text.indexOf(u'\n', i);
                const qsizetype to = end < 0 ? n : std::min(end, n);
                add(Comment, i, to);
                i = to;
            } else if (c == u'\'') {
                const qsizetype to = std::min(raw(i, c), n);
                add(String, i, to);
                i = to;
            } else if (c == u'"') {
                i = doubleQuoted(i, n);
            } else if (c == u'$' && next == u'\'') {
                const qsizetype to = std::min(quoted(i + 1, u"'", true), n);
                add(String, i, to);
                i = to;
            } else if (c == u'$' && expands(i, n)) {
                i = dollar(i, n);
            } else if (c == u'<' && next == u'<' && (i + 2 >= n || m_text.at(i + 2) != u'<')) {
                add(Mark, i, i + 2);
                i = hereWord(i, n);
            } else if (c == u'<' && next == u'<') {
                add(Mark, i, i + 3);
                i += 3;
            } else if (shellChar(c)) {
                qsizetype k = i + 1;
                while (k < n && shellChar(m_text.at(k)))
                    ++k;
                add(Name, i, k);
                i = k;
            } else {
                // [[ ]] [ ] { } ! standing alone are words of the shell's
                const bool pair = (c == u'[' || c == u']') && next == c;
                const qsizetype to = i + (pair ? 2 : 1);
                const QChar after = to < n ? m_text.at(to) : QChar(u'\n');
                const bool begins = c == u'[' || c == u'{' || c == u'!', ends = c == u']' || c == u'}';
                const bool alone = (begins && after.isSpace()) || (ends && last.isSpace());
                if (alone && until != u'}') {
                    add(Name, i, to);
                    i = to;
                } else {
                    if (c == u'(' && until == u')')
                        ++open;
                    else if (c == u')' && until == u')')
                        --open;
                    add(Mark, i, i + 1);
                    ++i;
                }
            }
        }
        return std::min(i, n);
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
            if (const qsizetype to = comment(i, n); to >= 0) {
                add(Comment, i, to);
                i = to;
                continue;
            }
            if (m_nix && (c == u'"' || (c == u'\'' && next == c))) {
                i = templated(i, n, c == u'\'');
                continue;
            }
            if (m_lua || m_cmake) {
                if (const qsizetype to = longBracket(i); to >= 0) {
                    add(String, i, std::min(to, n));
                    i = std::min(to, n);
                    continue;
                }
            }
            if ((m_sharp || m_basic) && (c == u'"' || ((c == u'$' || c == u'@') && (next == u'"' || next == u'$' || next == u'@')))) {
                i = netString(i, n);
                continue;
            }
            // (SQL's "name" and `name` are names, never its words)
            if ((m_go && c == u'`') || (m_sql && (c == u'\'' || c == u'"' || c == u'`'))) {
                const qsizetype to = std::min(raw(i, c), n);
                add(String, i, to);
                i = to;
                continue;
            }
            if (c == u'"' || (c == u'\'' && !m_nix && !m_cmake)) {
                qsizetype to;
                if (m_python && i + 2 < n && next == c && m_text.at(i + 2) == c) {
                    to = quoted(i, QString(3, c), true);
                } else if (c == u'\'' && m_lang == QLatin1String("rust")
                           && !(next == u'\\' || (i + 2 < n && m_text.at(i + 2) == u'\''))) {
                    // a lifetime ('a), not a character
                    to = i + 1;
                } else {
                    to = quoted(i, QString(c), m_cmake || m_lang == QLatin1String("rust"));
                }
                add(to == i + 1 ? Mark : String, i, to);
                i = to;
                continue;
            }
            if (m_js && c == u'`') {
                i = templated(i, n, false);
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
            const bool noDollar = m_nix || m_lua || m_go || m_cmake || m_sql || m_sharp || m_basic;
            if (nameStart(c) && !(noDollar && c == u'$')) {
                qsizetype k = i + 1;
                // (a macro's `$x:expr$(...)`: the $ begins the next)
                while (k < n && ((nameChar(m_text.at(k)) && !(m_rust && m_text.at(k) == u'$')) || (m_nix && (m_text.at(k) == u'-' || m_text.at(k) == u'\''))))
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
    bool m_nix = false, m_lua = false, m_go = false, m_cmake = false, m_sql = false, m_sharp = false, m_basic = false, m_rust = false;
    // ${ } in ${ } in ...: no deeper than this
    static constexpr int MaxDepth = 64;
    int m_depth = 0;
    // the here documents to come: the word that ends each, and whether tabs
    // before it do not count
    QList<std::pair<QString, bool>> m_here;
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
