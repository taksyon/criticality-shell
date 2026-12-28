// plugin/src/codefunctions.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codefunctions.h"

#include <QHash>
#include <QVarLengthArray>
#include <KSyntaxHighlighting/Theme>

namespace {

using Theme = KSyntaxHighlighting::Theme;

enum Rule : quint32 {
    Call = 1 << 0, // name(
    Gap = 1 << 1, // name (, as some write C
    Angle = 1 << 2, // name<T>(, name::<T>(
    Square = 1 << 3, // name[T](
    Arrow = 1 << 4, // name = (a) =>, name: a =>
    Capture = 1 << 5, // name = [](
    Trailing = 1 << 6, // x.name {
    Bare = 1 << 7, // name "text", name { }
    Marks = 1 << 8, // name!( and name?(
    Methods = 1 << 9, // the Attribute style is a method's
    Php = 1 << 10,
    Sql = 1 << 11,
    Pointer = 1 << 12, // the other style counts only after ->
    Nix = 1 << 13,
    Handlers = 1 << 14, // onName: is a handler, whatever it is given
};

struct Language {
    quint32 rules;
    int over = 0;
};

const Language *languageOf(const QString &name)
{
    constexpr quint32 c = Call | Gap;
    constexpr quint32 cpp = Call | Gap | Angle | Capture;
    constexpr quint32 js = Call | Angle | Arrow;
    static const QHash<QString, Language> languages{
        {QStringLiteral("C"), {c}},
        {QStringLiteral("ANSI C89"), {c}},
        {QStringLiteral("C++"), {cpp}},
        {QStringLiteral("ISO C++"), {cpp}},
        {QStringLiteral("Objective-C"), {c}},
        {QStringLiteral("Objective-C++"), {cpp}},
        {QStringLiteral("OpenCL"), {c}},
        {QStringLiteral("SystemC"), {cpp}},
        {QStringLiteral("GLSL"), {c}},
        {QStringLiteral("WGSL"), {Call}},
        {QStringLiteral("Cg"), {c}},
        {QStringLiteral("OpenSCAD"), {Call}},
        {QStringLiteral("C#"), {Call | Angle | Arrow}},
        {QStringLiteral("D"), {Call}},
        {QStringLiteral("Dart"), {Call | Angle}},
        {QStringLiteral("Go"), {Call | Square}},
        {QStringLiteral("Groovy"), {Call | Trailing}},
        {QStringLiteral("Hare"), {Call}},
        {QStringLiteral("Haxe"), {Call | Angle}},
        {QStringLiteral("Java"), {Call}},
        {QStringLiteral("Kotlin"), {Call | Angle | Trailing}},
        {QStringLiteral("Nim"), {Call}},
        {QStringLiteral("Odin"), {Call}},
        {QStringLiteral("Protobuf"), {Call}},
        {QStringLiteral("Rust"), {Call | Angle, Theme::Preprocessor}},
        {QStringLiteral("Scala"), {Call | Square}},
        {QStringLiteral("Slint"), {Call}},
        {QStringLiteral("Solidity"), {Call}},
        {QStringLiteral("Swift"), {Call | Angle}},
        {QStringLiteral("V"), {Call}},
        {QStringLiteral("Vala"), {Call | Gap | Angle}},
        {QStringLiteral("Zig"), {Call}},
        {QStringLiteral("Crystal"), {Call | Marks}},
        {QStringLiteral("Elixir"), {Call | Marks}},
        {QStringLiteral("Julia"), {Call | Marks}},
        {QStringLiteral("Gleam"), {Call}},
        {QStringLiteral("Erlang"), {Call}},
        {QStringLiteral("AWK"), {Call}},
        {QStringLiteral("Godot"), {Call}},
        {QStringLiteral("JavaScript"), {js, Theme::DataType}},
        {QStringLiteral("JavaScript React (JSX)"), {js, Theme::DataType}},
        {QStringLiteral("TypeScript"), {js, Theme::DataType}},
        {QStringLiteral("TypeScript React (TSX)"), {js, Theme::DataType}},
        {QStringLiteral("QML"), {js | Handlers, Theme::DataType}},
        {QStringLiteral("Lua"), {Call | Bare, Theme::Variable}},
        {QStringLiteral("Perl"), {Call | Pointer, Theme::DataType}},
        {QStringLiteral("PHP (HTML)"), {Call | Php}},
        {QStringLiteral("Python"), {Call | Square}},
        {QStringLiteral("R Script"), {Call}},
        {QStringLiteral("Ruby"), {Call | Marks | Methods}},
        {QStringLiteral("Meson"), {Call}},
        {QStringLiteral("GN"), {Call}},
        {QStringLiteral("QMake"), {Call}},
        {QStringLiteral("Starlark"), {Call}},
        {QStringLiteral("SQL"), {Call | Sql}},
        {QStringLiteral("SQL (MySQL)"), {Call | Sql}},
        {QStringLiteral("SQL (Oracle)"), {Call | Sql}},
        {QStringLiteral("SQL (PostgreSQL)"), {Call | Sql}},
        {QStringLiteral("Nix"), {Nix, Theme::Variable}},
    };
    const auto it = languages.constFind(name);
    return it == languages.cend() ? nullptr : &it.value();
}

// how far a look ahead goes for the end of `<...>` or `(...)`
constexpr int kReach = 200;

bool startsName(QChar c)
{
    return c.isLetter() || c == u'_' || c == u'$';
}

bool inName(QChar c, bool nix)
{
    return c.isLetterOrNumber() || c == u'_' || c == u'$' || (nix && (c == u'-' || c == u'\''));
}

bool isAny(QStringView word, std::initializer_list<QStringView> words)
{
    for (const QStringView w : words) {
        if (word == w)
            return true;
    }
    return false;
}

// the word a function is defined with
bool defines(QStringView word)
{
    return isAny(word, {u"def", u"defp", u"defmacro", u"fn", u"func", u"fun", u"function", u"sub", u"proc", u"macro"});
}

// a type is defined with it: the bracket after its name is no call
bool definesType(QStringView word)
{
    return isAny(word, {u"class", u"struct", u"enum", u"union", u"trait", u"interface", u"record", u"object", u"impl",
                        u"message", u"type", u"extension"});
}

struct Reader {
    QStringView line;
    const QList<quint8> &styles;

