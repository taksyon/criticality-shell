// plugin/src/worddocs.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "worddocs.h"
#include "wordtable.h"
#include "wordtext.h"

#include <QHash>
#include <QRegularExpression>
#include <QSet>

#include <algorithm>
#include <memory>
#include <vector>

namespace criticality {

using namespace words;

namespace {

// ---- JavaScript --------------------------------------------------------------

QString fence(const QString &lang, const QString &code)
{
    return code.isEmpty() ? QString() : QStringLiteral("```%1\n%2\n```").arg(lang, code);
}

QString joined(std::initializer_list<QString> parts)
{
    QStringList out;
    for (const QString &p : parts) {
        if (!p.isEmpty())
            out << p;
    }
    return out.join(QStringLiteral("\n\n"));
}

// a member's signature under its type's name: "Array.map<U>(...)"
QString under(const Entry &e)
{
    const QString owner = e.key.section(u'.', 0, 0);
    if (e.signature.isEmpty())
        return e.key;
    if (!e.key.contains(u'.') || e.signature.startsWith(owner + u'.'))
        return e.signature;
    QStringList lines = e.signature.split(u'\n');
    for (QString &l : lines)
        l.prepend(owner + u'.');
    return lines.join(u'\n');
}

WordDoc jsDoc(const QList<Entry> &entries, const Entry &word)
{
    WordDoc out;
    QStringList parts;
    QSet<QString> said;
    for (const Entry &e : entries) {
        parts << fence(QStringLiteral("ts"), under(e));
        if (!e.text.isEmpty() && !said.contains(e.text)) {
            said.insert(e.text);
            parts << e.text;
        }
        const QString since = e.of.section(u':', 0, 0);
        if (!since.isEmpty())
            parts << QStringLiteral("*Since %1.*").arg(since);
        out.builtins << e.key;
    }
    // a constant or a keyword: how it is written, and the words by hand
    if (word.isValid()) {
        if (parts.isEmpty())
            parts << fence(QStringLiteral("js"), word.signature);
        parts << word.text;
        if (entries.isEmpty() && !word.of.isEmpty())
            parts << QStringLiteral("*Since %1.*").arg(word.of);
        if (entries.isEmpty() && word.signature.contains(u'('))
            out.builtins << word.key;
    }
    parts.removeAll(QString());
    out.text = parts.join(QStringLiteral("\n\n"));
    if (!out.text.isEmpty())
        out.source = QStringLiteral("JavaScript");
    return out;
}

// the types a method of a value of unknown type may be of, likeliest first
const QStringList &jsValueTypes()
{
    static const QStringList types = {QStringLiteral("Array"),  QStringLiteral("String"),  QStringLiteral("Map"),
                                      QStringLiteral("Set"),    QStringLiteral("Promise"), QStringLiteral("Date"),
                                      QStringLiteral("RegExp"), QStringLiteral("Number"),  QStringLiteral("Function"),
                                      QStringLiteral("Object"), QStringLiteral("Uint8Array")};
    return types;
}

// names the text gives a meaning of its own: variables, parameters,
// functions
QSet<QString> declared(const Text &t)
{
    QSet<QString> out;
    for (int i = 0; i < t.size(); ++i) {
        if (!t.isName(i) && !t.is(i, "=>"))
            continue;
        const QStringView w = t.at(i);
        if (w == u"let" || w == u"const" || w == u"var") {
            // (let {a, b} = ..., const [x, y] = ...)
            if (t.is(i + 1, "{") || t.is(i + 1, "[")) {
                for (int k = i + 2; k < t.size() && !t.is(k, "}") && !t.is(k, "]"); ++k) {
                    if (t.isName(k))
                        out.insert(t.at(k).toString());
                }
            } else if (t.isName(i + 1)) {
                out.insert(t.at(i + 1).toString());
            }
        } else if (w == u"function") {
            int k = i + 1;
            if (t.isName(k))
                out.insert(t.at(k++).toString());
            for (; k < t.size() && !t.is(k, ")"); ++k) {
                if (t.isName(k) && !t.is(k - 1, ":"))
                    out.insert(t.at(k).toString());
            }
        } else if (w == u"catch" && t.is(i + 1, "(") && t.isName(i + 2)) {
            out.insert(t.at(i + 2).toString());
        } else if (w == u"=>") {
            if (t.isName(i - 1)) {
                out.insert(t.at(i - 1).toString());
            } else if (t.is(i - 1, ")")) {
                for (int k = i - 2; k >= 0 && !t.is(k, "("); --k) {
                    if (t.isName(k))
                        out.insert(t.at(k).toString());
                }
            }
        }
    }
    return out;
}

WordDoc jsWord(const WordQuery &q, const Text &t, int i, bool alone)
{
    const auto js = table(q.folder, "js.tsv");
    const auto words = table(q.folder, "words.tsv");
    const QString name = t.at(i).toString();
    QString literal;
    const QStringList before = chainBefore(t, i, &literal);
    if (before.isEmpty() && literal.isEmpty()) {
        const Entry word = words->one(QStringLiteral("js:") + name);
        // `of`, `get`, `set`, ... are words only where the language has them
        static const QSet<QString> soft = {QStringLiteral("of"), QStringLiteral("get"), QStringLiteral("set"), QStringLiteral("static")};
        if (soft.contains(name) && !t.isName(i - 1) && !t.isName(i + 1) && !t.is(i + 1, "[") && !t.is(i + 1, "{"))
            return WordDoc();
        // an object's key, a member's name in a class
        if (t.is(i + 1, ":") && !(name == u"default") && (t.is(i - 1, "{") || t.is(i - 1, ",")))
            return WordDoc();
        if (!alone && declared(t).contains(name))
            return WordDoc();
        const Entry e = js->one(name);
        return jsDoc(e.isValid() ? QList<Entry>{e} : QList<Entry>(), word);
    }
    const QString owner = before.size() == 1 && literal.isEmpty() ? before.first() : QString();
    if (!owner.isEmpty() && !declared(t).contains(owner)) {
        const Entry word = words->one(QStringLiteral("js:%1.%2").arg(owner, name));
        if (word.isValid()) {
            Entry shown = word;
            shown.key = owner + u'.' + name;
            WordDoc out = jsDoc({}, Entry{shown.key, shown.kind, shown.of, owner + u'.' + shown.signature, shown.text});
            out.builtins = {shown.key};
            return out;
        }
        const Entry e = js->one(owner + u'.' + name);
        if (e.isValid())
            return jsDoc({e}, Entry());
        // a built-in type with no such member: nothing to guess
        if (js->one(owner).isValid())
            return WordDoc();
    }
    // a value's member: of the type it is written as, else of any
    QStringList types;
    if (before.isEmpty() && literal == u"string")
        types = {QStringLiteral("String")};
    else if (before.isEmpty() && literal == u"array")
        types = {QStringLiteral("Array")};
    else if (before.isEmpty() && literal == u"regex")
        types = {QStringLiteral("RegExp")};
    else if (before.isEmpty() && literal == u"number")
        types = {QStringLiteral("Number")};
    else
        types = jsValueTypes();
    const bool called = t.is(i + 1, "(") || t.is(i + 1, "?.");
    QList<Entry> found;
    for (const QString &type : std::as_const(types)) {
        const Entry e = js->one(type + u'.' + name);
        // (Number.isNaN is the type's own, not a value's)
        if (!e.isValid() || e.signature.startsWith(type + u'.') || (e.kind == u"method") != called)
            continue;
        // what every value has (toString) is said of an object, once
        if (type == u"Uint8Array" && !found.isEmpty())
            continue;
        found << e;
        if (found.size() == 3)
            break;
    }
    return jsDoc(found, Entry());
}

// ---- QML ----------------------------------------------------------------------

// an object (or a group, or a block of script) open round a place
struct Frame
{
    QString type;  // "" not an object's
    QString group; // anchors { }
    bool script = false;
};

class Qml
{
public:
    Qml(const WordQuery &q, const Text &text) : m_q(q), t(text), m_table(table(q.folder, "qml.tsv")) {}

