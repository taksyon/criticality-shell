// plugin/src/cellformula.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "cellformula.h"

#include <QHash>

#include <algorithm>
#include <cmath>
#include <functional>
#include <numbers>
#include <optional>

namespace criticality::cells {

namespace {

constexpr int kDeepest = 100; // brackets in brackets

enum Fn : quint16 {
    FSum, FAverage, FMin, FMax, FCount, FCountA, FCountBlank, FMedian, FStdev, FProduct,
    FRound, FRoundUp, FRoundDown, FInt, FAbs, FSign, FSqrt, FPower, FMod, FExp, FLn, FLog, FLog10,
    FSin, FCos, FTan, FPi,
    FIf, FAnd, FOr, FNot, FIfError, FIsBlank, FIsNumber, FIsError,
    FSumIf, FCountIf, FAverageIf, FVlookup, FIndex, FMatch,
    FLen, FUpper, FLower, FTrim, FLeft, FRight, FMid, FConcat, FValue,
};
struct FnInfo
{
    Fn fn;
    int least, most;
};

const QHash<QString, FnInfo> &functions()
{
    static const QHash<QString, FnInfo> all = {
        {QStringLiteral("SUM"), {FSum, 1, 255}},
        {QStringLiteral("AVERAGE"), {FAverage, 1, 255}},
        {QStringLiteral("MIN"), {FMin, 1, 255}},
        {QStringLiteral("MAX"), {FMax, 1, 255}},
        {QStringLiteral("COUNT"), {FCount, 1, 255}},
        {QStringLiteral("COUNTA"), {FCountA, 1, 255}},
        {QStringLiteral("COUNTBLANK"), {FCountBlank, 1, 1}},
        {QStringLiteral("MEDIAN"), {FMedian, 1, 255}},
        {QStringLiteral("STDEV"), {FStdev, 1, 255}},
        {QStringLiteral("PRODUCT"), {FProduct, 1, 255}},
        {QStringLiteral("ROUND"), {FRound, 1, 2}},
        {QStringLiteral("ROUNDUP"), {FRoundUp, 1, 2}},
        {QStringLiteral("ROUNDDOWN"), {FRoundDown, 1, 2}},
        {QStringLiteral("INT"), {FInt, 1, 1}},
        {QStringLiteral("ABS"), {FAbs, 1, 1}},
        {QStringLiteral("SIGN"), {FSign, 1, 1}},
        {QStringLiteral("SQRT"), {FSqrt, 1, 1}},
        {QStringLiteral("POWER"), {FPower, 2, 2}},
        {QStringLiteral("MOD"), {FMod, 2, 2}},
        {QStringLiteral("EXP"), {FExp, 1, 1}},
        {QStringLiteral("LN"), {FLn, 1, 1}},
        {QStringLiteral("LOG"), {FLog, 1, 2}},
        {QStringLiteral("LOG10"), {FLog10, 1, 1}},
        {QStringLiteral("SIN"), {FSin, 1, 1}},
        {QStringLiteral("COS"), {FCos, 1, 1}},
        {QStringLiteral("TAN"), {FTan, 1, 1}},
        {QStringLiteral("PI"), {FPi, 0, 0}},
        {QStringLiteral("IF"), {FIf, 2, 3}},
        {QStringLiteral("AND"), {FAnd, 1, 255}},
        {QStringLiteral("OR"), {FOr, 1, 255}},
        {QStringLiteral("NOT"), {FNot, 1, 1}},
        {QStringLiteral("IFERROR"), {FIfError, 2, 2}},
        {QStringLiteral("ISBLANK"), {FIsBlank, 1, 1}},
        {QStringLiteral("ISNUMBER"), {FIsNumber, 1, 1}},
        {QStringLiteral("ISERROR"), {FIsError, 1, 1}},
        {QStringLiteral("SUMIF"), {FSumIf, 2, 3}},
        {QStringLiteral("COUNTIF"), {FCountIf, 2, 2}},
        {QStringLiteral("AVERAGEIF"), {FAverageIf, 2, 3}},
        {QStringLiteral("VLOOKUP"), {FVlookup, 3, 4}},
        {QStringLiteral("INDEX"), {FIndex, 2, 3}},
        {QStringLiteral("MATCH"), {FMatch, 2, 3}},
        {QStringLiteral("LEN"), {FLen, 1, 1}},
        {QStringLiteral("UPPER"), {FUpper, 1, 1}},
        {QStringLiteral("LOWER"), {FLower, 1, 1}},
        {QStringLiteral("TRIM"), {FTrim, 1, 1}},
        {QStringLiteral("LEFT"), {FLeft, 1, 2}},
        {QStringLiteral("RIGHT"), {FRight, 1, 2}},
        {QStringLiteral("MID"), {FMid, 3, 3}},
        {QStringLiteral("CONCAT"), {FConcat, 1, 255}},
        {QStringLiteral("CONCATENATE"), {FConcat, 1, 255}},
        {QStringLiteral("VALUE"), {FValue, 1, 1}},
    };
    return all;
}

bool letter(QChar c)
{
    return (c >= u'A' && c <= u'Z') || (c >= u'a' && c <= u'z');
}
bool digit(QChar c)
{
    return c >= u'0' && c <= u'9';
}

// ---- words ------------------------------------------------------------------

struct Word
{
    enum What : quint8 { End, Num, Str, Name, Cell, Columns, Err, Sign, Bad };
    What what = End;
    int at = 0, length = 0;
    double n = 0;
    QString s; // the text, the name, or the sign
    // a cell, or a run of whole columns (column to column2)
    int row = 0, column = 0, column2 = 0;
    bool heldRow = false, heldColumn = false, heldColumn2 = false;
};

// $B: how many characters, 0 for none
int columnAt(QStringView t, int at, int *column, bool *held)
{
    int i = at;
    *held = i < t.size() && t.at(i) == u'$';
    if (*held)
        ++i;
    int c = 0, letters = 0;
    while (i < t.size() && letter(t.at(i)) && letters < 4) {
        c = c * 26 + (t.at(i).toUpper().unicode() - u'A' + 1);
        ++i;
        ++letters;
    }
    if (letters == 0 || letters > 3)
        return 0;
    *column = c - 1;
    return i - at;
}

bool joins(QStringView t, int i)
{
    return i < t.size() && (t.at(i).isLetterOrNumber() || t.at(i) == u'_' || t.at(i) == u'.' || t.at(i) == u'$');
}

Word wordAt(QStringView t, int at)
{
    Word w;
    while (at < t.size() && t.at(at).isSpace())
        ++at;
    w.at = at;
    if (at >= t.size())
        return w;
    const QChar c = t.at(at);
    const auto done = [&](Word::What what, int end) {
        w.what = what;
        w.length = end - w.at;
        return w;
    };

    if (c == u'"') {
        int i = at + 1;
        while (i < t.size()) {
            if (t.at(i) != u'"') {
                w.s += t.at(i++);
            } else if (i + 1 < t.size() && t.at(i + 1) == u'"') {
                w.s += u'"';
                i += 2;
            } else {
                return done(Word::Str, i + 1);
            }
        }
        return done(Word::Bad, int(t.size()));
    }
    if (digit(c) || (c == u'.' && at + 1 < t.size() && digit(t.at(at + 1)))) {
        int i = at;
        while (i < t.size() && digit(t.at(i)))
            ++i;
        if (i < t.size() && t.at(i) == u'.')
            for (++i; i < t.size() && digit(t.at(i));)
                ++i;
        if (i < t.size() && t.at(i).toLower() == u'e') {
            int e = i + 1;
            if (e < t.size() && (t.at(e) == u'+' || t.at(e) == u'-'))
                ++e;
            if (e < t.size() && digit(t.at(e))) {
                while (e < t.size() && digit(t.at(e)))
                    ++e;
                i = e;
            }
        }
        bool ok = false;
        w.n = t.sliced(at, i - at).toDouble(&ok);
        return done(ok && std::isfinite(w.n) && !joins(t, i) ? Word::Num : Word::Bad, i);
    }
    if (c == u'#') {
        for (const char *e : {"#REF!", "#DIV/0!", "#VALUE!", "#NAME?", "#NUM!", "#N/A", "#CYCLE!", "#LIMIT!", "#SYNTAX!"}) {
            const QLatin1StringView name(e);
            if (t.sliced(at).startsWith(name, Qt::CaseInsensitive)) {
                w.s = name;
                return done(Word::Err, at + int(name.size()));
            }
        }
        return done(Word::Bad, at + 1);
    }
    if (letter(c) || c == u'$' || c == u'_') {
        int column = 0;
        bool held = false;
        if (const int n = columnAt(t, at, &column, &held)) {
            int i = at + n;
            // B12
            int r = i;
            const bool heldRow = r < t.size() && t.at(r) == u'$';
            if (heldRow)
                ++r;
            qint64 row = 0;
            int digits = 0;
            while (r < t.size() && digit(t.at(r)) && digits < 8) {
                row = row * 10 + (t.at(r).unicode() - u'0');
                ++r;
                ++digits;
            }
            if (digits > 0 && !joins(t, r) && !(r < t.size() && t.at(r) == u'(')) {
                w.row = int(row) - 1;
                w.column = column;
                w.heldRow = heldRow;
                w.heldColumn = held;
                if (row < 1 || row > kMaxRows || column >= kMaxColumns) {
                    w.s = QStringLiteral("#REF!");
                    return done(Word::Err, r);
                }
                return done(Word::Cell, r);
            }
            // B:D
            if (digits == 0 && !heldRow && i < t.size() && t.at(i) == u':') {
                int column2 = 0;
                bool held2 = false;
                const int m = columnAt(t, i + 1, &column2, &held2);
                if (m > 0 && !joins(t, i + 1 + m) && !(i + 1 + m < t.size() && t.at(i + 1 + m) == u'(')) {
                    w.column = column;
                    w.column2 = column2;
                    w.heldColumn = held;
                    w.heldColumn2 = held2;
                    if (column >= kMaxColumns || column2 >= kMaxColumns) {
                        w.s = QStringLiteral("#REF!");
                        return done(Word::Err, i + 1 + m);
                    }
                    return done(Word::Columns, i + 1 + m);
                }
            }
        }
        if (c == u'$')
            return done(Word::Bad, at + 1);
        int i = at;
        while (i < t.size() && (letter(t.at(i)) || digit(t.at(i)) || t.at(i) == u'_' || t.at(i) == u'.'))
            ++i;
        w.s = t.sliced(at, i - at).toString().toUpper();
        return done(Word::Name, i);
    }
    if (at + 1 < t.size()) {
        const QStringView two = t.sliced(at, 2);
        if (two == u"<=" || two == u">=" || two == u"<>") {
            w.s = two.toString();
            return done(Word::Sign, at + 2);
        }
    }
    if (QStringView(u"+-*/^&%=<>(),;:").contains(c)) {
        w.s = c == u';' ? QStringLiteral(",") : QString(c);
        return done(Word::Sign, at + 1);
    }
    return done(Word::Bad, at + 1);
}

// ---- reading ----------------------------------------------------------------

// a formula that is wrong in its writing: the error it shows
struct Wrong
{
    const char *which;
};

class Compiler
{
public:
    explicit Compiler(QStringView text)
        : m_text(text)
    {
        next();
    }
    Formula all()
    {
        expression(0);
        if (m_word.what != Word::End)
            throw Wrong{"#SYNTAX!"};
        return std::move(m_out);
    }

private:
    void next()
    {
        m_word = wordAt(m_text, m_word.at + m_word.length);
        if (m_word.what == Word::Bad)
            throw Wrong{"#SYNTAX!"};
    }
    bool sign(const char16_t *s) const { return m_word.what == Word::Sign && m_word.s == QStringView(s); }
    void put(Step::Do what)
    {
        Step s;
        s.what = what;
        m_out.steps.push_back(s);
    }
    void putText(Step::Do what, const QString &text)
    {
        Step s;
        s.what = what;
        s.index = int(m_out.texts.size());
        m_out.texts << text;
        m_out.steps.push_back(s);
    }
    void putArea(const Area &a)
    {
        Step s;
        s.what = Step::Ref;
        s.index = int(m_out.areas.size());
        m_out.areas << a;
        m_out.steps.push_back(s);
    }