    int size() const { return int(line.size()); }
    QChar at(int i) const { return i >= 0 && i < line.size() ? line[i] : QChar(); }
    int style(int i) const { return i >= 0 && i < styles.size() ? styles[i] : 0; }
    int skip(int i) const
    {
        while (i < line.size() && line[i].isSpace())
            ++i;
        return i;
    }
    bool keyword(int i) const
    {
        const int s = style(i);
        return s == Theme::Keyword || s == Theme::ControlFlow;
    }
    // text no bracket of the code is in
    bool quoted(int i) const
    {
        const int s = style(i);
        return s == Theme::String || s == Theme::VerbatimString || s == Theme::Char || s == Theme::SpecialString
            || s == Theme::SpecialChar || s == Theme::Comment;
    }
    // the place after the bracket that closes the one at `i`, or -1. With
    // `types` only what a list of types is written with may be inside, so
    // `a < b && c > (d)` is no `a<...>(`.
    int past(int i, QChar open, QChar close, bool types) const
    {
        int depth = 0;
        const int end = int(qMin<qsizetype>(line.size(), i + kReach));
        for (; i < end; ++i) {
            const QChar c = line[i];
            if (quoted(i)) {
                if (types)
                    return -1;
                continue;
            }
            if (c == open)
                ++depth;
            else if (c == close && !(close == u'>' && (at(i - 1) == u'-' || at(i - 1) == u'='))) {
                if (--depth == 0)
                    return i + 1;
            } else if (types && (c == u';' || c == u'|' || c == u'{' || c == u'+' || (c == u'&' && at(i + 1) == u'&')))
                return -1;
        }
        return -1;
    }
    // `(a) =>`, `a =>` or `async a =>` from `i`
    bool arrow(int i) const
    {
        if (line.sliced(i).startsWith(u"async") && !inName(at(i + 5), false))
            i = skip(i + 5);
        if (at(i) == u'(') {
            i = past(i, u'(', u')', false);
            if (i < 0)
                return false;
            i = skip(i);
            if (at(i) == u':') { // what it gives back
                const int end = qMin(size(), i + kReach);
                while (i < end && !(line[i] == u'=' && at(i + 1) == u'>'))
                    ++i;
            }
        } else if (startsName(at(i))) {
            while (i < size() && inName(line[i], false))
                ++i;
            i = skip(i);
        } else {
            return false;
        }
        return at(i) == u'=' && at(i + 1) == u'>';
    }
    // a function's own word at `i`: `function`, `lambda`, `fn`
    bool functionWord(int i) const
    {
        int end = i;
        while (end < size() && line[end].isLetter())
            ++end;
        const QStringView word = line.sliced(i, end - i);
        return isAny(word, {u"function", u"lambda", u"func", u"fn"}) && style(i) != 0;
    }
};

// Nix has no bracket to go by: a function is a name with a value after it,
// where a value is due ("= f x", "(f x)", "x: f x"), and never in a list,
// where the values just stand beside each other.
void findNix(const Reader &r, QList<CodeFunctions::Span> &out)
{
    const int n = r.size();
    QVarLengthArray<QChar, 32> open;
    QChar before; // the last character of the code, null at the line's start
    bool due = false; // a value is due after a word (then, else, in)
    int i = 0;
    while (i < n) {
        const QChar c = r.line[i];
        if (c.isSpace()) {
            ++i;
            continue;
        }
        if (r.quoted(i)) {
            before = u'"';
            due = false;
            ++i;
            continue;
        }
        if (!startsName(c)) {
            if (c == u'(' || c == u'[' || c == u'{')
                open.append(c);
            else if ((c == u')' || c == u']' || c == u'}') && !open.isEmpty())
                open.removeLast();
            before = c;
            due = false;
            ++i;
            continue;
        }
        // a path of names, a.b.c, and the last name of it
        const int start = i;
        int name = i;
        bool plain = true;
        while (i < n) {
            name = i;
            plain = plain && (r.style(i) == 0 || r.style(i) == Theme::Variable);
            while (i < n && inName(r.line[i], true))
                ++i;
            if (r.at(i) != u'.' || !startsName(r.at(i + 1)))
                break;
            ++i;
        }
        const int end = i;
        if (!plain || r.keyword(start)) {
            due = isAny(r.line.sliced(start, end - start), {u"then", u"else", u"in"});
            before = due ? QChar() : u'a';
            continue;
        }
        const int next = r.skip(end);
        const QChar c2 = r.at(next);
        bool found = false;
        if (c2 == u'=' && r.at(next + 1) != u'=') {
            // name = a: ..., name = { a, b }: ...
            int v = r.skip(next + 1);
            if (r.at(v) == u'{') {
                v = r.past(v, u'{', u'}', false);
                found = v > 0 && (r.at(v) == u':' || r.at(v) == u'@');
            } else if (startsName(r.at(v))) {
                while (v < n && inName(r.line[v], true))
                    ++v;
                found = (r.at(v) == u':' && (v + 1 == n || r.line[v + 1].isSpace())) || r.at(v) == u'@';
            }
        } else if (next > end && next < n && (open.isEmpty() || open.last() != u'[')) {
            const bool word = startsName(c2) && !r.keyword(next);
            const bool value = word || r.quoted(next) || c2.isDigit() || c2 == u'{' || c2 == u'(' || c2 == u'['
                || c2 == u'"' || (c2 == u'\'' && r.at(next + 1) == u'\'') || c2 == u'~'
                || ((c2 == u'.' || c2 == u'/') && (r.at(next + 1) == u'/' || r.at(next + 1) == u'.' || r.at(next + 1).isLetter()));
            if (value) {
                if (due)
                    found = true;
                else if (before.isNull()) {
                    // The line before is unknown, and this may be a list
                    // or an `inherit` running on: only what opens a set or
                    // a bracket is taken for a call.
                    int last = n - 1;
                    while (last > next && r.line[last].isSpace())
                        --last;
                    found = c2 == u'{' || c2 == u'(' || r.line[last] == u'{' || r.line[last] == u'(';
                } else {
                    found = QStringView(u"=(:;+/&|!>").contains(before);
                }
            }
        }
        if (found)
            out.append({name, end - name});
        before = u'a';
        due = false;
    }
}

} // namespace