    WordDoc word(int i)
    {
        read(i);
        const QString name = t.at(i).toString();
        QString literal;
        const QStringList before = chainBefore(t, i, &literal);
        const Frame here = m_open.isEmpty() ? Frame() : m_open.last();
        // written as a property's name: `width: ...`, `anchors.fill: ...`
        const bool bound = !here.script && starts(i - 2 * int(before.size())) && literal.isEmpty()
                           && (t.is(i + 1, ":") || t.is(i + 1, "{") || t.is(i + 1, "."));

        if (before.isEmpty() && literal.isEmpty()) {
            // QML's own words, where it has them
            const Entry own = table(m_q.folder, "words.tsv")->one(QStringLiteral("qml:") + name);
            if (own.isValid() && qmlWord(i, name))
                return say(own, QStringLiteral("QML"));
            const bool object = t.is(i + 1, "{") || t.is(i + 1, ".") || t.isName(i + 1);
            if (name.at(0).isUpper() && (object || !bound)) {
                const Entry type = typeEntry(name);
                // (Date and Number: JavaScript's, with what Qt adds said there)
                if (type.isValid() && !table(m_q.folder, "js.tsv")->one(name).isValid())
                    return say(type);
            }
            // a property's type: `property color ink`
            if (t.is(i - 1, "property") || t.is(i - 1, "list") || t.is(i - 1, "<") || t.is(i - 1, ":")) {
                const Entry value = m_table->one(name);
                if (value.isValid() && value.kind == u"value")
                    return say(value);
            }
            if (bound) {
                const WordDoc doc = member(here.type, here.group.isEmpty() ? name : here.group + u'.' + name);
                return doc.text.isEmpty() ? own_(name) : doc;
            }
            const bool local = m_declared.contains(name);
            if (!local) {
                const WordDoc js = jsWord(m_q, t, i, true);
                if (!js.text.isEmpty())
                    return js;
                // Qt's functions with no `Qt.`: qsTr
                const Entry global = m_table->one(QStringLiteral("Qt.") + name);
                if (global.isValid() && t.is(i + 1, "("))
                    return say(global);
            }
            const WordDoc mine = own_(name);
            if (!mine.text.isEmpty() || local)
                return mine;
            if (m_ids.contains(name))
                return say(typeEntry(m_ids.value(name)));
            // a name in an expression: this object's, then those round it
            for (auto f = m_open.crbegin(); f != m_open.crend(); ++f) {
                if (f->type.isEmpty())
                    continue;
                const WordDoc doc = member(f->type, name, true);
                if (!doc.text.isEmpty())
                    return doc;
            }
            return WordDoc();
        }

        const QString path = (before + QStringList{name}).join(u'.');
        if (literal.isEmpty()) {
            QStringList rest = before;
            const QString first = rest.takeFirst();
            // Layout.fillWidth, Qt.rgba, Text.AlignHCenter; T.Button of an
            // import with a name
            if (first.at(0).isUpper() && !m_declared.contains(first)) {
                if (m_aliases.contains(first) && rest.isEmpty() && name.at(0).isUpper())
                    return say(typeEntry(name));
                const QString owner = m_aliases.contains(first) && !rest.isEmpty() ? rest.takeFirst() : first;
                const WordDoc doc = ofType(owner, (rest + QStringList{name}).join(u'.'), name);
                if (!doc.text.isEmpty())
                    return doc;
                return jsWord(m_q, t, i, false);
            }
            if (bound)
                return member(here.type, path);
            // an id's object, or the one round it
            const QString type = first == u"parent" ? QStringLiteral("Item") : m_declared.contains(first) ? QString() : m_ids.value(first);
            if (!type.isEmpty()) {
                const WordDoc doc = member(type, (rest + QStringList{name}).join(u'.'), true);
                if (!doc.text.isEmpty())
                    return doc;
                if (rest.isEmpty()) {
                    const WordDoc mine = own_(name);
                    if (!mine.text.isEmpty())
                        return mine;
                }
            } else if (!m_declared.contains(first)) {
                // font.pixelSize in an expression
                for (auto f = m_open.crbegin(); f != m_open.crend(); ++f) {
                    const WordDoc doc = f->type.isEmpty() ? WordDoc() : member(f->type, path, true);
                    if (!doc.text.isEmpty())
                        return doc;
                }
            }
        }
        const WordDoc js = jsWord(m_q, t, i, false);
        if (!js.text.isEmpty())
            return js;
        // a value of a type the text does not say: what every item has
        return literal.isEmpty() ? member(QStringLiteral("Item"), name, true) : WordDoc();
    }

private:
    // the token at i begins a member of an object
    bool starts(int i) const
    {
        if (i <= 0)
            return true;
        const Token &b = t.tokens()[size_t(i - 1)], &a = t.tokens()[size_t(i)];
        if (t.is(i - 1, "{") || t.is(i - 1, "}") || t.is(i - 1, ";") || b.kind == Comment)
            return true;
        return m_q.text.mid(b.end(), a.start - b.end()).contains(u'\n') && !t.is(i - 1, ":") && !t.is(i - 1, "+");
    }
    bool qmlWord(int i, const QString &name) const
    {
        if (name == u"id")
            return t.is(i + 1, ":");
        if (name == u"parent")
            return !m_declared.contains(name);
        if (name == u"import" || name == u"pragma")
            return m_open.isEmpty();
        if (name == u"on")
            return t.isName(i - 1) && t.isName(i + 1);
        if (!m_open.isEmpty() && m_open.last().script)
            return false;
        return t.isName(i + 1) && (starts(i) || t.isName(i - 1));
    }

    WordDoc say(const Entry &e, const QString &from = QString()) const
    {
        WordDoc out;
        if (!e.isValid())
            return out;
        const bool isType = e.kind == u"type" || (e.kind == u"value" && from.isEmpty());
        const QString module = isType ? e.of.section(u':', 0, 0) : QString();
        const QString base = isType ? e.of.section(u':', 1) : QString();
        QString signature = e.signature;
        const QString owner = e.key.section(u'.', 0, 0);
        if (isType && !base.isEmpty())
            signature += QStringLiteral(" : ") + base;
        else if (!isType && from.isEmpty() && !signature.contains(owner + u'.') && e.kind != u"method" && e.kind != u"signal")
            signature.prepend(owner + u'.');
        out.text = joined({fence(QStringLiteral("qml"), signature), e.text});
        if (!from.isEmpty()) {
            out.source = from;
            return out;
        }
        QStringList source{QStringLiteral("Qt %1").arg(m_table->version())};
        source << (module.isEmpty() ? owner : QStringLiteral("import ") + module);
        if (!isType && !e.of.isEmpty())
            source << QStringLiteral("since ") + e.of;
        out.source = source.join(QStringLiteral(" · "));
        return out;
    }

    // a type by name: of the modules the file imports first
    Entry typeEntry(const QString &name) const
    {
        const QList<Entry> found = m_table->all(name);
        Entry best;
        for (const Entry &e : found) {
            if (e.kind != u"type" && e.kind != u"value")
                continue;
            if (m_imports.contains(e.of.section(u':', 0, 0)))
                return e;
            if (!best.isValid())
                best = e;
        }
        return best;
    }