    // the signs between two, loosest first
    struct Between
    {
        Step::Do what;
        int tight;
    };
    std::optional<Between> between() const
    {
        if (m_word.what != Word::Sign)
            return std::nullopt;
        static const QHash<QString, Between> all = {
            {QStringLiteral("="), {Step::Eq, 1}}, {QStringLiteral("<>"), {Step::Ne, 1}}, {QStringLiteral("<"), {Step::Lt, 1}},
            {QStringLiteral("<="), {Step::Le, 1}}, {QStringLiteral(">"), {Step::Gt, 1}}, {QStringLiteral(">="), {Step::Ge, 1}},
            {QStringLiteral("&"), {Step::Cat, 2}}, {QStringLiteral("+"), {Step::Add, 3}}, {QStringLiteral("-"), {Step::Sub, 3}},
            {QStringLiteral("*"), {Step::Mul, 4}}, {QStringLiteral("/"), {Step::Div, 4}}, {QStringLiteral("^"), {Step::Pow, 5}},
        };
        const auto it = all.constFind(m_word.s);
        return it == all.constEnd() ? std::nullopt : std::optional(*it);
    }

    void expression(int loosest)
    {
        if (++m_deep > kDeepest)
            throw Wrong{"#LIMIT!"};
        operand();
        for (auto b = between(); b && b->tight > loosest; b = between()) {
            next();
            // (each takes from the left, ^ too, as other spreadsheets do)
            expression(b->tight);
            put(b->what);
        }
        --m_deep;
    }
    // (a minus sign holds tighter than ^, as in other spreadsheets: -2^2 is 4)
    void operand()
    {
        QList<Step::Do> before;
        while (sign(u"-") || sign(u"+")) {
            before << (sign(u"-") ? Step::Neg : Step::Pos);
            next();
        }
        single();
        while (sign(u"%")) {
            put(Step::Pct);
            next();
        }
        while (!before.isEmpty())
            put(before.takeLast());
    }
    void single()
    {
        const Word w = m_word;
        switch (w.what) {
        case Word::Num: {
            Step s;
            s.what = Step::Num;
            s.n = w.n;
            m_out.steps.push_back(s);
            next();
            return;
        }
        case Word::Str:
            putText(Step::Str, w.s);
            next();
            return;
        case Word::Err:
            putText(Step::Err, w.s);
            next();
            // (#REF!:B2, a corner of it gone)
            if (sign(u":")) {
                next();
                next();
            }
            return;
        case Word::Columns:
            putArea({0, std::min(w.column, w.column2), kMaxRows - 1, std::max(w.column, w.column2)});
            next();
            return;
        case Word::Cell: {
            next();
            if (!sign(u":")) {
                putArea({w.row, w.column, w.row, w.column});
                return;
            }
            next();
            if (m_word.what == Word::Err) {
                putText(Step::Err, m_word.s);
            } else if (m_word.what == Word::Cell) {
                putArea({std::min(w.row, m_word.row), std::min(w.column, m_word.column), std::max(w.row, m_word.row),
                         std::max(w.column, m_word.column)});
            } else {
                throw Wrong{"#SYNTAX!"};
            }
            next();
            return;
        }
        case Word::Name: {
            next();
            if (!sign(u"(")) {
                if (w.s != u"TRUE" && w.s != u"FALSE")
                    throw Wrong{"#NAME?"};
                Step s;
                s.what = Step::Bool;
                s.n = w.s == u"TRUE" ? 1 : 0;
                m_out.steps.push_back(s);
                return;
            }
            const auto fn = functions().constFind(w.s);
            if (fn == functions().constEnd())
                throw Wrong{"#NAME?"};
            next();
            int args = 0;
            if (!sign(u")")) {
                for (;;) {
                    if (sign(u",") || sign(u")"))
                        put(Step::Missing);
                    else
                        expression(0);
                    ++args;
                    if (!sign(u","))
                        break;
                    next();
                }
            }
            if (!sign(u")") || args < fn->least || args > fn->most)
                throw Wrong{"#SYNTAX!"};
            next();
            Step s;
            s.what = Step::Call;
            s.args = quint8(args);
            s.fn = fn->fn;
            m_out.steps.push_back(s);
            return;
        }
        default:
            if (!sign(u"("))
                throw Wrong{"#SYNTAX!"};
            next();
            expression(0);
            if (!sign(u")"))
                throw Wrong{"#SYNTAX!"};
            next();
        }
    }

