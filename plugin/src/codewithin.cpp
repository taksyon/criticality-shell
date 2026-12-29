// plugin/src/codewithin.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codewithin.h"
#include "codeassist.h"
#include "codeplaces.h"
#include "fileutil.h"
#include "languageclient.h"
#include "pythondocs.h"
#include "wordtext.h"

#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QTextDocument>
#include <QThreadPool>

#include <algorithm>
#include <utility>

using criticality::Place;
using criticality::samePath;
using criticality::uriOf;
using criticality::words::Name;
using criticality::words::Text;

namespace {

constexpr int AgainMs = 500;
constexpr int MostTries = 12;
constexpr int PatienceMs = 700;
// files opened for the cards at once
constexpr int MostOpened = 8;
// (as codehover.cpp)
constexpr int ContentModified = -32801;
constexpr int ServerCancelled = -32802;

// tokens looked at either side of a name for its declaration, and in the
// body after it
constexpr int HeadTokens = 400;
constexpr int BodyTokens = 3000;

// a fence's name for a language as the servers call it
QString idOf(const QString &lang)
{
    static const QHash<QString, QString> ids = {
        {QStringLiteral("js"), QStringLiteral("javascript")},    {QStringLiteral("jsx"), QStringLiteral("javascriptreact")},
        {QStringLiteral("ts"), QStringLiteral("typescript")},    {QStringLiteral("tsx"), QStringLiteral("typescriptreact")},
        {QStringLiteral("py"), QStringLiteral("python")},        {QStringLiteral("rs"), QStringLiteral("rust")},
        {QStringLiteral("c++"), QStringLiteral("cpp")},          {QStringLiteral("objective-cpp"), QStringLiteral("cpp")},
        {QStringLiteral("objective-c"), QStringLiteral("c")},    {QStringLiteral("cs"), QStringLiteral("csharp")},
        {QStringLiteral("golang"), QStringLiteral("go")},        {QStringLiteral("sh"), QStringLiteral("shellscript")},
        {QStringLiteral("bash"), QStringLiteral("shellscript")}, {QStringLiteral("shell"), QStringLiteral("shellscript")}};
    const QString low = lang.trimmed().toLower();
    return ids.value(low, low);
}

// what a file opened for a card is to the server: what the buffer is, as one
// server speaks for both, but for the one that has four names for its files
// and reads each by its own (a .d.ts from a .js is no JavaScript)
QString idFor(const QString &path, const QString &buffers)
{
    if (!buffers.startsWith(u"javascript") && !buffers.startsWith(u"typescript"))
        return buffers;
    static const QHash<QString, QString> ids = {
        {QStringLiteral("ts"), QStringLiteral("typescript")},  {QStringLiteral("mts"), QStringLiteral("typescript")},
        {QStringLiteral("cts"), QStringLiteral("typescript")}, {QStringLiteral("tsx"), QStringLiteral("typescriptreact")},
        {QStringLiteral("js"), QStringLiteral("javascript")},  {QStringLiteral("mjs"), QStringLiteral("javascript")},
        {QStringLiteral("cjs"), QStringLiteral("javascript")}, {QStringLiteral("jsx"), QStringLiteral("javascriptreact")}};
    return ids.value(path.mid(path.lastIndexOf(u'.') + 1).toLower(), buffers);
}

// a declaration ends with its line there, unless a bracket is open
bool byLine(const QString &lang)
{
    return lang == u"python" || lang == u"go" || lang == u"lua" || lang == u"qml" || lang.startsWith(u"javascript")
           || lang.startsWith(u"typescript");
}

bool opens(const Text &t, int i)
{
    return t.is(i, "(") || t.is(i, "[") || t.is(i, "{");
}
bool shuts(const Text &t, int i)
{
    return t.is(i, ")") || t.is(i, "]") || t.is(i, "}");
}

struct Span {
    int from = 0; // tokens, both of it
    int to = -1;
};

// what stands before the name at d and belongs to it: its return type, its
// template's parameters, `pub fn`. `one`: it is one of several between
// commas (a parameter).
int headFrom(const Text &t, int d, bool lines, bool *one)
{
    int depth = 0, angle = 0;
    int i = d;
    while (i > 0 && d - i < HeadTokens) {
        const int k = i - 1;
        const bool flat = depth == 0 && angle == 0;
        if (t.kind(k) == criticality::words::Comment || (lines && depth == 0 && t.beginsLine(i)))
            break;
        if (shuts(t, k)) {
            if (t.is(k, "}") && depth == 0)
                break;
            ++depth;
        } else if (opens(t, k)) {
            if (depth == 0) {
                *one = !t.is(k, "{");
                break;
            }
            --depth;
        } else if (depth == 0 && t.is(k, ">")) {
            ++angle;
        } else if (depth == 0 && t.is(k, "<")) {
            if (angle == 0) {
                *one = true;
                break;
            }
            --angle;
        } else if (depth == 0 && (t.is(k, ";") || (angle == 0 && t.is(k, ":")))) {
            break;
        } else if (flat && t.is(k, ",")) {
            *one = true;
            break;
        }
        i = k;
    }
    return i;
}

// to the end of the declaration, its body left out: `body` is where that
// opens, -1 for none
int headTo(const Text &t, int d, bool lines, bool one, bool python, int *body)
{
    const bool block = python && (t.is(d - 1, "def") || t.is(d - 1, "class"));
    int depth = 0, angle = 0;
    int k = d + 1;
    for (; k < t.size() && k - d < HeadTokens; ++k) {
        if (lines && depth == 0 && t.beginsLine(k))
            break;
        if (t.is(k, "{") && depth == 0) {
            *body = k;
            break;
        }
        if (opens(t, k)) {
            ++depth;
        } else if (shuts(t, k)) {
            if (depth-- == 0)
                break;
        } else if (depth == 0) {
            if (t.is(k, ";") || (block && t.is(k, ":")))
                break;
            if (!one)
                continue;
            if (t.is(k, "<"))
                ++angle;
            else if (t.is(k, ">") && angle-- == 0)
                break;
            else if (angle == 0 && t.is(k, ","))
                break;
        }
    }
    return k - 1;
}

// the head of what the name at d is written in (an impl, a class): what
// stands before the brace open round it
Span roundIt(const Text &t, int d)
{
    int depth = 0;
    for (int k = d - 1; k >= 0; --k) {
        if (t.is(k, "}")) {
            ++depth;
        } else if (t.is(k, "{") && depth-- == 0) {
            int from = k;
            while (from > 0 && k - from < HeadTokens && !t.is(from - 1, ";") && !t.is(from - 1, "{") && !t.is(from - 1, "}")
                   && t.kind(from - 1) != criticality::words::Comment)
                --from;
            return {from, k - 1};
        }
    }
    return {};
}

int next(const Text &t, int i, int by)
{
    do
        i += by;
    while (i >= 0 && i < t.size() && t.kind(i) == criticality::words::Comment);
    return i;
}

// `name: Type`, `name=value` between the round brackets of a head: the
// parameter's own name, of which the head says all there is. Python's may
// have neither.
bool isParameter(const Text &t, int i, bool python)
{
    const bool rest = t.is(i - 1, ".") && t.is(i - 2, "."); // ...values
    if (!t.is(i - 1, "(") && !t.is(i - 1, ",") && !t.is(i - 1, "*") && !rest)
        return false;
    int depth = 0, k = i - 1;
    for (; k >= 0; --k) {
        if (shuts(t, k))
            ++depth;
        else if (opens(t, k) && depth-- == 0)
            break;
    }
    if (k < 0 || !t.is(k, "("))
        return false;
    if (t.is(i + 1, ":") || t.is(i + 1, "?") || t.is(i + 1, "="))
        return true;
    return python && (t.is(i + 1, ",") || t.is(i + 1, ")") || t.is(i + 1, "["));
}

} // namespace