    // a member of a type or of what it inherits, handlers taken as what
    // they handle; `strict`: not of Item when the type is not known
    WordDoc member(const QString &type, const QString &name, bool strict = false) const
    {
        if (type.isEmpty() || name.isEmpty())
            return WordDoc();
        QString at = m_bases.value(type, type);
        QStringList line;
        while (!at.isEmpty() && line.size() < 12) {
            line << at;
            const Entry e = typeEntry(at);
            // the project's own type: most are items
            const QString base = e.isValid() ? e.of.section(u':', 1) : (line.contains(QStringLiteral("Item")) || strict) ? QString() : QStringLiteral("Item");
            at = base == at ? QString() : base;
        }
        const auto find = [&](const QString &n) {
            for (const QString &owner : std::as_const(line)) {
                const Entry e = m_table->one(owner + u'.' + n);
                if (e.isValid())
                    return e;
            }
            return Entry();
        };
        Entry e = find(name);
        if (e.isValid())
            return say(e);
        // font.pixelSize: a member of a property's value type
        if (name.contains(u'.')) {
            const Entry group = find(name.section(u'.', 0, 0));
            const QString of = group.signature.section(QStringLiteral(" : "), 1).section(u' ', 0, 0);
            if (!of.isEmpty()) {
                e = m_table->one(of + u'.' + name.section(u'.', 1));
                if (e.isValid())
                    return say(e);
            }
        }
        // onTriggered: triggered; onWidthChanged: width
        if (name.size() > 2 && name.startsWith(QLatin1String("on")) && name.at(2).isUpper()) {
            const QString signal = name.at(2).toLower() + name.mid(3);
            e = find(signal);
            if (e.isValid())
                return say(e);
            if (signal.endsWith(QLatin1String("Changed"))) {
                const QString property = signal.chopped(7);
                e = find(property);
                if (e.isValid()) {
                    Entry handler = e;
                    handler.text = joined({QStringLiteral("Called each time `%1` changes.").arg(property), e.text});
                    return say(handler);
                }
                if (m_own.contains(property))
                    return own_(property, QStringLiteral("Called each time `%1` changes.").arg(property));
            }
        }
        return WordDoc();
    }

    // Layout.fillWidth, Component.onCompleted, Text.AlignHCenter
    WordDoc ofType(const QString &type, const QString &path, const QString &name) const
    {
        const WordDoc doc = member(type, path, true);
        if (!doc.text.isEmpty())
            return doc;
        if (!name.at(0).isUpper())
            return WordDoc();
        // a value: of a property whose words list it, its own type's first
        const QString value = type + u'.' + name;
        const QString quoted = u'`' + value + u'`';
        Entry e;
        QString at = m_bases.value(type, type);
        for (int k = 0; !at.isEmpty() && k < 12 && !e.isValid(); ++k) {
            e = m_table->naming(at, quoted);
            at = typeEntry(at).of.section(u':', 1);
        }
        if (!e.isValid())
            e = m_table->naming(QString(), quoted);
        if (!e.isValid())
            return WordDoc();
        WordDoc out = say(e);
        const QString property = e.key.section(u'.', 1);
        // its own line of the table of values, when there is one
        QString of = QStringLiteral("A value of `%1`.").arg(property);
        const QStringList lines = e.text.split(u'\n');
        for (const QString &l : lines) {
            if (l.startsWith(QStringLiteral("* ") + quoted + QStringLiteral(": ")))
                of = QStringLiteral("A value of `%1`: %2").arg(property, l.mid(quoted.size() + 4));
        }
        out.text = joined({fence(QStringLiteral("qml"), value), of, out.text});
        return out;
    }

    // what the file itself declares: its line, as written
    WordDoc own_(const QString &name, const QString &words = QString()) const
    {
        const auto it = m_own.constFind(name);
        if (it == m_own.cend())
            return WordDoc();
        WordDoc out;
        out.text = joined({fence(QStringLiteral("qml"), it.value()), words});
        out.source = QStringLiteral("this file");
        return out;
    }

    // the objects open at the token `until`, and what the whole file names
    void read(int until)
    {
        QList<Frame> stack;
        static const QSet<QString> blocks = {QStringLiteral("else"), QStringLiteral("try"), QStringLiteral("finally"), QStringLiteral("do")};
        for (int i = 0; i < t.size(); ++i) {
            if (i == until)
                m_open = stack;
            if (t.is(i, "}")) {
                if (!stack.isEmpty())
                    stack.removeLast();
                continue;
            }
            if (t.is(i, "{") || t.is(i, "${")) {
                Frame f;
                const bool inScript = !stack.isEmpty() && stack.last().script;
                const QString prev = t.isName(i - 1) ? t.at(i - 1).toString() : QString();
                f.script = true;
                if (!inScript && !prev.isEmpty() && !blocks.contains(prev)) {
                    if (prev.at(0).isUpper()) {
                        f.script = false;
                        f.type = prev;
                        if (t.is(i - 2, ":") && t.isName(i - 3) && t.is(i - 4, "component"))
                            m_bases.insert(t.at(i - 3).toString(), prev);
                    } else if (t.is(i - 2, "on") || (t.isName(i - 2) && t.is(i - 2, "enum"))) {
                        // NumberAnimation on x {
                        f.script = false;
                        f.type = t.is(i - 2, "on") && t.isName(i - 3) ? t.at(i - 3).toString() : QString();
                    } else if (starts(i - 1)) {
                        f.script = false;
                        f.group = prev;
                        f.type = stack.isEmpty() ? QString() : stack.last().type;
                    }
                }
                stack << f;
                continue;
            }
            if (!t.isName(i))
                continue;
            const QStringView w = t.at(i);
            const bool script = !stack.isEmpty() && stack.last().script;
            if (w == u"id" && !script && t.is(i + 1, ":") && t.isName(i + 2) && !stack.isEmpty()) {
                m_ids.insert(t.at(i + 2).toString(), stack.last().type);
            } else if (w == u"import" && stack.isEmpty()) {
                QString module;
                int k = i + 1;
                while (t.isName(k) && !t.is(k, "as")) {
                    module += t.at(k).toString();
                    if (!t.is(k + 1, "."))
                        break;
                    module += u'.';
                    k += 2;
                }
                if (!module.isEmpty())
                    m_imports.insert(module);
                for (k = i + 1; k < t.size() && k < i + 14 && !t.is(k, "import"); ++k) {
                    if (t.is(k, "as") && t.isName(k + 1)) {
                        m_aliases.insert(t.at(k + 1).toString());
                        break;
                    }
                }
            } else if (!script && (w == u"property" || w == u"signal" || w == u"function") && !stack.isEmpty()) {
                // property list<Item> kids: 0, signal picked(int i)
                int k = i + 1;
                if (w == u"property") {
                    while (k < t.size() && (t.is(k + 1, ".") || t.is(k + 1, "<") || t.is(k, "<") || t.is(k, ".") || t.is(k + 1, ">") || t.is(k, ">")) && k < i + 10)
                        ++k;
                    ++k;
                    if (t.is(i + 1, "alias"))
                        k = i + 2;
                }
                if (t.isName(k) && !m_own.contains(t.at(k).toString()))
                    m_own.insert(t.at(k).toString(), lineOf(i));
            }
        }
        if (until >= t.size())
            m_open = stack;
        m_declared = declared(t);
        // (a function of the file is both: it is the file's own)
        for (auto it = m_own.cbegin(); it != m_own.cend(); ++it)
            m_declared.remove(it.key());
    }
    QString lineOf(int i) const
    {
        const int at = t.tokens()[size_t(i)].start;
        const qsizetype from = m_q.text.lastIndexOf(u'\n', at) + 1;
        qsizetype to = m_q.text.indexOf(u'\n', at);
        if (to < 0)
            to = m_q.text.size();
        QString line = m_q.text.mid(from, std::min<qsizetype>(to - from, 200)).trimmed();
        if (line.endsWith(QLatin1String(" {")))
            line.chop(2);
        return line;
    }