    QStringView m_text;
    Word m_word;
    Formula m_out;
    int m_deep = 0;
};

// ---- working out ------------------------------------------------------------

// what stands on the stack: a value, or cells not read yet
struct Item
{
    Value v;
    bool cells = false;
    Area a;
};

int order(const Value &a, const Value &b)
{
    // (a blank is whatever the other is: 0, or no text)
    const auto rank = [](const Value &v, const Value &other) {
        const Value::Kind k = v.kind == Value::Blank ? other.kind : v.kind;
        return k == Value::Text ? 1 : k == Value::Boolean ? 2 : 0;
    };
    const int ra = rank(a, b), rb = rank(b, a);
    if (ra != rb)
        return ra < rb ? -1 : 1;
    if (ra == 1)
        return std::clamp(QString::compare(a.s, b.s, Qt::CaseInsensitive), -1, 1);
    return a.n < b.n ? -1 : a.n > b.n ? 1 : 0;
}

// * and ? in a condition's text (~ before one takes it as it is)
bool like(QStringView p, QStringView t)
{
    qsizetype i = 0, j = 0, star = -1, back = 0;
    while (j < t.size()) {
        if (i < p.size() && p.at(i) == u'*') {
            star = i++;
            back = j;
            continue;
        }
        if (i < p.size()) {
            const bool plain = p.at(i) == u'~' && i + 1 < p.size();
            const QChar c = p.at(plain ? i + 1 : i);
            if ((!plain && c == u'?') || c.toCaseFolded() == t.at(j).toCaseFolded()) {
                i += plain ? 2 : 1;
                ++j;
                continue;
            }
        }
        if (star < 0)
            return false;
        i = star + 1;
        j = ++back;
    }
    while (i < p.size() && p.at(i) == u'*')
        ++i;
    return i == p.size();
}

// what SUMIF and its like pick by: 5, ">5", "<>rod", "pump*"
struct Condition
{
    Step::Do how = Step::Eq;
    Value to;