namespace criticality {

int declaredAt(const QString &text, const QString &languageId, int at, const QString &code, int pos, bool inlined)
{
    const Text card(code, languageId), t(text, languageId);
    const int w = card.over(pos), d = t.over(at);
    if (w < 0 || card.kind(w) != Name || d < 0 || t.kind(d) != Name)
        return -1;
    const QStringView word = card.at(w);
    const QStringView before = inlined ? QStringView() : card.at(next(card, w, -1)), after = inlined ? QStringView() : card.at(next(card, w, 1));

    // the places of a span with the word in it, and of those the ones that
    // stand between the same two neighbours as on the card
    const auto find = [&](Span span, int least) {
        int best = -1, found = -1;
        bool told = true;
        for (int i = span.from; i <= span.to && i < t.size(); ++i) {
            if (i == d || t.kind(i) != Name || t.at(i) != word)
                continue;
            const QStringView b = t.at(next(t, i, -1)), a = t.at(next(t, i, 1));
            const int score = int(!before.isEmpty() && b == before) + int(!after.isEmpty() && a == after);
            if (score > best) {
                best = score;
                found = i;
                told = true;
            } else if (score == best) {
                // (twice between the same two is twice the same; else which
                // of them it is, is not known)
                told = told && score > 0 && b == t.at(next(t, found, -1)) && a == t.at(next(t, found, 1));
            }
        }
        return found >= 0 && told && best >= least ? t.start(found) : -1;
    };

    const bool lines = byLine(languageId);
    bool one = false;
    int body = -1;
    const int from = headFrom(t, d, lines, &one);
    const int to = headTo(t, d, lines, one, languageId == u"python", &body);
    int place = find({from, to}, 0);
    if (place >= 0 || inlined)
        return place;
    // a struct's fields, which some cards show, where the card has a body
    // too; and Rust's and C++'s own: `impl<T> Vec<T>` over the function
    if (body >= 0 && code.contains(u'{')) {
        int depth = 0, end = body;
        for (; end < t.size() && end - body < BodyTokens; ++end) {
            if (t.is(end, "{"))
                ++depth;
            else if (t.is(end, "}") && --depth == 0)
                break;
        }
        place = find({body + 1, end - 1}, 2);
    }
    if (place < 0 && !one) {
        if (const Span round = roundIt(t, d); round.to >= round.from)
            place = find(round, 1);
    }
    return place;
}

} // namespace criticality