    const WordQuery &m_q;
    const Text &t;
    std::shared_ptr<const Table> m_table;
    QList<Frame> m_open;
    QHash<QString, QString> m_ids;     // id -> type
    QHash<QString, QString> m_own;     // declared in the file -> its line
    QHash<QString, QString> m_bases;   // component Name: Base
    QSet<QString> m_imports, m_aliases, m_declared;
};

// ---- Python ---------------------------------------------------------------------

WordDoc pythonWord(const WordQuery &q, const Text &t, int i)
{
    const QString name = t.at(i).toString();
    QString literal;
    const QStringList before = chainBefore(t, i, &literal);
    WordDoc out;
    if (before.isEmpty() && literal.isEmpty()) {
        const Entry word = table(q.folder, "words.tsv")->one(QStringLiteral("python:") + name);
        // (match, case, type and self are names too)
        const bool soft = name == u"match" || name == u"case" || name == u"type";
        if (word.isValid() && !(soft && (t.is(i + 1, "(") || t.is(i + 1, "=") || t.is(i + 1, ".") || !t.isName(i + 1)))) {
            out.text = joined({fence(QStringLiteral("python"), word.signature), word.text});
            out.source = QStringLiteral("Python");
            return out;
        }
    }
    // what the imports make of names: the line's tokens after `import`
    QHash<QString, QString> made;
    QSet<QString> own;
    for (int k = 0; k < t.size(); ++k) {
        if (!t.isName(k))
            continue;
        const QStringView w = t.at(k);
        const auto dotted = [&t](int *at) {
            QString s;
            while (t.isName(*at)) {
                s += t.at(*at).toString();
                ++*at;
                if (!t.is(*at, "."))
                    break;
                s += u'.';
                ++*at;
            }
            return s;
        };
        if (w == u"from" && t.isName(k + 1)) {
            int at = k + 1;
            const QString module = dotted(&at);
            if (!t.is(at, "import"))
                continue;
            // the place is the module's own name in the line
            const bool brackets = t.is(++at, "(");
            if (brackets)
                ++at;
            while (t.isName(at)) {
                const QString what = t.at(at).toString();
                QString as = what;
                if (at == i)
                    out.python = module + u'.' + what;
                ++at;
                if (t.is(at, "as") && t.isName(at + 1)) {
                    as = t.at(at + 1).toString();
                    at += 2;
                }
                made.insert(as, module + u'.' + what);
                if (!t.is(at, ","))
                    break;
                ++at;
            }
            k = std::max(k, at - 1);
        } else if (w == u"import") {
            int at = k + 1;
            while (t.isName(at)) {
                const QString module = dotted(&at);
                if (t.is(at, "as") && t.isName(at + 1)) {
                    made.insert(t.at(at + 1).toString(), module);
                    at += 2;
                } else {
                    // `import os.path` gives the name os
                    made.insert(module.section(u'.', 0, 0), module.section(u'.', 0, 0));
                }
                if (!t.is(at, ","))
                    break;
                ++at;
            }
            k = std::max(k, at - 1);
        } else if ((w == u"def" || w == u"class") && t.isName(k + 1)) {
            own.insert(t.at(k + 1).toString());
        } else if (t.is(k + 1, "=") && !t.is(k + 2, "=") && !t.is(k - 1, ".") && !t.is(k - 1, "(") && !t.is(k - 1, ",")) {
            own.insert(w.toString());
        }
    }
    if (!out.python.isEmpty())
        return out;
    // `from os.path import ...`: the module itself
    int start = i;
    while (t.is(start - 1, "."))
        start -= 2;
    const bool module = t.is(start - 1, "from") || t.is(start - 1, "import") || (t.is(start - 1, ",") && made.contains(name));
    const QString path = (before + QStringList{name}).join(u'.');
    if (literal == u"string" && before.isEmpty())
        out.python = QStringLiteral("builtins.str.") + name;
    else if (literal == u"array" && before.isEmpty())
        out.python = QStringLiteral("builtins.list.") + name;
    else if (!literal.isEmpty())
        out.python.clear();
    else if (module)
        out.python = path;
    else {
        const QString first = before.isEmpty() ? name : before.first();
        if (made.contains(first))
            out.python = made.value(first) + path.mid(first.size());
        else if (!own.contains(first) && !(before.isEmpty() && t.is(i + 1, "=") && !t.is(i + 2, "=")))
            out.python = QStringLiteral("builtins.") + path;
    }
    return out;
}

// ---- Nix, Lua, Go, CMake, SQL and the shell ------------------------------------

// where a command begins: a word there is the shell's own, elsewhere
// (echo if) it is only a word
bool commandAt(const Text &t, int i)
{
    static const QSet<QString> before = {
        QStringLiteral("if"),   QStringLiteral("then"), QStringLiteral("elif"),    QStringLiteral("else"),    QStringLiteral("while"),
        QStringLiteral("until"), QStringLiteral("do"),  QStringLiteral("time"),    QStringLiteral("!"),       QStringLiteral("{"),
        QStringLiteral("sudo"), QStringLiteral("exec"), QStringLiteral("command"), QStringLiteral("builtin"), QStringLiteral("eval")};
    static const QSet<QString> marks = {QStringLiteral(";"), QStringLiteral("|"), QStringLiteral("&"),
                                        QStringLiteral("("), QStringLiteral(")"), QStringLiteral("`"),
                                        QStringLiteral("$(")};
    while (!t.beginsLine(i)) {
        const QString last = t.at(i - 1).toString();
        if (t.kind(i - 1) == Mark && marks.contains(last))
            return true;
        if (t.isName(i - 1) && before.contains(last)) {
            // (if it is one itself)
            --i;
            continue;
        }
        // a variable set for the command: IFS= read, LANG=C sort
        if (t.is(i - 1, "=") && !t.touches(i - 1)) {
            i -= 2;
        } else if (t.is(i - 2, "=") && t.touches(i - 2) && !t.touches(i - 1)) {
            i -= 3;
        } else {
            return false;
        }
    }
    return true;
}

// the first word of the command that i is a part of, "" for none
QString commandOf(const Text &t, int i)
{
    for (; i >= 0; --i) {
        if (t.isName(i) && commandAt(t, i))
            return t.at(i).toString();
        if (t.beginsLine(i) || t.is(i, ";"))
            break;
    }
    return QString();
}

QString shellKey(const Text &t, int i)
{
    QString name = t.at(i).toString();
    const auto variable = [](QString n) {
        // $2 ... are as $1
        if (n.size() == 1 && n.at(0) >= u'2' && n.at(0) <= u'9')
            n = QStringLiteral("1");
        return QString(u'$' + n);
    };
    if (name.startsWith(u'$'))
        return variable(name.mid(1));
    if (t.is(i - 1, "${"))
        return variable(name);
    if (t.is(i + 1, "=") && t.touches(i)) {
        if (name.endsWith(u'+'))
            name.chop(1);
        return variable(name);
    }
    if (name == u"]]" || name == u"]" || name == u"}")
        return name;
    if (name.size() > 1 && name.startsWith(u'-')) {
        // of a test, not of a command that has the letter for its own
        for (int k = i - 1; k >= 0; --k) {
            if (t.is(k, "[") || t.is(k, "[["))
                return name;
            if (t.is(k, "test") && commandAt(t, k))
                return name;
            if (t.is(k, "]") || t.is(k, "]]") || t.is(k, ";") || t.beginsLine(k))
                break;
        }
        return QString();
    }
    if (name == u"in") {
        const QString of = commandOf(t, i - 1);
        return of == u"for" || of == u"case" || of == u"select" ? name : QString();
    }
    // test() { ... }: the file's own
    if (t.is(i + 1, "(") && t.is(i + 2, ")"))
        return QString();
    // (! in a test: [[ ! -f x ]])
    if (name == u"!" && (t.is(i - 1, "[") || t.is(i - 1, "[[")))
        return name;
    return commandAt(t, i) ? name : QString();
}

QStringList cmakeKeys(const Text &t, int i)
{
    const QString name = t.at(i).toString();
    // a command, in any case
    if (t.is(i + 1, "(") && t.beginsLine(i))
        return {name.toLower()};
    // a word of the command it is given to, then one of any
    int depth = 0;
    for (int k = i - 1; k > 0; --k) {
        if (t.is(k, ")")) {
            ++depth;
        } else if (t.is(k, "(") && depth-- == 0) {
            if (!t.isName(k - 1) || !t.beginsLine(k - 1)) {
                // (a parenthesis in a condition)
                depth = 0;
                continue;
            }
            QString command = t.at(k - 1).toString().toLower();
            if (command == u"elseif" || command == u"while")
                command = QStringLiteral("if");
            return {command + u'.' + name, name};
        }
    }
    return {name};
}

struct Tongue
{
    // in words.tsv, and for Highlight.js
    const char *prefix, *fence, *name;
};

const Tongue *tongue(const QString &languageId)
{
    static const QHash<QString, Tongue> all = {
        {QStringLiteral("nix"), {"nix", "nix", "Nix"}},
        {QStringLiteral("lua"), {"lua", "lua", "Lua"}},
        {QStringLiteral("go"), {"go", "go", "Go"}},
        {QStringLiteral("cmake"), {"cmake", "cmake", "CMake"}},
        {QStringLiteral("sql"), {"sql", "sql", "SQL"}},
        {QStringLiteral("shellscript"), {"sh", "sh", "Shell"}},
    };
    const auto it = all.constFind(languageId);
    return it == all.cend() ? nullptr : &*it;
}

WordDoc tongueWord(const WordQuery &q, const Tongue &of, const Text &t, int i)
{
    const QString name = t.at(i).toString();
    const bool equals = t.is(i + 1, "=") && !t.is(i + 2, "=");
    QStringList keys{name};
    if (q.languageId == u"shellscript") {
        keys = {shellKey(t, i)};
    } else if (q.languageId == u"cmake") {
        keys = cmakeKeys(t, i);
    } else if (q.languageId == u"sql") {
        // (t.left: a column)
        if (t.is(i - 1, "."))
            return WordDoc();
        keys = {name.toUpper()};
    } else if (q.languageId == u"nix") {
        // an attribute's name, a part of a path; `or` only after a path of
        // attributes
        const bool path = (t.is(i - 1, "/") && t.touches(i - 1)) || (t.is(i + 1, "/") && t.touches(i));
        const bool after = t.is(i - 1, "}") || t.kind(i - 1) == String || (t.isName(i - 1) && t.is(i - 2, "."));
        if (equals || path || t.is(i - 1, ".") || (name == u"or" && !after))
            return WordDoc();
    } else if (equals || t.is(i - 1, ".") || (t.is(i - 1, ":") && q.languageId == u"lua")
               || (t.is(i + 1, ":") && t.is(i + 2, "=") && q.languageId == u"go")) {
        // a member, or a name the file gives a value
        return WordDoc();
    }
    const auto words = table(q.folder, "words.tsv");
    for (const QString &key : std::as_const(keys)) {
        const Entry e = key.isEmpty() ? Entry() : words->one(QLatin1String(of.prefix) + u':' + key);
        // a function's name without its ( is a column's, or a variable's
        if (!e.isValid() || (e.kind == u"method" && !t.is(i + 1, "(")))
            continue;
        WordDoc out;
        const QString since = e.of.isEmpty() ? QString() : e.of.at(0).isDigit() ? QLatin1String(of.name) + u' ' + e.of : e.of;
        out.text = joined({fence(QLatin1String(of.fence), e.signature), e.text, since.isEmpty() ? QString() : QStringLiteral("*Since %1.*").arg(since)});
        out.source = QLatin1String(of.name);
        return out;
    }
    return WordDoc();
}

// ---- C# and Visual Basic ---------------------------------------------------------

// a type or member of .NET as the language writes it. In the table a
// parameter is "name: Type", and "; " stands between two.
QString netSignature(const QString &signature, bool basic)
{
    static const QHash<QString, QString> sharp = {
        {QStringLiteral("String"), QStringLiteral("string")},   {QStringLiteral("Object"), QStringLiteral("object")},
        {QStringLiteral("Boolean"), QStringLiteral("bool")},    {QStringLiteral("Char"), QStringLiteral("char")},
        {QStringLiteral("Byte"), QStringLiteral("byte")},       {QStringLiteral("SByte"), QStringLiteral("sbyte")},
        {QStringLiteral("Int16"), QStringLiteral("short")},     {QStringLiteral("UInt16"), QStringLiteral("ushort")},
        {QStringLiteral("Int32"), QStringLiteral("int")},       {QStringLiteral("UInt32"), QStringLiteral("uint")},
        {QStringLiteral("Int64"), QStringLiteral("long")},      {QStringLiteral("UInt64"), QStringLiteral("ulong")},
        {QStringLiteral("Single"), QStringLiteral("float")},    {QStringLiteral("Double"), QStringLiteral("double")},
        {QStringLiteral("Decimal"), QStringLiteral("decimal")}};
    static const QHash<QString, QString> visual = {
        {QStringLiteral("Int16"), QStringLiteral("Short")},   {QStringLiteral("UInt16"), QStringLiteral("UShort")},
        {QStringLiteral("Int32"), QStringLiteral("Integer")}, {QStringLiteral("UInt32"), QStringLiteral("UInteger")},
        {QStringLiteral("Int64"), QStringLiteral("Long")},    {QStringLiteral("UInt64"), QStringLiteral("ULong")},
        {QStringLiteral("DateTime"), QStringLiteral("Date")}};
    static const QRegularExpression word(QStringLiteral(R"([A-Za-z_]\w*)"));
    const auto typed = [&](const QString &type) {
        const auto &names = basic ? visual : sharp;
        QString out;
        qsizetype at = 0;
        for (auto it = word.globalMatch(type); it.hasNext();) {
            const auto m = it.next();
            out += type.mid(at, m.capturedStart() - at) + names.value(m.captured(), m.captured());
            at = m.capturedEnd();
        }
        return out + type.mid(at);
    };
    const auto generic = [&](QString s) {
        if (basic)
            s.replace(u'<', QLatin1String("(Of ")).replace(u'>', u')').replace(u'[', u'(').replace(u']', u')');
        return s;
    };
    const qsizetype open = signature.indexOf(u'(');
    if (open < 0)
        return generic(signature);
    QStringList parts;
    const QStringList given = signature.mid(open + 1).chopped(1).split(QStringLiteral("; "), Qt::SkipEmptyParts);
    for (const QString &p : given) {
        const QString name = p.section(QStringLiteral(": "), 0, 0);
        QString type = p.section(QStringLiteral(": "), 1);
        const bool ref = type.startsWith(QLatin1String("ref "));
        type = generic(typed(ref ? type.mid(4) : type));
        parts << (basic ? (ref ? QStringLiteral("ByRef ") : QString()) + name + QStringLiteral(" As ") + type
                        : (ref ? QStringLiteral("ref ") : QString()) + type + u' ' + name);
    }
    return generic(signature.left(open)) + u'(' + parts.join(QStringLiteral(", ")) + u')';
}

// the languages' own names of .NET's types
QString netType(const QString &name, bool basic)
{
    static const QHash<QString, QString> sharp = {
        {QStringLiteral("string"), QStringLiteral("String")},   {QStringLiteral("object"), QStringLiteral("Object")},
        {QStringLiteral("bool"), QStringLiteral("Boolean")},    {QStringLiteral("char"), QStringLiteral("Char")},
        {QStringLiteral("byte"), QStringLiteral("Byte")},       {QStringLiteral("sbyte"), QStringLiteral("SByte")},
        {QStringLiteral("short"), QStringLiteral("Int16")},     {QStringLiteral("ushort"), QStringLiteral("UInt16")},
        {QStringLiteral("int"), QStringLiteral("Int32")},       {QStringLiteral("uint"), QStringLiteral("UInt32")},
        {QStringLiteral("long"), QStringLiteral("Int64")},      {QStringLiteral("ulong"), QStringLiteral("UInt64")},
        {QStringLiteral("float"), QStringLiteral("Single")},    {QStringLiteral("double"), QStringLiteral("Double")},
        {QStringLiteral("decimal"), QStringLiteral("Decimal")}};
    static const QHash<QString, QString> visual = {
        {QStringLiteral("short"), QStringLiteral("Int16")},   {QStringLiteral("ushort"), QStringLiteral("UInt16")},
        {QStringLiteral("integer"), QStringLiteral("Int32")}, {QStringLiteral("uinteger"), QStringLiteral("UInt32")},
        {QStringLiteral("long"), QStringLiteral("Int64")},    {QStringLiteral("ulong"), QStringLiteral("UInt64")},
        {QStringLiteral("date"), QStringLiteral("DateTime")}, {QStringLiteral("string"), QStringLiteral("String")},
        {QStringLiteral("object"), QStringLiteral("Object")}, {QStringLiteral("boolean"), QStringLiteral("Boolean")},
        {QStringLiteral("double"), QStringLiteral("Double")}, {QStringLiteral("decimal"), QStringLiteral("Decimal")},
        {QStringLiteral("single"), QStringLiteral("Single")}, {QStringLiteral("char"), QStringLiteral("Char")},
        {QStringLiteral("byte"), QStringLiteral("Byte")},     {QStringLiteral("sbyte"), QStringLiteral("SByte")}};
    return basic ? visual.value(name.toLower(), name) : sharp.value(name, name);
}

// Visual Basic's words are the same in any case
bool same(const Text &t, int i, const char *word, bool basic)
{
    return i >= 0 && i < t.size() && t.at(i).compare(QLatin1String(word), basic ? Qt::CaseInsensitive : Qt::CaseSensitive) == 0;
}

// the last name of a type written from i on (System.Text.StringBuilder)
QString typeFrom(const Text &t, int i)
{
    while (t.isName(i) && t.is(i + 1, ".") && t.isName(i + 2))
        i += 2;
    return t.isName(i) ? t.at(i).toString() : QString();
}

// the type the text gives a variable, "" when it does not say: `Type name`,
// `name = new Type`, `name As New Type`
QString declaredType(const Text &t, const QString &name, bool basic)
{
    for (int i = 0; i < t.size(); ++i) {
        if (!t.isName(i) || t.at(i).compare(name, basic ? Qt::CaseInsensitive : Qt::CaseSensitive) != 0 || t.is(i - 1, "."))
            continue;
        if (basic) {
            if (same(t, i + 1, "As", true))
                return typeFrom(t, same(t, i + 2, "New", true) ? i + 3 : i + 2);
            if (t.is(i + 1, "=") && same(t, i + 2, "New", true))
                return typeFrom(t, i + 3);
            continue;
        }
        if (t.is(i + 1, "=") && t.is(i + 2, "new") && t.isName(i + 3))
            return typeFrom(t, i + 3);
        const bool ends = t.is(i + 1, "=") || t.is(i + 1, ";") || t.is(i + 1, ",") || t.is(i + 1, ")") || t.is(i + 1, "in") || t.is(i + 1, "{") || t.is(i + 1, "=>");
        int k = i - 1;
        if (t.is(k, "?"))
            --k;
        if (!ends || k < 0)
            continue;
        if (t.is(k, "]") && t.is(k - 1, "["))
            return QStringLiteral("Array");
        if (t.is(k, ">")) {
            int depth = 0;
            for (; k >= 0; --k) {
                if (t.is(k, ">"))
                    ++depth;
                else if (t.is(k, "<") && --depth == 0)
                    break;
                else if (t.is(k, ";") || t.is(k, "{"))
                    k = 0;
            }
            --k;
        }
        static const QSet<QString> not_ = {QStringLiteral("var"), QStringLiteral("return"), QStringLiteral("in"), QStringLiteral("out"), QStringLiteral("await"),
                                           QStringLiteral("ref"), QStringLiteral("new"), QStringLiteral("is"), QStringLiteral("not"), QStringLiteral("else")};
        if (t.isName(k) && !not_.contains(t.at(k).toString()))
            return t.at(k).toString();
    }
    return QString();
}

// the text has a type of its own by this name
bool ownType(const Text &t, const QString &name, bool basic)
{
    for (int i = 1; i < t.size(); ++i) {
        if (!t.isName(i) || t.at(i) != name)
            continue;
        for (const char *word : {"class", "struct", "interface", "enum", "record", "module", "structure"}) {
            // (End Class, then a name on the next line)
            if (same(t, i - 1, word, basic) && !t.beginsLine(i))
                return true;
        }
    }
    return false;
}

WordDoc netWord(const WordQuery &q, const Text &t, int i, bool basic)
{
    const auto words = table(q.folder, "words.tsv");
    const auto net = table(q.folder, "dotnet.tsv");
    const QString lang = basic ? QStringLiteral("vb") : QStringLiteral("csharp");
    const QString name = t.at(i).toString();
    const auto shown = [&](const Entry &e) {
        WordDoc out;
        QString signature = netSignature(e.signature, basic);
        if (e.key.contains(u'.')) {
            // (List<T>.Add: the owner as its own entry writes it)
            const QString owner = e.key.section(u'.', 0, 0);
            const Entry type = net->one(owner);
            signature = (type.isValid() ? netSignature(type.signature.section(u'\n', 0, 0), basic) : owner) + u'.' + signature;
        }
        const int more = e.of.section(u':', 1).toInt();
        out.text = joined({fence(lang, signature), e.text, more == 0 ? QString() : more == 1 ? QStringLiteral("*One more form.*") : QStringLiteral("*%1 more forms.*").arg(more)});
        out.source = QStringLiteral(".NET, ") + e.of.section(u':', 0, 0);
        return out;
    };
    // of several types of one name, the one whose namespace the text names
    const auto typeOf = [&](const QString &called) {
        const QList<Entry> all = net->all(called);
        for (const Entry &e : all) {
            if (all.size() > 1 && q.text.contains(e.of.section(u':', 0, 0) + (basic ? u'\n' : u';')))
                return e;
        }
        return all.isEmpty() ? Entry() : all.first();
    };

    if (t.is(i - 1, ".") || t.is(i - 1, "?.")) {
        QString literal;
        const QStringList before = chainBefore(t, i, &literal);
        QString owner = before.isEmpty() ? QString() : netType(before.last(), basic);
        const bool called = t.is(i + 1, "(") || t.is(i + 1, "<");
        if (before.isEmpty() && literal == u"string") {
            owner = QStringLiteral("String");
        } else if (before.size() == 1 && !ownType(t, owner, basic)) {
            const QString type = declaredType(t, before.first(), basic);
            if (!type.isEmpty())
                owner = netType(type, basic);
        }
        if (!owner.isEmpty() && !ownType(t, owner, basic)) {
            const Entry e = net->one(owner + u'.' + name);
            if (e.isValid())
                return shown(e);
            // System.Console: a type after its namespace
            const Entry type = typeOf(name);
            if (type.isValid() && before.join(u'.') == type.of.section(u':', 0, 0))
                return shown(type);
        }
        // LINQ's, which any collection has (not the file's own objects)
        const bool mine = !before.isEmpty() && (same(t, i - 2, "this", false) || same(t, i - 2, "base", false) || same(t, i - 2, "Me", true)
                                                || same(t, i - 2, "MyBase", true) || ownType(t, owner, basic));
        const Entry linq = called && !mine ? net->one(QStringLiteral("Enumerable.") + name) : Entry();
        return linq.isValid() ? shown(linq) : WordDoc();
    }
    // (@class: a name)
    if (t.is(i - 1, "@") && t.touches(i - 1))
        return WordDoc();

    const bool directive = t.is(i - 1, "#") && t.touches(i - 1);
    const Entry word = words->one(basic ? QStringLiteral("vb:") + name.toLower() : QStringLiteral("cs:") + (directive ? QStringLiteral("#") : QString()) + name);
    bool stands = word.isValid();
    if (word.kind == u"method")
        stands = t.is(i + 1, "(");
    else if (word.kind == u"before") // a word only before a name or a value: `var x`, not `record = 1`
        stands = t.kind(i + 1) != Mark || t.is(i + 1, "(") || t.is(i + 1, "{") || t.is(i + 1, ">") || t.is(i + 1, "<") || t.is(i + 1, "@") || t.is(i + 1, "$");
    else if (word.kind == u"accessor")
        stands = t.is(i + 1, ";") || t.is(i + 1, "{") || t.is(i + 1, "=>");
    if (stands) {
        WordDoc out;
        out.text = joined({fence(lang, word.signature), word.text, word.of.isEmpty() ? QString() : QStringLiteral("*Since %1.*").arg(word.of)});
        out.source = basic ? QStringLiteral("Visual Basic") : QStringLiteral("C#");
        return out;
    }
    // a name the file gives something of its own
    // (Dim x As Type = value: the type)
    const bool given = t.is(i + 1, "=") && !t.is(i + 2, "=") && !(basic && same(t, i - 1, "As", true));
    if (ownType(t, name, basic) || given)
        return WordDoc();
    Entry e = typeOf(name);
    if (!e.isValid() && (t.is(i - 1, "[") || t.is(i - 1, "<") || t.is(i - 1, ",")))
        e = typeOf(name + QStringLiteral("Attribute"));
    // MsgBox, Mid, vbCrLf: the members of its modules need no prefix
    if (basic && !e.isValid() && declaredType(t, name, true).isEmpty()) {
        for (const char *module : {"Interaction", "Strings", "Constants", "Information", "Conversion", "DateAndTime", "VBMath", "Financial", "FileSystem"}) {
            e = net->one(QLatin1String(module) + u'.' + name);
            if (e.isValid())
                break;
        }
    }
    // (public Color Color: the second is a member's name)
    if (!e.isValid() || (!basic && t.isName(i - 1) && t.at(i - 1) == name))
        return WordDoc();
    return shown(e);
}

// ---- Rust's macros -----------------------------------------------------------------

// Inside macro_rules! a language server is silent (rust-analyzer 1.100 says
// nothing of any token there), so the shell says what each part is: a
// metavariable and what it takes, a repetition, the brackets.
class RustMacro
{
public:
    RustMacro(const WordQuery &q, const Text &t) : m_q(q), m_t(t), m_closing(size_t(t.size()), t.size())
    {
        // (each bracket's mate once: one looked for from every bracket is
        // the text over again for each that is not closed yet)
        std::vector<int> open;
        for (int k = 0; k < t.size(); ++k) {
            if (t.kind(k) != Mark)
                continue;
            if (opens(k)) {
                open.push_back(k);
            } else if (closes(k) && !open.empty()) {
                m_closing[size_t(open.back())] = k;
                open.pop_back();
            }
        }
    }