    explicit Condition(const Value &v)
        : to(v)
    {
        if (v.kind != Value::Text)
            return;
        QStringView t = v.s;
        static constexpr struct { const char16_t *sign; Step::Do how; } signs[] = {
            {u"<=", Step::Le}, {u">=", Step::Ge}, {u"<>", Step::Ne}, {u"<", Step::Lt}, {u">", Step::Gt}, {u"=", Step::Eq}};
        for (const auto &s : signs) {
            if (t.startsWith(QStringView(s.sign))) {
                how = s.how;
                t = t.sliced(QStringView(s.sign).size());
                break;
            }
        }
        double n = 0;
        to = readNumber(t, &n) ? Value::number(n) : Value::text(t.toString());
    }
    bool takes(const Value &v) const
    {
        if (v.isError())
            return false;
        if (how == Step::Eq || how == Step::Ne) {
            bool same;
            if (to.kind == Value::Text)
                same = to.s.isEmpty() ? v.kind == Value::Blank || (v.kind == Value::Text && v.s.isEmpty())
                                      : v.kind == Value::Text && like(to.s, v.s);
            else
                same = v.kind == to.kind && v.n == to.n;
            return same == (how == Step::Eq);
        }
        if (v.kind != to.kind)
            return false;
        const int o = order(v, to);
        return how == Step::Lt ? o < 0 : how == Step::Le ? o <= 0 : how == Step::Gt ? o > 0 : o >= 0;
    }
    qint64 cost(const Value &v) const { return 1 + to.s.size() * v.s.size() / 256; }
};

class Runner
{
public:
    Runner(const Formula &f, const Source &source)
        : m_f(f)
        , m_source(source)
    {
    }

    Value all()
    {
        for (const Step &s : m_f.steps) {
            step(s);
            if (m_work > kMaxWork)
                return Value::error("#LIMIT!");
        }
        if (m_stack.size() != 1)
            return Value::error("#SYNTAX!");
        Value v = one(m_stack.back());
        // (a formula that is only a blank cell shows 0, as elsewhere)
        if (v.kind == Value::Blank)
            v = Value::number(0);
        return checked(v);
    }

private:
    static Value checked(Value v)
    {
        if (v.kind == Value::Number && !std::isfinite(v.n))
            return Value::error("#NUM!");
        if (v.kind == Value::Text && v.s.size() > kMaxText)
            return Value::error("#LIMIT!");
        return v;
    }
    Value read(int r, int c)
    {
        ++m_work;
        return m_source.at(r, c);
    }
    Value one(const Item &i)
    {
        if (!i.cells)
            return i.v;
        return i.a.one() ? read(i.a.r0, i.a.c0) : Value::error("#VALUE!");
    }
    // as a number: what it is, or the error in the way
    static Value numeric(const Value &v)
    {
        switch (v.kind) {
        case Value::Text: {
            double n = 0;
            return readNumber(v.s, &n) ? Value::number(n) : Value::error("#VALUE!");
        }
        case Value::Error:
            return v;
        default:
            return Value::number(v.n);
        }
    }
    static Value truth(const Value &v)
    {
        if (v.kind == Value::Text) {
            if (v.s.compare(u"TRUE", Qt::CaseInsensitive) == 0)
                return Value::boolean(true);
            if (v.s.compare(u"FALSE", Qt::CaseInsensitive) == 0)
                return Value::boolean(false);
            return Value::error("#VALUE!");
        }
        return v.isError() ? v : Value::boolean(v.n != 0);
    }
    Item pop()
    {
        Item i = std::move(m_stack.back());
        m_stack.pop_back();
        return i;
    }
    void push(const Value &v) { m_stack.push_back({checked(v), false, {}}); }

    void step(const Step &s)
    {
        switch (s.what) {
        case Step::Num:
            return push(Value::number(s.n));
        case Step::Bool:
            return push(Value::boolean(s.n != 0));
        case Step::Str:
            return push(Value::text(m_f.texts.at(s.index)));
        case Step::Err: {
            Value v;
            v.kind = Value::Error;
            v.s = m_f.texts.at(s.index);
            return push(v);
        }
        case Step::Missing:
            return push(Value());
        case Step::Ref:
            m_stack.push_back({Value(), true, m_f.areas.at(s.index)});
            return;
        case Step::Neg:
        case Step::Pos:
        case Step::Pct: {
            Value v = numeric(one(pop()));
            if (!v.isError())
                v.n = s.what == Step::Neg ? -v.n : s.what == Step::Pct ? v.n / 100 : v.n;
            return push(v);
        }
        case Step::Call:
            return call(s);
        default:
            break;
        }
        const Value b = one(pop()), a = one(pop());
        if (a.isError() || b.isError())
            return push(a.isError() ? a : b);
        if (s.what == Step::Cat)
            return push(Value::text(written(a) + written(b)));
        if (s.what >= Step::Eq && s.what <= Step::Ge) {
            m_work += std::min(a.s.size(), b.s.size()) / 256;
            const int o = order(a, b);
            return push(Value::boolean(s.what == Step::Eq ? o == 0 : s.what == Step::Ne ? o != 0 : s.what == Step::Lt ? o < 0
                                           : s.what == Step::Le ? o <= 0 : s.what == Step::Gt ? o > 0 : o >= 0));
        }
        const Value x = numeric(a), y = numeric(b);
        if (x.isError() || y.isError())
            return push(x.isError() ? x : y);
        switch (s.what) {
        case Step::Add:
            return push(Value::number(x.n + y.n));
        case Step::Sub:
            return push(Value::number(x.n - y.n));
        case Step::Mul:
            return push(Value::number(x.n * y.n));
        case Step::Div:
            return push(y.n == 0 ? Value::error("#DIV/0!") : Value::number(x.n / y.n));
        default:
            return push(Value::number(std::pow(x.n, y.n)));
        }
    }

    // every value of the arguments, those of cells by the row; false from
    // `each` ends it
    void walk(const std::vector<Item> &args, const std::function<bool(const Value &, bool)> &each)
    {
        for (const Item &i : args) {
            if (!i.cells) {
                if (!each(i.v, false))
                    return;
                continue;
            }
            const int r1 = std::min(i.a.r1, m_source.rows() - 1), c1 = std::min(i.a.c1, m_source.columns() - 1);
            for (int r = i.a.r0; r <= r1; ++r) {
                for (int c = i.a.c0; c <= c1; ++c) {
                    if (!each(read(r, c), true) || m_work > kMaxWork)
                        return;
                }
            }
        }
    }
    // The numbers of the arguments: in cells only what is a number counts,
    // and what is given outright has to be one. The first error, if any.
    Value numbersOf(const std::vector<Item> &args, const std::function<void(double)> &each)
    {
        Value wrong;
        walk(args, [&](const Value &v, bool inCell) {
            if (v.isError()) {
                wrong = v;
                return false;
            }
            if (v.kind == Value::Number) {
                each(v.n);
            } else if (!inCell && v.kind != Value::Blank) {
                const Value n = numeric(v);
                if (n.isError()) {
                    wrong = n;
                    return false;
                }
                each(n.n);
            }
            return true;
        });
        return wrong;
    }