CodeWithin::CodeWithin(CodeAssist *assist) : QObject(assist), m_assist(assist)
{
    m_again.setSingleShot(true);
    m_again.setInterval(AgainMs);
    connect(&m_again, &QTimer::timeout, this, [this] {
        if (m_active && m_what)
            (this->*m_what)();
    });
    m_patience.setSingleShot(true);
    m_patience.setInterval(PatienceMs);
    connect(&m_patience, &QTimer::timeout, this, [this] {
        if (m_active && m_wordsDone && !m_words.text.isEmpty())
            say(false);
    });
}

CodeWithin::~CodeWithin() = default;

void CodeWithin::cancel()
{
    ++m_seq;
    m_active = false;
    m_again.stop();
    m_patience.stop();
    if (m_id >= 0 && m_asked)
        m_asked->cancel(m_id);
    m_id = -1;
}

void CodeWithin::done()
{
    cancel();
    while (!m_opened.isEmpty())
        close(m_opened.last().path);
}

void CodeWithin::serverGone()
{
    m_again.stop();
    if (m_id >= 0 && m_asked)
        m_asked->cancel(m_id);
    m_id = -1;
    while (!m_opened.isEmpty())
        close(m_opened.last().path);
    if (m_active && !m_serverDone)
        serverDone();
}
void CodeWithin::ask(int ticket, const QVariantMap &word)
{
    cancel();
    const QVariantMap about = word.value(QStringLiteral("about")).toMap();
    m_ticket = ticket;
    m_code = word.value(QStringLiteral("code")).toString();
    m_pos = word.value(QStringLiteral("pos")).toInt();
    m_lang = idOf(word.value(QStringLiteral("lang")).toString());
    m_kind = word.value(QStringLiteral("kind")).toString();
    m_plain = word.value(QStringLiteral("plain")).toBool();
    m_aboutPath = about.value(QStringLiteral("path")).toString();
    m_aboutLine = about.value(QStringLiteral("line")).toInt();
    m_aboutColumn = about.value(QStringLiteral("column")).toInt();
    m_aboutWord = about.value(QStringLiteral("word")).toString();
    m_ours = about.value(QStringLiteral("ours")).toBool();
    m_path.clear();
    m_server = {};
    m_words = {};
    m_constant = false;
    m_said.clear();
    m_tries = 0;
    m_active = true;

    const Text text(m_code, m_lang);
    const int i = text.over(m_pos);
    m_word = i >= 0 && text.kind(i) == Name ? text.at(i).toString() : QString();
    // the name the card is about says nothing new, nor does a parameter's
    if (m_word.isEmpty() || m_word == m_aboutWord || (m_kind == u"head" && isParameter(text, i, m_lang == u"python"))) {
        m_serverDone = m_wordsDone = true;
        say(true);
        return;
    }
    // (an example's names are its own)
    m_serverDone = m_aboutPath.isEmpty() || m_kind == u"block";
    // (a docstring sent plain is prose: its `in` and `for` are no keywords)
    m_wordsDone = m_plain || m_assist->docsFolder().isEmpty();
    if (!m_serverDone)
        m_patience.start();
    if (!m_wordsDone)
        askWords();
    if (!m_serverDone)
        askWhere();
    settle();
}