    WordDoc word(int i)
    {
        const QString name = m_t.at(i).toString();
        if (name == u"macro_rules" && m_t.is(i + 1, "!"))
            return said(name);
        // #[macro_export], #![macro_use]
        if (m_t.isName(i) && m_t.is(i - 1, "[") && (m_t.is(i - 2, "#") || (m_t.is(i - 2, "!") && m_t.is(i - 3, "#")))) {
            const WordDoc attribute = said(u'#' + name);
            if (!attribute.text.isEmpty())
                return attribute;
        }
        if (inside(i))
            return part(i, name);
        return WordDoc();
    }

private:
    struct Rule
    {
        int open = -1, close = -1;   // the pattern's brackets
        int arrow = -1;
        int from = -1, to = -1;      // those round what it becomes
    };
    struct Group
    {
        int dollar = -1, open = -1, close = -1;
        int separator = -1, op = -1; // -1: none
    };

    bool opens(int i) const { return m_t.is(i, "(") || m_t.is(i, "[") || m_t.is(i, "{"); }
    bool closes(int i) const { return m_t.is(i, ")") || m_t.is(i, "]") || m_t.is(i, "}"); }
    bool operates(int i) const { return m_t.is(i, "*") || m_t.is(i, "+") || m_t.is(i, "?"); }
    // the bracket that closes the one at i, or the text's end
    int closing(int i) const { return m_closing[size_t(i)]; }