    static double snapped(double n) { return QString::number(n, 'g', 15).toDouble(); }

    void call(const Step &s)
    {
        std::vector<Item> args(s.args);
        for (int i = s.args - 1; i >= 0; --i)
            args[size_t(i)] = pop();
        push(call(Fn(s.fn), args));
    }

    Value call(Fn fn, const std::vector<Item> &args)
    {
        switch (fn) {
        case FSum:
        case FAverage:
        case FMin:
        case FMax:
        case FProduct:
        case FStdev: {
            double sum = 0, product = 1, least = 0, most = 0, mean = 0, squares = 0;
            qint64 n = 0;
            const Value wrong = numbersOf(args, [&](double v) {
                least = n == 0 ? v : std::min(least, v);
                most = n == 0 ? v : std::max(most, v);
                sum += v;
                product *= v;
                ++n;
                const double d = v - mean;
                mean += d / double(n);
                squares += d * (v - mean);
            });
            if (wrong.isError())
                return wrong;
            switch (fn) {
            case FSum:
                return Value::number(sum);
            case FAverage:
                return n == 0 ? Value::error("#DIV/0!") : Value::number(sum / double(n));
            case FMin:
                return Value::number(least);
            case FMax:
                return Value::number(most);
            case FProduct:
                return Value::number(n == 0 ? 0 : product);
            default:
                return n < 2 ? Value::error("#DIV/0!") : Value::number(std::sqrt(squares / double(n - 1)));
            }
        }
        case FMedian: {
            std::vector<double> all;
            const Value wrong = numbersOf(args, [&](double v) { all.push_back(v); });
            if (wrong.isError())
                return wrong;
            if (all.empty())
                return Value::error("#NUM!");
            const size_t half = all.size() / 2;
            std::nth_element(all.begin(), all.begin() + qsizetype(half), all.end());
            const double upper = all[half];
            if (all.size() % 2)
                return Value::number(upper);
            return Value::number((*std::max_element(all.begin(), all.begin() + qsizetype(half)) + upper) / 2);
        }
        case FCount:
        case FCountA: {
            qint64 n = 0;
            walk(args, [&](const Value &v, bool) {
                if (fn == FCount ? v.kind == Value::Number : v.kind != Value::Blank)
                    ++n;
                return true;
            });
            return Value::number(double(n));
        }
        case FCountBlank: {
            if (!args[0].cells)
                return Value::error("#VALUE!");
            const Area &a = args[0].a;
            qint64 full = 0;
            walk(args, [&](const Value &v, bool) {
                if (v.kind != Value::Blank && !(v.kind == Value::Text && v.s.isEmpty()))
                    ++full;
                return true;
            });
            return Value::number(double(qint64(a.r1 - a.r0 + 1) * (a.c1 - a.c0 + 1) - full));
        }
        case FAnd:
        case FOr: {
            bool all = true, any = false;
            int seen = 0;
            Value wrong;
            walk(args, [&](const Value &v, bool inCell) {
                if (inCell && (v.kind == Value::Blank || v.kind == Value::Text))
                    return true;
                const Value t = truth(v);
                if (t.isError()) {
                    wrong = t;
                    return false;
                }
                ++seen;
                all = all && t.n != 0;
                any = any || t.n != 0;
                return true;
            });
            if (wrong.isError())
                return wrong;
            return seen == 0 ? Value::error("#VALUE!") : Value::boolean(fn == FAnd ? all : any);
        }
        case FConcat: {
            QString out;
            Value wrong;
            walk(args, [&](const Value &v, bool) {
                if (v.isError())
                    wrong = v;
                else
                    out += written(v);
                return !wrong.isError() && out.size() <= kMaxText;
            });
            return wrong.isError() ? wrong : Value::text(out);
        }
        case FSumIf:
        case FCountIf:
        case FAverageIf:
            return conditional(fn, args);
        case FVlookup:
        case FMatch:
        case FIndex:
            return lookup(fn, args);
        case FPi:
            return Value::number(std::numbers::pi);
        default:
            break;
        }

        // the rest take single values
        QList<Value> v;
        for (const Item &i : args)
            v << one(i);
        switch (fn) {
        case FIf: {
            const Value t = truth(v[0]);
            return t.isError() ? t : t.n != 0 ? v[1] : v.size() > 2 ? v[2] : Value::boolean(false);
        }
        case FIfError:
            return v[0].isError() ? v[1] : v[0];
        case FIsError:
            return Value::boolean(v[0].isError());
        case FIsBlank:
            return Value::boolean(v[0].kind == Value::Blank);
        case FIsNumber:
            return Value::boolean(v[0].kind == Value::Number);
        default:
            break;
        }
        for (const Value &x : std::as_const(v)) {
            if (x.isError())
                return x;
        }
        switch (fn) {
        case FNot: {
            const Value t = truth(v[0]);
            return t.isError() ? t : Value::boolean(t.n == 0);
        }
        case FLen:
            return Value::number(double(written(v[0]).size()));
        case FUpper:
            return Value::text(written(v[0]).toUpper());
        case FLower:
            return Value::text(written(v[0]).toLower());
        case FTrim:
            return Value::text(written(v[0]).simplified());
        case FLeft:
        case FRight:
        case FMid: {
            const QString t = written(v[0]);
            const Value a = v.size() > 1 ? numeric(v[1]) : Value::number(1);
            const Value b = v.size() > 2 ? numeric(v[2]) : Value::number(0);
            if (a.isError() || b.isError())
                return a.isError() ? a : b;
            if (a.n < (fn == FMid ? 1 : 0) || b.n < 0)
                return Value::error("#VALUE!");
            const auto whole = [](double n) { return qsizetype(std::min(n, 1e9)); };
            return Value::text(fn == FLeft ? t.left(whole(a.n)) : fn == FRight ? t.right(whole(a.n)) : t.mid(whole(a.n) - 1, whole(b.n)));
        }
        default:
            break;
        }
        for (Value &x : v) {
            x = numeric(x);
            if (x.isError())
                return x;
        }
        const double x = v[0].n, y = v.size() > 1 ? v[1].n : 0;
        switch (fn) {
        case FRound:
        case FRoundUp:
        case FRoundDown: {
            const double by = std::pow(10.0, std::clamp(std::trunc(y), -300.0, 300.0));
            // (as it reads: 1.005 is a hair under it, and still 1.01)
            const double t = snapped(x * by);
            if (!std::isfinite(t))
                return Value::number(x);
            return Value::number((fn == FRound ? std::round(t) : fn == FRoundDown ? std::trunc(t) : t < 0 ? std::floor(t) : std::ceil(t)) / by);
        }
        case FInt:
            return Value::number(std::floor(x));
        case FAbs:
            return Value::number(std::fabs(x));
        case FSign:
            return Value::number(x > 0 ? 1 : x < 0 ? -1 : 0);
        case FSqrt:
            return Value::number(std::sqrt(x));
        case FPower:
            return Value::number(std::pow(x, y));
        case FMod:
            return y == 0 ? Value::error("#DIV/0!") : Value::number(x - y * std::floor(x / y));
        case FExp:
            return Value::number(std::exp(x));
        case FLn:
            return Value::number(std::log(x));
        case FLog10:
            return Value::number(std::log10(x));
        case FLog:
            return Value::number(v.size() > 1 ? std::log(x) / std::log(y) : std::log10(x));
        case FSin:
            return Value::number(std::sin(x));
        case FCos:
            return Value::number(std::cos(x));
        case FTan:
            return Value::number(std::tan(x));
        case FValue:
            return v[0];
        default:
            return Value::error("#NAME?");
        }
    }