// ---- the shell's own ----------------------------------------------------------

void CodeWithin::askWords()
{
    const criticality::WordQuery query{m_lang, m_code, m_pos, m_assist->docsFolder()};
    QPointer<CodeWithin> self(this);
    fileutil::pool()->start([self, query, seq = m_seq, ours = m_ours, head = m_kind == u"head", inlined = m_kind == u"inline", word = m_word] {
        criticality::WordDoc found = criticality::wordDoc(query);
        const auto from = [&found](const char *who) { return found.source.startsWith(QLatin1String(who)); };
        // `Rectangle : Item`, how Qt's docs write what a type is made from
        // and a property's type
        if (ours && head && found.text.isEmpty() && query.languageId == u"qml" && word.at(0).isUpper()
            && QStringView(query.text).left(query.pos).contains(u':'))
            found = criticality::wordDoc({query.languageId, word + QStringLiteral(" {}"), 0, query.folder});
        // a type known by its name alone may be another one of that name;
        // and the card's code is no file, to declare anything
        if (from("this file") || (!ours && (from(".NET") || from("Qt "))))
            found = {};
        // `object` in the words is as soon the parameter
        if (inlined && !found.python.isEmpty() && !word.at(0).isUpper())
            found = {};
        fileutil::post([self, found, seq] {
            if (!self || seq != self->m_seq)
                return;
            self->m_words = found;
            if (!found.python.isEmpty()) {
                self->askPython(found.python);
                return;
            }
            self->m_wordsDone = true;
            self->settle();
        });
    });
}

void CodeWithin::askPython(const QString &name)
{
    m_words.python.clear();
    QPointer<CodeWithin> self(this);
    PythonDocs::instance()->ask(m_assist->pythonHelper(), name, [self, seq = m_seq](const PythonDocs::Answer &a) {
        if (!self || seq != self->m_seq)
            return;
        self->m_words.text = a.text;
        self->m_words.source = a.source;
        self->m_constant = a.constant;
        self->m_wordsDone = true;
        self->settle();
    });
}

// ---- the files opened for the cards ----------------------------------------------

const CodeWithin::Opened *CodeWithin::opened(const QString &path) const
{
    for (const Opened &o : m_opened) {
        if (o.path == path && o.client == m_assist->client())
            return &o;
    }
    return nullptr;
}

void CodeWithin::close(const QString &path)
{
    for (int i = int(m_opened.size()) - 1; i >= 0; --i) {
        if (m_opened.at(i).path != path)
            continue;
        const Opened o = m_opened.takeAt(i);
        if (o.client && o.client->isAlive())
            o.client->tell(QStringLiteral("textDocument/didClose"),
                           QJsonObject{{QStringLiteral("textDocument"), QJsonObject{{QStringLiteral("uri"), o.uri}}}});
    }
}

void CodeWithin::letGo(const LanguageClient *client, const QString &path)
{
    for (CodeAssist *a : std::as_const(CodeAssist::everyAssist())) {
        QStringList theirs;
        for (const Opened &o : std::as_const(a->m_within->m_opened)) {
            if (o.client == client && samePath(o.path, path))
                theirs << o.path;
        }
        for (const QString &p : std::as_const(theirs))
            a->m_within->close(p);
    }
}