    // the rule of a macro_rules! that i is in, its brackets and arrow too
    bool inside(int i)
    {
        for (int k = 0; k < i; ++k) {
            if (!m_t.is(k, "macro_rules") || !m_t.is(k + 1, "!") || !m_t.isName(k + 2) || !opens(k + 3))
                continue;
            const int end = closing(k + 3);
            if (i > k + 3 && i < end)
                return rule(k + 4, end, i);
            k = end;
        }
        return false;
    }
    bool rule(int k, int end, int i)
    {
        while (k < end) {
            // (a comment, or the ; before the next)
            if (!opens(k)) {
                ++k;
                continue;
            }
            Rule r;
            r.open = k;
            r.close = closing(k);
            // (one not closed yet: the rest of the file is no pattern)
            if (r.close >= end)
                return false;
            for (k = r.close + 1; k < end && m_t.kind(k) == Comment;)
                ++k;
            if (m_t.is(k, "=>")) {
                r.arrow = k++;
                while (k < end && m_t.kind(k) == Comment)
                    ++k;
                if (opens(k)) {
                    r.from = k;
                    r.to = closing(k);
                    k = r.to + 1;
                }
            }
            // (nor is what comes after a macro that is not: `fn main() {`)
            if (r.arrow < 0 && end >= m_t.size())
                continue;
            if (i >= r.open && i < k) {
                m_rule = r;
                return true;
            }
        }
        return false;
    }

