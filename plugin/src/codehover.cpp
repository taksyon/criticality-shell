// plugin/src/codehover.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codehover.h"
#include "codeassist.h"
#include "fileutil.h"
#include "languageclient.h"
#include "pythondocs.h"

#include <QJSEngine>
#include <QJSValue>
#include <QQmlEngine>
#include <QTextBlock>
#include <QTextDocument>
#include <QThreadPool>

namespace {

constexpr int AgainMs = 500;
constexpr int PatienceMs = 700;
// what a server answers while it has not read the text it was sent, or has
// thrown the question away (LSP's ContentModified, ServerCancelled)
constexpr int ContentModified = -32801;
constexpr int ServerCancelled = -32802;

bool wordChar(QChar c)
{
    return c.isLetterOrNumber() || c == u'_' || c == u'$';
}

} // namespace

CodeHover::CodeHover(CodeAssist *assist) : QObject(assist), m_assist(assist)
{
    m_again.setSingleShot(true);
    m_again.setInterval(AgainMs);
    connect(&m_again, &QTimer::timeout, this, &CodeHover::askServer);
    m_patience.setSingleShot(true);
    m_patience.setInterval(PatienceMs);
    connect(&m_patience, &QTimer::timeout, this, [this] {
        m_late = true;
        settle();
        if (m_active)
            say(false);
    });
}

void CodeHover::cancel()
{
    ++m_seq;
    m_active = false;
    m_again.stop();
    m_patience.stop();
    if (m_id >= 0 && m_asked)
        m_asked->cancel(m_id);
    m_id = -1;
}

void CodeHover::ask(int pos, bool keyed)
{
    cancel();
    CodeDocument *d = m_assist->document();
    if (!d || !d->document()) {
        sayNothing(pos);
        return;
    }
    const QTextDocument *doc = d->document();
    m_pos = m_at = pos;
    if (keyed && pos > 0 && !wordChar(doc->characterAt(pos)) && wordChar(doc->characterAt(pos - 1)))
        m_at = pos - 1;
    // the space between words is nothing
    const QChar here = doc->characterAt(m_at);
    if (here.isSpace() || here.isNull()) {
        sayNothing(pos);
        return;
    }
    m_active = true;
    m_revision = d->revision();
    m_serverDone = m_wordsDone = false;
    m_pythonDone = true;
    m_constant = false;
    m_late = false;
    m_server = {};
    m_words = {};
    m_said = QString();
    m_patience.start();
    askServer();
    askWords();
}

// ---- the server -------------------------------------------------------------

// it runs, but is not to be believed when it says it knows nothing
bool CodeHover::busy() const
{
    const LanguageClient *c = m_assist->client();
    return c && c->isAlive() && (!c->isReady() || !c->progress().isEmpty() || c->readyFor() < 5000);
}

QString CodeHover::waitingFor() const
{
    const LanguageClient *c = m_assist->client();
    if (!c || !c->isAlive())
        return QString();
    if (!c->isReady())
        return QStringLiteral("%1 is starting").arg(c->serverName());
    return c->progress().isEmpty() ? QStringLiteral("asking %1").arg(c->serverName())
                                   : QStringLiteral("%1: %2").arg(c->serverName(), c->progress());
}

void CodeHover::serverMoved()
{
    if (m_active && !m_serverDone && m_id < 0)
        askServer();
}

void CodeHover::askServer()
{
    if (!m_active || m_serverDone || m_id >= 0)
        return;
    LanguageClient *c = m_assist->client();
    // none, off, failed; or this buffer is not one it is given (too big)
    if (!c || !c->isAlive() || (c->isReady() && (!m_assist->connected() || !c->canHover()))) {
        m_serverDone = true;
        settle();
        return;
    }
    // still starting: serverMoved() comes back here
    if (!c->isReady())
        return;
    m_assist->flushChange();
    const QJsonObject params{{QStringLiteral("textDocument"), m_assist->textDocumentId()},
                             {QStringLiteral("position"), m_assist->position(m_at)}};
    m_asked = c;
    QPointer<CodeHover> self(this);
    m_id = c->call(QStringLiteral("textDocument/hover"), params,
                   [self, seq = m_seq](const QJsonValue &result, const QJsonObject &error) {
                       if (self && seq == self->m_seq)
                           self->onReply(result, error);
                   });
}

void CodeHover::onReply(const QJsonValue &result, const QJsonObject &error)
{
    m_id = -1;
    if (!m_assist->document() || m_assist->document()->revision() != m_revision) {
        cancel();
        Q_EMIT stale();
        return;
    }
    const int code = error.value(QStringLiteral("code")).toInt();
    bool markdown = false;
    QString text;
    if (error.isEmpty() && result.isObject())
        text = CodeAssist::hoverText(result.toObject().value(QStringLiteral("contents")), &markdown).trimmed();
    if (text.isEmpty() && (busy() || code == ContentModified || code == ServerCancelled)) {
        m_again.start();
        settle();
        return;
    }
    m_server = criticality::tidyHover(text, markdown, m_assist->document()->languageId());
    m_serverDone = true;
    settle();
}

// ---- the shell's own ----------------------------------------------------------