// how the server knows a file that is open on it ("" it is not)
QString CodeWithin::uriFor(const QString &path)
{
    if (const CodeAssist *a = CodeAssist::openOn(m_assist->client(), path))
        return a->m_uri;
    const Opened *o = opened(path);
    return o ? o->uri : QString();
}

// ---- the server ---------------------------------------------------------------

bool CodeWithin::busy() const
{
    const LanguageClient *c = m_assist->client();
    return c && c->isReady() && (!c->progress().isEmpty() || c->readyFor() < 5000);
}

bool CodeWithin::again(const QJsonObject &error, void (CodeWithin::*what)())
{
    const int code = error.value(QStringLiteral("code")).toInt();
    if (++m_tries > MostTries || !(busy() || code == ContentModified || code == ServerCancelled))
        return false;
    m_what = what;
    m_again.start();
    return true;
}

void CodeWithin::serverDone()
{
    m_serverDone = true;
    settle();
}

// where the name the card is about is declared
void CodeWithin::askWhere()
{
    LanguageClient *c = m_assist->client();
    const QString uri = c ? uriFor(m_aboutPath) : QString();
    if (!c || !c->isReady() || !c->canHover() || !c->canDefinition() || uri.isEmpty()) {
        serverDone();
        return;
    }
    m_assist->flushChange();
    const QJsonObject params{
        {QStringLiteral("textDocument"), QJsonObject{{QStringLiteral("uri"), uri}}},
        {QStringLiteral("position"), QJsonObject{{QStringLiteral("line"), m_aboutLine}, {QStringLiteral("character"), m_aboutColumn}}}};
    m_asked = c;
    QPointer<CodeWithin> self(this);
    m_id = c->call(QStringLiteral("textDocument/definition"), params, [self, seq = m_seq](const QJsonValue &result, const QJsonObject &error) {
        if (self && seq == self->m_seq && !self->m_serverDone)
            self->onWhere(result, error);
    });
}

void CodeWithin::onWhere(const QJsonValue &result, const QJsonObject &error)
{
    m_id = -1;
    const QList<Place> found = error.isEmpty() ? criticality::placesOf(result) : QList<Place>();
    if (found.isEmpty() && again(error, &CodeWithin::askWhere))
        return;
    // (declared in several places: which one the card is of is not said)
    if (found.size() != 1) {
        serverDone();
        return;
    }
    const Place place = found.first();
    if (const CodeAssist *a = CodeAssist::openOn(m_assist->client(), place.path)) {
        lookIn(a->m_openPath, place.line, place.column, a->m_document->text());
        return;
    }
    if (const Opened *o = opened(place.path)) {
        lookIn(o->path, place.line, place.column, o->text);
        return;
    }
    QPointer<CodeWithin> self(this);
    fileutil::pool()->start([self, place, seq = m_seq] {
        QString text;
        // (a pipe would be waited on for ever)
        QFile f(place.path);
        const QFileInfo info(place.path);
        if (info.isFile() && info.size() <= criticality::MaxPlaceBytes && f.open(QIODevice::ReadOnly))
            text = QString::fromUtf8(f.readAll());
        fileutil::post([self, place, seq, text] {
            if (self && seq == self->m_seq)
                self->lookIn(place.path, place.line, place.column, text);
        });
    });
}