    // the repetition whose `$` or `(` is at i, if one is
    Group group(int dollar) const
    {
        Group g;
        if (!m_t.is(dollar, "$") || !m_t.is(dollar + 1, "("))
            return g;
        g.dollar = dollar;
        g.open = dollar + 1;
        g.close = closing(g.open);
        int k = g.close + 1;
        if (!operates(k)) {
            g.separator = k++;
            // (&& and || are two marks here)
            if (!operates(k) && m_t.kind(k) == Mark && m_t.touches(k - 1))
                ++k;
        }
        if (operates(k))
            g.op = k;
        else
            g.dollar = -1;
        return g;
    }
    // how many repetitions of from..to a place is inside
    int depthOf(int i, int from, int to) const
    {
        int depth = 0;
        for (int k = from; k < i && k < to; ++k) {
            const Group g = group(k);
            if (g.dollar >= 0 && i > g.open && i < g.close)
                ++depth;
        }
        return depth;
    }

    WordDoc said(const QString &key, const QString &signature = QString(), const QString &before = QString()) const
    {
        const Entry e = table(m_q.folder, "words.tsv")->one(QStringLiteral("rust:") + key);
        WordDoc out;
        if (!e.isValid())
            return out;
        out.text = joined({fence(QStringLiteral("rust"), signature.isEmpty() ? e.signature : signature), before, e.text});
        out.source = QStringLiteral("Rust");
        return out;
    }