void CodeHover::askWords()
{
    CodeDocument *d = m_assist->document();
    const qint64 limit = d->highlightBytes();
    if (m_assist->docsFolder().isEmpty() || (limit > 0 && d->document()->characterCount() > limit)) {
        m_wordsDone = true;
        settle();
        return;
    }
    const criticality::WordQuery query{d->languageId(), d->text(), m_at, m_assist->docsFolder()};
    QPointer<CodeHover> self(this);
    fileutil::pool()->start([self, query, seq = m_seq] {
        const criticality::WordDoc found = criticality::wordDoc(query);
        fileutil::post([self, found, seq] {
            if (!self || seq != self->m_seq)
                return;
            self->m_words = found;
            const QString missing = self->missing(found.builtins);
            if (!missing.isEmpty())
                self->m_words.text += QStringLiteral("\n\n") + missing;
            self->m_wordsDone = true;
            self->m_pythonDone = found.python.isEmpty();
            self->settle();
        });
    });
}

// Python's own words, once it is known that the server's leave some out, or
// the server is slow to say
void CodeHover::askPython()
{
    const QString name = m_words.python;
    m_words.python.clear();
    QPointer<CodeHover> self(this);
    PythonDocs::instance()->ask(m_assist->pythonHelper(), name, [self, seq = m_seq](const PythonDocs::Answer &a) {
        if (!self || seq != self->m_seq)
            return;
        self->m_words.text = a.text;
        self->m_words.source = a.source;
        self->m_constant = a.constant;
        self->m_pythonDone = true;
        self->settle();
    });
}

QString CodeHover::missing(const QStringList &builtins) const
{
    const QQmlEngine *engine = qmlEngine(m_assist);
    if (builtins.isEmpty() || !engine || !m_assist->document() || m_assist->document()->languageId() != u"qml")
        return QString();
    QStringList out;
    for (const QString &name : builtins) {
        const QJSValue global = engine->globalObject();
        const QString owner = name.section(u'.', 0, 0), member = name.section(u'.', 1);
        if (member.isEmpty() ? global.hasProperty(owner)
                             : global.property(owner).hasProperty(member)
                                   || global.property(owner).property(QStringLiteral("prototype")).hasProperty(member))
            continue;
        out << u'`' + name + u'`';
    }
    if (out.isEmpty())
        return QString();
    return QStringLiteral("**Not in QML:** its JavaScript engine (Qt %1) has no %2.")
        .arg(QString::fromLatin1(qVersion()), out.join(QStringLiteral(", ")));
}

// ---- the answer -----------------------------------------------------------------

void CodeHover::settle()
{
    if (!m_active)
        return;
    // the server said all there is to say: python is not asked, nor waited for
    const bool full = m_serverDone && !criticality::hoverLacks(m_server);
    if (m_wordsDone && !m_pythonDone && !full && !m_words.python.isEmpty() && (m_serverDone || busy() || m_late)) {
        askPython();
        return;
    }
    if (!m_wordsDone || !(m_pythonDone || full))
        return;
    if (m_serverDone)
        say(true);
    else if (m_id < 0 || m_late)
        say(false);
}

void CodeHover::say(bool whole)
{
    if (!m_assist->document() || !m_assist->document()->document())
        return cancel();
    const criticality::Hover all = criticality::mergeHover(m_server, m_words, m_assist->document()->languageId(), m_constant);
    const QString waits = whole ? QString() : waitingFor();
    if (whole) {
        m_active = false;
        m_patience.stop();
        m_again.stop();
    }
    // (not twice the same while it is asked again)
    const QString said = all.text + QChar(0) + waits;
    if (!whole && said == m_said)
        return;
    m_said = said;
    // for a word on the card (codewithin.h). A card of the shell's own words
    // has none of the declaration's, unless they are this file's line
    const bool ours = !m_words.text.isEmpty() && all.text.startsWith(m_words.text);
    const QTextDocument *doc = m_assist->document()->document();
    int from = m_at, to = m_at;
    while (from > 0 && wordChar(doc->characterAt(from - 1)))
        --from;
    while (wordChar(doc->characterAt(to)))
        ++to;
    const QTextBlock line = doc->findBlock(m_at);
    const QVariantMap about{{QStringLiteral("path"), ours && m_words.source != u"this file" ? QString() : m_assist->document()->path()},
                            {QStringLiteral("line"), line.blockNumber()},
                            {QStringLiteral("column"), m_at - line.position()},
                            {QStringLiteral("word"), line.text().mid(from - line.position(), to - from)},
                            {QStringLiteral("ours"), ours && m_words.source != u"this file"}};
    Q_EMIT answered(m_pos, {{QStringLiteral("text"), all.text},
                            {QStringLiteral("markdown"), all.markdown},
                            {QStringLiteral("source"), all.source},
                            {QStringLiteral("waits"), waits},
                            {QStringLiteral("about"), about},
                            {QStringLiteral("word"), !m_words.prose && wordChar(m_assist->document()->document()->characterAt(m_at))}});
}

void CodeHover::sayNothing(int pos)
{
    Q_EMIT answered(pos, {{QStringLiteral("text"), QString()},
                          {QStringLiteral("markdown"), false},
                          {QStringLiteral("source"), QString()},
                          {QStringLiteral("waits"), QString()},
                          {QStringLiteral("about"), QVariantMap()},
                          {QStringLiteral("word"), false}});
}