    Value conditional(Fn fn, const std::vector<Item> &args)
    {
        if (!args[0].cells || (args.size() > 2 && !args[2].cells))
            return Value::error("#VALUE!");
        const Value by = one(args[1]);
        if (by.isError())
            return by;
        const Condition when(by);
        const Area &a = args[0].a;
        const Area &b = args.size() > 2 ? args[2].a : a;
        double sum = 0;
        qint64 hits = 0, numbers = 0;
        const int r1 = std::min(a.r1, m_source.rows() - 1), c1 = std::min(a.c1, m_source.columns() - 1);
        for (int r = a.r0; r <= r1; ++r) {
            for (int c = a.c0; c <= c1; ++c) {
                const Value v = read(r, c);
                m_work += when.cost(v);
                if (m_work > kMaxWork)
                    return Value::error("#LIMIT!");
                if (!when.takes(v))
                    continue;
                ++hits;
                if (fn == FCountIf)
                    continue;
                // (only the cells inside the second area: what a formula
                // reads must all be in its areas, or it would not follow)
                const int r2 = b.r0 + r - a.r0, c2 = b.c0 + c - a.c0;
                if (!b.has(r2, c2))
                    continue;
                const Value n = read(r2, c2);
                if (n.isError())
                    return n;
                if (n.kind == Value::Number) {
                    sum += n.n;
                    ++numbers;
                }
            }
        }
        if (fn == FCountIf)
            return Value::number(double(hits));
        if (fn == FSumIf)
            return Value::number(sum);
        return numbers == 0 ? Value::error("#DIV/0!") : Value::number(sum / double(numbers));
    }

    Value lookup(Fn fn, const std::vector<Item> &args)
    {
        if (fn == FIndex) {
            if (!args[0].cells)
                return Value::error("#VALUE!");
            const Area &a = args[0].a;
            const Value first = numeric(one(args[1]));
            const Value second = args.size() > 2 ? numeric(one(args[2])) : Value::number(1);
            if (first.isError() || second.isError())
                return first.isError() ? first : second;
            // (one number along a single row is the column)
            const bool along = args.size() == 2 && a.r0 == a.r1;
            const double r = along ? 1 : std::trunc(first.n), c = along ? std::trunc(first.n) : std::trunc(second.n);
            if (r < 1 || c < 1 || r > a.r1 - a.r0 + 1 || c > a.c1 - a.c0 + 1)
                return Value::error("#REF!");
            return read(a.r0 + int(r) - 1, a.c0 + int(c) - 1);
        }
        const Value key = one(args[0]);
        if (key.isError())
            return key;
        if (!args[1].cells)
            return Value::error("#VALUE!");
        const Area &a = args[1].a;
        // 0: the very one; 1: the last not over it (sorted upwards); -1:
        // the last not under it (sorted downwards)
        Value how = fn == FMatch ? (args.size() > 2 ? numeric(one(args[2])) : Value::number(1))
                                 : (args.size() > 3 ? truth(one(args[3])) : Value::boolean(true));
        if (how.isError())
            return how;
        const int way = how.n > 0 ? 1 : how.n < 0 ? -1 : 0;
        double column = 1;
        if (fn == FVlookup) {
            const Value c = numeric(one(args[2]));
            if (c.isError())
                return c;
            column = std::trunc(c.n);
            if (column < 1 || column > a.c1 - a.c0 + 1)
                return Value::error("#REF!");
        }
        const bool along = fn == FMatch && a.r0 == a.r1;
        if (fn == FMatch && !along && a.c0 != a.c1)
            return Value::error("#N/A");
        const Condition exact(key.kind == Value::Text ? Value::text(QStringLiteral("=") + key.s) : key);
        const int last = along ? std::min(a.c1, m_source.columns() - 1) - a.c0 : std::min(a.r1, m_source.rows() - 1) - a.r0;
        int found = -1;
        for (int i = 0; i <= last; ++i) {
            const Value v = along ? read(a.r0, a.c0 + i) : read(a.r0 + i, a.c0);
            m_work += exact.cost(v);
            if (m_work > kMaxWork)
                return Value::error("#LIMIT!");
            if (way == 0) {
                // (text that looks like a number is still text)
                const bool hit = key.kind == Value::Text ? v.kind == Value::Text && like(key.s, v.s) : v.kind == key.kind && v.n == key.n;
                if (hit) {
                    found = i;
                    break;
                }
            } else if (v.kind == key.kind) {
                if (order(v, key) * way > 0)
                    break;
                found = i;
            }
        }
        if (found < 0)
            return Value::error("#N/A");
        return fn == FMatch ? Value::number(found + 1) : read(a.r0 + found, a.c0 + int(column) - 1);
    }