void CodeFunctions::setLanguage(const QString &definition)
{
    const Language *language = languageOf(definition);
    m_rules = language ? language->rules : 0;
    m_over = language ? language->over : 0;
}

bool CodeFunctions::isMethodStyle(int textStyle) const
{
    return (m_rules & Methods) && textStyle == Theme::Attribute;
}

bool CodeFunctions::isProse(const QString &formatName) const
{
    return (m_rules & Php) && formatName != QLatin1String("PHP Text");
}

void CodeFunctions::find(QStringView line, const QList<quint8> &styles, QList<Span> &out) const
{
    const Reader r{line, styles};
    if (m_rules & Nix) {
        findNix(r, out);
        return;
    }
    const int n = r.size();
    QStringView before; // the word before this one, with only space between
    bool defined = false; // ... and it defines functions
    int i = 0;
    while (i < n) {
        const QChar c = line[i];
        if (!startsName(c)) {
            if (c.isDigit()) { // 1e5(, 0xff(
                while (i < n && inName(line[i], false))
                    ++i;
                before = {};
                defined = false;
                continue;
            }
            if (!c.isSpace()) {
                before = {};
                defined = false;
            }
            ++i;
            continue;
        }
        const int start = i;
        while (i < n && inName(line[i], false))
            ++i;
        const QStringView word = line.sliced(start, i - start);
        const int style = r.style(start);
        const bool named = style == 0
            || (m_over && style == m_over && (!(m_rules & Pointer) || (r.at(start - 1) == u'>' && r.at(start - 2) == u'-')));
        // obj.name = function
        const bool member = (m_rules & Arrow) && style == Theme::Attribute && r.at(start - 1) == u'.';
        if (named || member) {
            int end = i;
            if ((m_rules & Marks) && (r.at(end) == u'!' || r.at(end) == u'?') && (r.at(end + 1) == u'(' || defined))
                ++end;
            const int next = r.skip(end);
            const QChar c2 = r.at(next);
            const bool gap = next > end;
            bool found = defined;
            if (found) {
                // whatever follows
            } else if (c2 == u'(') {
                found = !gap || ((m_rules & Gap) && r.at(next + 1) != u'*');
                if (found && definesType(before))
                    found = false;
                if (found && (m_rules & Sql)
                    && (before.compare(u"into", Qt::CaseInsensitive) == 0 || before.compare(u"table", Qt::CaseInsensitive) == 0
                        || before.compare(u"references", Qt::CaseInsensitive) == 0 || before.compare(u"on", Qt::CaseInsensitive) == 0))
                    found = false;
            } else if ((m_rules & Angle) && !gap && (c2 == u'<' || (c2 == u':' && r.at(next + 1) == u':' && r.at(next + 2) == u'<'))) {
                const int past = r.past(c2 == u'<' ? next : next + 2, u'<', u'>', true);
                found = past > 0 && r.at(past) == u'(' && !definesType(before);
            } else if ((m_rules & Square) && !gap && c2 == u'[' && r.at(next + 1).isLetter() && r.style(next + 1) != 0
                       && !r.quoted(next + 1)) {
                // with a type the language knows inside; else it is an index
                const int past = r.past(next, u'[', u']', true);
                found = past > 0 && r.at(past) == u'(' && !definesType(before);
            } else if ((m_rules & Bare) && (c2 == u'{' || r.style(next) == Theme::String)) {
                found = next < n && c2 != u'.';
            } else if ((m_rules & Trailing) && gap && c2 == u'{') {
                found = r.at(start - 1) == u'.';
            }
            if (!found && ((c2 == u'=' && r.at(next + 1) != u'=' && r.at(next + 1) != u'>') || c2 == u':')) {
                // a name given a function
                const int value = r.skip(next + 1);
                const bool handler = (m_rules & Handlers) && word.startsWith(u"on") && word.size() > 2 && word[2].isUpper();
                if (value < n && !handler) {
                    found = r.functionWord(value) || ((m_rules & Arrow) && r.arrow(value))
                        || ((m_rules & Capture) && c2 == u'=' && line[value] == u'[');
                }
            }
            if (found)
                out.append({start, end - start});
            i = end;
        }
        before = word;
        defined = r.keyword(start) && defines(word);
    }
}