    WordDoc part(int i, const QString &name)
    {
        const bool pattern = i <= m_rule.close;
        if (i == m_rule.arrow)
            return said(QStringLiteral("$=>"));
        if (i == m_rule.open || i == m_rule.close)
            return said(QStringLiteral("$(pattern)"));
        if (i == m_rule.from || i == m_rule.to)
            return said(QStringLiteral("$=>{}"));
        if (name == u"$crate")
            return said(name);
        // $x:expr, over any part of it
        if (pattern) {
            const int at = name.startsWith(u'$') ? i : name == u":" ? i - 1 : i - 2;
            if (at > m_rule.open && taken(at))
                return metavariable(at, i);
        }
        if (!pattern && name.size() > 1 && name.startsWith(u'$')) {
            for (int k = m_rule.open + 1; k < m_rule.close; ++k) {
                if (m_t.at(k) == name && taken(k))
                    return metavariable(k, i);
            }
            return WordDoc();
        }
        return repetition(i, pattern ? m_rule.open + 1 : m_rule.from + 1);
    }
    bool taken(int k) const
    {
        return m_t.at(k).size() > 1 && m_t.at(k).startsWith(u'$') && m_t.is(k + 1, ":") && m_t.isName(k + 2);
    }
    // the one the pattern names at `k`, asked about at `i`
    WordDoc metavariable(int k, int i) const
    {
        const QString kind = m_t.at(k + 2).toString();
        const QString signature = m_t.at(k).toString() + u':' + kind;
        QStringList before;
        if (i > m_rule.close)
            before << QStringLiteral("Put in here: what the rule's pattern took as `%1`.").arg(signature);
        if (const int depth = depthOf(k, m_rule.open + 1, m_rule.close); depth > 0 && i != k + 2)
            before << (depth == 1 ? QStringLiteral("It is taken in a repetition, so there is one for each time: it can only be put in inside a `$( )`.")
                                  : QStringLiteral("It is taken in a repetition inside a repetition (%1 deep): it can only be put in inside as many `$( )`.").arg(depth));
        return said(QStringLiteral("$:") + kind, signature, before.join(QStringLiteral("\n\n")));
    }
    // $( ... ) with its separator and operator, over any of its marks
    WordDoc repetition(int i, int from) const
    {
        for (int k = i; k >= from; --k) {
            const Group g = group(k);
            if (g.dollar < 0 || !(i == g.dollar || i == g.open || (i >= g.close && i <= g.op)))
                continue;
            const QString op = m_t.at(g.op).toString();
            const QString inner = m_q.text.mid(m_t.end(g.open), m_t.start(g.close) - m_t.end(g.open));
            const QString after = m_q.text.mid(m_t.start(g.close), m_t.end(g.op) - m_t.start(g.close));
            if (inner.trimmed() == u"," && op == u"?")
                return said(QStringLiteral("$(,)?"));
            const bool brief = inner.size() <= 60 && !inner.contains(u'\n');
            const Entry times = table(m_q.folder, "words.tsv")->one(QStringLiteral("rust:$()") + op);
            QString before = times.text;
            if (g.separator >= 0)
                before += QStringLiteral(" With `%1` between two of them.").arg(m_q.text.mid(m_t.start(g.separator), m_t.end(g.op - 1) - m_t.start(g.separator)));
            return said(QStringLiteral("$()"), u'$' + (brief ? u'(' + inner : QStringLiteral("( ... ")) + after, before);
        }
        return WordDoc();
    }

    const WordQuery &m_q;
    const Text &m_t;
    std::vector<int> m_closing;
    Rule m_rule;
};

// println!, vec!: one of the standard library's, unless the text has its own
Entry rustMacroCall(const WordQuery &q, const Text &t, int i)
{
    if (!t.is(i + 1, "!") || !t.touches(i) || (t.is(i + 2, "=") && t.touches(i + 1)))
        return Entry();
    for (int k = 0; k + 2 < t.size(); ++k) {
        if (t.is(k, "macro_rules") && t.is(k + 1, "!") && t.at(k + 2) == t.at(i))
            return Entry();
    }
    const QString name = t.at(i).toString() + u'!';
    const Entry e = table(q.folder, "rust.tsv")->one(name);
    return e.isValid() ? e : table(q.folder, "words.tsv")->one(QStringLiteral("rust:") + name);
}

} // namespace

WordDoc wordDoc(const WordQuery &q)
{
    WordDoc out;
    if (q.languageId.isEmpty() || q.pos < 0 || q.pos >= q.text.size())
        return out;
    const bool js = q.languageId.startsWith(QLatin1String("javascript")) || q.languageId.startsWith(QLatin1String("typescript"));
    const bool qml = q.languageId == QLatin1String("qml");
    const bool python = q.languageId == QLatin1String("python");
    const bool rust = q.languageId == QLatin1String("rust");
    const bool cLike = q.languageId == QLatin1String("c") || q.languageId == QLatin1String("cpp") || q.languageId == QLatin1String("java");
    const Tongue *other = tongue(q.languageId);
    const bool net = q.languageId == QLatin1String("csharp") || q.languageId == QLatin1String("vb");
    if (!js && !qml && !python && !rust && !cLike && !other && !net)
        return out;

    const Text text(q.text, q.languageId);
    const int i = text.over(q.pos);
    if (i < 0)
        return out;
    out.prose = text.kind(i) == Comment || text.kind(i) == String;
    if (rust && !out.prose) {
        const WordDoc macro = RustMacro(q, text).word(i);
        if (!macro.text.isEmpty())
            return macro;
    }
    if (text.kind(i) != Name)
        return out;
    const QString name = text.at(i).toString();
    if (js)
        return jsWord(q, text, i, false);
    if (qml)
        return Qml(q, text).word(i);
    if (python)
        return pythonWord(q, text, i);
    if (net)
        return netWord(q, text, i, q.languageId == QLatin1String("vb"));
    if (other)
        return tongueWord(q, *other, text, i);
    // a member or a path's part is never the keyword or the primitive
    if (text.is(i - 1, ".") || (text.is(i - 1, "::") && !rust))
        return out;
    const Entry call = rust ? rustMacroCall(q, text, i) : Entry();
    const Entry e = call.isValid() ? call
                         : rust ? table(q.folder, "rust.tsv")->one(name)
                         : table(q.folder, "words.tsv")->one(q.languageId + u':' + name);
    if (!e.isValid())
        return out;
    out.text = joined({fence(q.languageId, e.signature), e.text, e.of.isEmpty() ? QString() : QStringLiteral("*Since %1.*").arg(e.of)});
    out.source = rust ? QStringLiteral("Rust") : q.languageId == u"java" ? QStringLiteral("Java") : q.languageId == u"cpp" ? QStringLiteral("C++") : QStringLiteral("C");
    return out;
}

} // namespace criticality