    const Formula &m_f;
    const Source &m_source;
    std::vector<Item> m_stack;
    qint64 m_work = 0;
};

// ---- the text of a formula, its references changed --------------------------

QString cellText(int row, int column, bool heldRow, bool heldColumn)
{
    return (heldColumn ? QStringLiteral("$") : QString()) + columnName(column) + (heldRow ? QStringLiteral("$") : QString())
        + QString::number(row + 1);
}

// every reference of a formula through `each`: one cell (b null), a block
// (both corners) or whole columns; the rest of the text stays as typed
QString rewritten(const QString &formula, const std::function<QString(const Word &, const Word *)> &each)
{
    if (!formula.startsWith(u'=') || formula.size() > kMaxFormula)
        return formula;
    QString out;
    int done = 0;
    Word w = wordAt(formula, 1);
    while (w.what != Word::End) {
        int end = w.at + w.length;
        if (w.what == Word::Cell || w.what == Word::Columns) {
            Word b;
            if (w.what == Word::Cell) {
                const Word colon = wordAt(formula, end);
                if (colon.what == Word::Sign && colon.s == u":")
                    b = wordAt(formula, colon.at + colon.length);
            }
            out += QStringView(formula).sliced(done, w.at - done);
            if (b.what == Word::Cell)
                end = b.at + b.length;
            out += each(w, b.what == Word::Cell ? &b : nullptr);
            done = end;
        }
        w = wordAt(formula, end);
    }
    return out + QStringView(formula).sliced(done);
}

const QString kGone = QStringLiteral("#REF!");

} // namespace

Value Value::number(double n)
{
    Value v;
    v.kind = Number;
    v.n = n;
    return v;
}
Value Value::text(const QString &s)
{
    Value v;
    v.kind = Text;
    v.s = s;
    return v;
}
Value Value::boolean(bool b)
{
    Value v;
    v.kind = Boolean;
    v.n = b ? 1 : 0;
    return v;
}
Value Value::error(const char *which)
{
    Value v;
    v.kind = Error;
    v.s = QLatin1StringView(which);
    return v;
}

Cell::Cell(const QString &typed)
    : raw(typed)
{
    if (raw.isEmpty())
        return;
    if (raw.size() > 1 && raw.at(0) == u'=') {
        formula = std::make_unique<FormulaCell>();
        formula->formula = compile(QStringView(raw).sliced(1));
        return;
    }
    if (readNumber(raw, &n)) {
        kind = Value::Number;
    } else if (raw.compare(u"TRUE", Qt::CaseInsensitive) == 0 || raw.compare(u"FALSE", Qt::CaseInsensitive) == 0) {
        kind = Value::Boolean;
        n = raw.size() == 4 ? 1 : 0;
    } else {
        kind = Value::Text;
    }
}

Value Cell::literal() const
{
    Value v;
    v.kind = kind;
    v.n = n;
    if (kind == Value::Text) {
        // ' before what would be a number or a formula: as text. Before
        // anything else it is a letter like another ('tis).
        const auto other = [](QStringView t) {
            double was = 0;
            return QStringView(u"=+-.$£€'").contains(t.at(0)) || digit(t.at(0)) || t.compare(u"TRUE", Qt::CaseInsensitive) == 0
                || t.compare(u"FALSE", Qt::CaseInsensitive) == 0 || readNumber(t, &was);
        };
        const bool marked = raw.size() > 1 && raw.at(0) == u'\'' && other(QStringView(raw).sliced(1));
        v.s = marked ? raw.sliced(1) : raw;
    }
    return v;
}

Formula compile(QStringView text)
{
    const char *wrong = "#LIMIT!";
    if (text.size() <= kMaxFormula) {
        try {
            return Compiler(text).all();
        } catch (const Wrong &w) {
            wrong = w.which;
        }
    }
    Formula f;
    Step s;
    s.what = Step::Err;
    f.steps.push_back(s);
    f.texts << QString::fromLatin1(wrong);
    return f;
}

Value run(const Formula &formula, const Source &source)
{
    return Runner(formula, source).all();
}

bool readNumber(QStringView text, double *n)
{
    text = text.trimmed();
    if (text.isEmpty() || text.size() > 64)
        return false;
    char digits[72];
    int used = 0;
    qsizetype i = 0;
    if (text.at(i) == u'-' || text.at(i) == u'+')
        digits[used++] = char(text.at(i++).unicode());
    if (i < text.size() && QStringView(u"$£€").contains(text.at(i)))
        ++i;
    // whole digits, in threes when there are commas
    int whole = 0, since = -1;
    for (; i < text.size(); ++i) {
        const QChar c = text.at(i);
        if (digit(c)) {
            digits[used++] = char(c.unicode());
            ++whole;
            if (since >= 0)
                ++since;
        } else if (c == u',' && whole > 0 && (since == 3 || (since < 0 && whole <= 3))) {
            since = 0;
        } else {
            break;
        }
    }
    if (since >= 0 && since != 3)
        return false;
    int part = 0;
    if (i < text.size() && text.at(i) == u'.') {
        digits[used++] = '.';
        for (++i; i < text.size() && digit(text.at(i)); ++i, ++part)
            digits[used++] = char(text.at(i).unicode());
    }
    if (whole + part == 0)
        return false;
    if (i < text.size() && (text.at(i) == u'e' || text.at(i) == u'E')) {
        digits[used++] = 'e';
        ++i;
        if (i < text.size() && (text.at(i) == u'-' || text.at(i) == u'+'))
            digits[used++] = char(text.at(i++).unicode());
        const qsizetype from = i;
        for (; i < text.size() && digit(text.at(i)); ++i)
            digits[used++] = char(text.at(i).unicode());
        if (i == from)
            return false;
    }
    const bool percent = i < text.size() && text.at(i) == u'%';
    if (percent)
        ++i;
    if (i != text.size())
        return false;
    bool ok = false;
    const double v = QByteArrayView(digits, used).toDouble(&ok);
    if (!ok || !std::isfinite(v))
        return false;
    *n = percent ? v / 100 : v;
    return true;
}

QString written(const Value &v)
{
    switch (v.kind) {
    case Value::Blank:
        return QString();
    case Value::Number:
        // (15 digits: 0.1 + 0.2 is 0.3; and no -0)
        return v.n == 0 ? QStringLiteral("0") : QString::number(v.n, 'g', 15);
    case Value::Boolean:
        return v.n != 0 ? QStringLiteral("TRUE") : QStringLiteral("FALSE");
    default:
        return v.s;
    }
}

QString typed(const Value &v)
{
    if (v.kind == Value::Number) {
        // (as short as it can be said and still be the same number)
        const QString s = QString::number(v.n, 'g', 15);
        return s.toDouble() == v.n ? s : QString::number(v.n, 'g', 17);
    }
    if (v.kind != Value::Text || v.s.isEmpty())
        return written(v);
    const Cell plain(v.s);
    return plain.kind == Value::Text && plain.literal().s == v.s ? v.s : u'\'' + v.s;
}

QString toExcel(const QString &formula)
{
    if (formula.size() < 2 || !formula.startsWith(u'='))
        return QString();
    const auto ours = [](const QString &e) { return e == u"#CYCLE!" || e == u"#LIMIT!" || e == u"#SYNTAX!"; };
    // (one that does not compile is one error)
    const Formula f = compile(QStringView(formula).sliced(1));
    if (f.steps.size() == 1 && f.steps[0].what == Step::Err && (ours(f.texts.first()) || f.texts.first() == u"#NAME?"))
        return QString();
    struct Bracket
    {
        bool rounds;
        int commas;
    };
    QList<Bracket> open;
    QString out, name;
    Word before;
    for (Word w = wordAt(formula, 1); w.what != Word::End; w = wordAt(formula, w.at + w.length)) {
        const QStringView text = QStringView(formula).sliced(w.at, w.length);
        const bool corner = before.what == Word::Sign && before.s == u":";
        QString called;
        switch (w.what) {
        case Word::Bad:
            return QString();
        case Word::Str:
            if (w.s.size() > 255)
                return QString();
            out += text;
            break;
        case Word::Num:
            out += typed(Value::number(w.n)).toUpper();
            break;
        case Word::Err:
            if (ours(w.s) || corner)
                return QString();
            out += w.s;
            break;
        case Word::Name:
            called = w.s;
            out += (w.s == u"CONCAT" ? QStringLiteral("_xlfn.") : QString()) + w.s;
            break;
        case Word::Sign:
            if (w.s == u":" && before.what == Word::Err)
                return QString();
            if (w.s == u"(") {
                if (open.size() >= 60)
                    return QString();
                open << Bracket{name.startsWith(QLatin1StringView("ROUND")), 0};
            } else if (w.s == u"," && !open.isEmpty()) {
                ++open.last().commas;
            } else if (w.s == u")" && !open.isEmpty()) {
                // (ROUND(x) is Excel's ROUND(x,0))
                if (const Bracket b = open.takeLast(); b.rounds && b.commas == 0)
                    out += QStringLiteral(",0");
            }
            out += w.s;
            break;
        default:
            out += text.toString().toUpper();
        }
        name = called;
        before = w;
    }
    return out.size() < kMaxFormula ? out : QString();
}

QString fromExcel(const QString &text)
{
    if (!text.contains(u"_xl"))
        return text;
    QString out;
    bool quoted = false;
    for (qsizetype i = 0; i < text.size(); ++i) {
        if (text.at(i) == u'"')
            quoted = !quoted;
        if (!quoted && text.at(i) == u'_') {
            const QStringView rest = QStringView(text).sliced(i);
            if (rest.startsWith(u"_xlfn.") || rest.startsWith(u"_xlws.") || rest.startsWith(u"_xlpm.")) {
                i += 5;
                continue;
            }
        }
        out += text.at(i);
    }
    return out;
}

QString columnName(int column)
{
    QString out;
    for (int c = column + 1; c > 0; c = (c - 1) / 26)
        out.prepend(QChar(u'A' + (c - 1) % 26));
    return out;
}

bool readCell(QStringView text, int *row, int *column)
{
    text = text.trimmed();
    const Word w = wordAt(text, 0);
    if (w.what != Word::Cell || w.length != text.size())
        return false;
    *row = w.row;
    *column = w.column;
    return true;
}

QString moved(const QString &formula, int rows, int columns)
{
    const auto cell = [&](const Word &w) {
        const int r = w.heldRow ? w.row : w.row + rows, c = w.heldColumn ? w.column : w.column + columns;
        return r < 0 || c < 0 || r >= kMaxRows || c >= kMaxColumns ? kGone : cellText(r, c, w.heldRow, w.heldColumn);
    };
    return rewritten(formula, [&](const Word &a, const Word *b) {
        if (a.what == Word::Columns) {
            const int c = a.heldColumn ? a.column : a.column + columns, c2 = a.heldColumn2 ? a.column2 : a.column2 + columns;
            if (c < 0 || c2 < 0 || c >= kMaxColumns || c2 >= kMaxColumns)
                return kGone;
            return (a.heldColumn ? QStringLiteral("$") : QString()) + columnName(c) + (a.heldColumn2 ? QStringLiteral(":$") : QStringLiteral(":"))
                + columnName(c2);
        }
        const QString from = cell(a);
        if (!b)
            return from;
        const QString to = cell(*b);
        return from == kGone || to == kGone ? kGone : from + u':' + to;
    });
}

QString shifted(const QString &formula, bool rows, int at, int n)
{
    const int most = rows ? kMaxRows : kMaxColumns;
    // both ends of a run of rows or columns, `from` not after `to`; false
    // when nothing of it is left
    const auto follow = [&](int *from, int *to) {
        if (n >= 0) {
            *from += *from >= at ? n : 0;
            *to += *to >= at ? n : 0;
            // (a block to the last row still ends there)
            *to = std::min(*to, most - 1);
            return *from < most;
        }
        const int end = at - n;
        *from = *from < at ? *from : *from >= end ? *from + n : at;
        *to = *to < at ? *to : *to >= end ? *to + n : at - 1;
        return *from <= *to;
    };
    return rewritten(formula, [&](const Word &a, const Word *b) {
        if (a.what == Word::Columns) {
            int c = a.column, c2 = a.column2;
            if (!rows && !(c <= c2 ? follow(&c, &c2) : follow(&c2, &c)))
                return kGone;
            return (a.heldColumn ? QStringLiteral("$") : QString()) + columnName(c) + (a.heldColumn2 ? QStringLiteral(":$") : QStringLiteral(":"))
                + columnName(c2);
        }
        int r = a.row, c = a.column;
        if (!b) {
            int same = rows ? r : c;
            int end = same;
            if (!follow(&same, &end))
                return kGone;
            (rows ? r : c) = same;
            return cellText(r, c, a.heldRow, a.heldColumn);
        }
        int r2 = b->row, c2 = b->column;
        int &from = rows ? r : c, &to = rows ? r2 : c2;
        if (!(from <= to ? follow(&from, &to) : follow(&to, &from)))
            return kGone;
        return cellText(r, c, a.heldRow, a.heldColumn) + u':' + cellText(r2, c2, b->heldRow, b->heldColumn);
    });
}

} // namespace criticality::cells