// the word looked for in the declaration at that place of the file
void CodeWithin::lookIn(const QString &path, int line, int column, const QString &text)
{
    if (m_serverDone)
        return;
    const auto startOf = [&text](int l) {
        qsizetype at = 0;
        while (l-- > 0) {
            at = text.indexOf(u'\n', at) + 1;
            if (at == 0)
                return qsizetype(-1);
        }
        return at;
    };
    LanguageClient *c = m_assist->client();
    const qsizetype start = startOf(line);
    if (!c || !c->isReady() || start < 0 || text.isEmpty()) {
        serverDone();
        return;
    }
    const QString lang = idFor(path, m_assist->document() ? m_assist->document()->languageId() : m_lang);
    QPointer<CodeWithin> self(this);
    fileutil::pool()->start([self, path, text, lang, at = int(start) + column, code = m_code, pos = m_pos, inlined = m_kind == u"inline", seq = m_seq] {
        const int found = criticality::declaredAt(text, lang, at, code, pos, inlined);
        fileutil::post([self, path, text, lang, found, seq] {
            if (!self || seq != self->m_seq || self->m_serverDone)
                return;
            LanguageClient *c = self->m_assist->client();
            if (found < 0 || !c || !c->isReady()) {
                self->serverDone();
                return;
            }
            const QStringView before = QStringView(text).left(found);
            self->m_path = path;
            self->m_line = int(before.count(u'\n'));
            self->m_column = found - int(before.lastIndexOf(u'\n')) - 1;
            if (self->uriFor(path).isEmpty()) {
                // (another buffer's cards may have it open yet)
                letGo(c, path);
                if (self->m_opened.size() >= MostOpened)
                    self->close(self->m_opened.first().path);
                const Opened o{c, path, uriOf(path), text};
                c->tell(QStringLiteral("textDocument/didOpen"),
                        QJsonObject{{QStringLiteral("textDocument"),
                                     QJsonObject{{QStringLiteral("uri"), o.uri},
                                                 {QStringLiteral("languageId"), lang},
                                                 {QStringLiteral("version"), 1},
                                                 {QStringLiteral("text"), text}}}});
                self->m_opened.append(o);
            }
            self->m_tries = 0;
            self->askServer();
        });
    });
}

// what it is, where it stands
void CodeWithin::askServer()
{
    LanguageClient *c = m_assist->client();
    const QString uri = c ? uriFor(m_path) : QString();
    if (!c || !c->isReady() || uri.isEmpty()) {
        serverDone();
        return;
    }
    const QJsonObject params{
        {QStringLiteral("textDocument"), QJsonObject{{QStringLiteral("uri"), uri}}},
        {QStringLiteral("position"), QJsonObject{{QStringLiteral("line"), m_line}, {QStringLiteral("character"), m_column}}}};
    m_asked = c;
    QPointer<CodeWithin> self(this);
    m_id = c->call(QStringLiteral("textDocument/hover"), params, [self, seq = m_seq](const QJsonValue &result, const QJsonObject &error) {
        if (self && seq == self->m_seq && !self->m_serverDone)
            self->onReply(result, error);
    });
}

void CodeWithin::onReply(const QJsonValue &result, const QJsonObject &error)
{
    m_id = -1;
    bool markdown = false;
    QString text;
    if (error.isEmpty() && result.isObject())
        text = CodeAssist::hoverText(result.toObject().value(QStringLiteral("contents")), &markdown).trimmed();
    if (text.isEmpty() && again(error, &CodeWithin::askServer))
        return;
    m_server = criticality::tidyHover(text, markdown, m_assist->document() ? m_assist->document()->languageId() : m_lang);
    serverDone();
}

// ---- the answer -----------------------------------------------------------------

void CodeWithin::settle()
{
    if (!m_active || !m_wordsDone)
        return;
    if (m_serverDone)
        say(true);
    else if (!m_patience.isActive() && !m_words.text.isEmpty())
        say(false);
}

void CodeWithin::say(bool whole)
{
    const criticality::Hover all = criticality::mergeHover(m_server, m_words, m_lang, m_constant);
    const LanguageClient *c = m_assist->client();
    const QString waits = whole || !c ? QString() : QStringLiteral("asking %1").arg(c->serverName());
    if (whole) {
        m_active = false;
        m_patience.stop();
        m_again.stop();
    }
    const QString said = all.text + QChar(0) + waits;
    if (!whole && said == m_said)
        return;
    m_said = said;
    const bool ours = !m_words.text.isEmpty() && all.text.startsWith(m_words.text);
    Q_EMIT m_assist->hoveredWithin(m_ticket, {{QStringLiteral("text"), all.text},
                                              {QStringLiteral("markdown"), all.markdown},
                                              {QStringLiteral("source"), all.source},
                                              {QStringLiteral("waits"), waits},
                                              {QStringLiteral("about"), QVariantMap{{QStringLiteral("path"), ours ? QString() : m_path},
                                                                                    {QStringLiteral("line"), m_line},
                                                                                    {QStringLiteral("column"), m_column},
                                                                                    {QStringLiteral("word"), m_word},
                                                                                    {QStringLiteral("ours"), ours}}}});
}
