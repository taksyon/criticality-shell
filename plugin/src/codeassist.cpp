// plugin/src/codeassist.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codeassist.h"
#include "childprocess.h"
#include "codehover.h"
#include "foldertrust.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QTextBlock>
#include <QTextDocument>
#include <QThreadPool>
#include <QUrl>

#include <algorithm>

namespace {

constexpr int ChangeDelayMs = 150;
constexpr int MaxItems = 1000;
// definitions listed when there are several, and how much of each file is
// read for the line to show
constexpr int MaxPlaces = 50;
constexpr qint64 MaxPlaceBytes = 4 << 20;

QString uriOf(const QString &path)
{
    return QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded);
}

bool samePath(const QString &a, const QString &b)
{
    if (a.isEmpty() || b.isEmpty())
        return false;
    if (QDir::cleanPath(a) == QDir::cleanPath(b))
        return true;
    const QString ca = QFileInfo(a).canonicalFilePath();
    return !ca.isEmpty() && ca == QFileInfo(b).canonicalFilePath();
}

// snippetSupport is off, but some servers send them anyway: ${1:x} -> x,
// $1 / ${1} / $0 -> nothing, \$ -> $
QString plainSnippet(const QString &s)
{
    static const QRegularExpression placeholder(QStringLiteral(R"(\$\{\d+:([^}]*)\})"));
    static const QRegularExpression stop(QStringLiteral(R"(\$\{?\d+\}?)"));
    QString out = s;
    out.replace(placeholder, QStringLiteral("\\1"));
    out.replace(stop, QString());
    out.replace(QStringLiteral("\\$"), QStringLiteral("$"));
    out.replace(QStringLiteral("\\}"), QStringLiteral("}"));
    return out;
}

// a place a definition is at
struct Place {
    QString path;
    int line = 0;
    int column = 0;
    QString text;
};

// The places of an answer to textDocument/definition: a Location, a list of
// them, or of LocationLinks (their selection range). One line of a file
// counts once, and what is no file on this machine not at all.
QList<Place> placesOf(const QJsonValue &result)
{
    const QJsonArray all = result.isObject() ? QJsonArray{result} : result.toArray();
    QList<Place> out;
    for (const QJsonValue &v : all) {
        const QJsonObject o = v.toObject();
        const bool link = o.contains(QStringLiteral("targetUri"));
        const QUrl url(o.value(link ? QStringLiteral("targetUri") : QStringLiteral("uri")).toString());
        const QString local = url.toLocalFile();
        if (local.isEmpty())
            continue;
        const QString key = !link ? QStringLiteral("range")
            : o.contains(QStringLiteral("targetSelectionRange")) ? QStringLiteral("targetSelectionRange")
                                                                 : QStringLiteral("targetRange");
        const QJsonObject start = o.value(key).toObject().value(QStringLiteral("start")).toObject();
        // cleaned: qmlls answers through the qmldir's ../ path
        const Place p{QDir::cleanPath(local), start.value(QStringLiteral("line")).toInt(),
                      start.value(QStringLiteral("character")).toInt(), QString()};
        const bool known = std::any_of(out.cbegin(), out.cend(), [&p](const Place &q) {
            return q.path == p.path && q.line == p.line;
        });
        if (!known)
            out.append(p);
        if (out.size() >= MaxPlaces)
            break;
    }
    return out;
}

// each place with its line of the file as it is on disk; the files that
// aren't there go, unless that is all of them
QList<Place> readPlaces(const QList<Place> &places)
{
    QHash<QString, QList<QByteArray>> files;
    QList<Place> out;
    for (Place p : places) {
        // (a pipe would be waited on for ever)
        if (!QFileInfo(p.path).isFile())
            continue;
        if (!files.contains(p.path)) {
            QFile f(p.path);
            if (f.open(QIODevice::ReadOnly))
                files.insert(p.path, f.read(MaxPlaceBytes).split('\n'));
        }
        p.text = QString::fromUtf8(files.value(p.path).value(p.line).left(400)).trimmed();
        out.append(p);
    }
    return out.isEmpty() ? places : out;
}

QVariantMap rangeEdit(const QJsonObject &range, const QString &text)
{
    const QJsonObject s = range.value(QStringLiteral("start")).toObject();
    const QJsonObject e = range.value(QStringLiteral("end")).toObject();
    return {{QStringLiteral("line"), s.value(QStringLiteral("line")).toInt()},
            {QStringLiteral("column"), s.value(QStringLiteral("character")).toInt()},
            {QStringLiteral("endLine"), e.value(QStringLiteral("line")).toInt()},
            {QStringLiteral("endColumn"), e.value(QStringLiteral("character")).toInt()},
            {QStringLiteral("text"), text}};
}

} // namespace

CodeAssist::CodeAssist(QObject *parent) : QObject(parent), m_hover(new CodeHover(this))
{
    connect(m_hover, &CodeHover::answered, this, &CodeAssist::hovered);
    connect(m_hover, &CodeHover::stale, this, [this] { Q_EMIT stale(QStringLiteral("hover")); });
    m_changeTimer.setSingleShot(true);
    m_changeTimer.setInterval(ChangeDelayMs);
    connect(&m_changeTimer, &QTimer::timeout, this, &CodeAssist::flushChange);
    m_formatTimer.setSingleShot(true);
    connect(&m_formatTimer, &QTimer::timeout, this, [this] {
        // the server never answered: the formatter, if there is one
        if (!m_formatting || m_formatId < 0)
            return;
        if (m_client)
            m_client->cancel(m_formatId);
        m_formatId = -1;
        ++m_formatSeq;
        formatExternal(m_formatRevision, m_formatCursor, QStringLiteral("the server did not answer"));
    });
    m_budgetTimer.setSingleShot(true);
    connect(&m_budgetTimer, &QTimer::timeout, this, [this] {
        if (!m_formatting)
            return;
        const int ms = m_budgetTimer.interval();
        if (m_formatId >= 0 && m_client)
            m_client->cancel(m_formatId);
        const int job = m_formatJob;
        m_formatId = -1;
        m_formatJob = -1;
        ++m_formatSeq;
        if (job >= 0)
            m_formatter.cancel(job);
        formatDone(false, QStringLiteral("formatting took longer than %1 s").arg(ms / 1000.0), -1);
    });
    // a folder trusted (or no longer): the formatter may run there now
    connect(FolderTrust::instance(), &FolderTrust::foldersChanged, this, &CodeAssist::canFormatChanged);
    connect(&m_formatter, &Formatter::finished, this,
            [this](int id, bool ok, const QString &output, const QString &error) {
                if (id != m_formatJob)
                    return;
                m_formatJob = -1;
                if (!ok) {
                    formatDone(false, error, -1);
                    return;
                }
                if (!m_document || m_document->revision() != m_formatRevision) {
                    formatDone(false, QStringLiteral("the text changed while formatting"), -1);
                    return;
                }
                Q_EMIT replacing();
                const int cursor = m_document->replaceText(output, std::max(0, m_formatCursor));
                formatDone(true, QString(), m_formatCursor < 0 ? -1 : cursor);
            });
}

CodeAssist::~CodeAssist()
{
    if (m_client) {
        closeNow();
        m_client->unhold();
    }
}

// ---- properties -----------------------------------------------------------

void CodeAssist::setDocument(CodeDocument *d)
{
    if (d == m_document)
        return;
    closeNow();
    if (m_document)
        m_document->disconnect(this);
    m_document = d;
    if (d) {
        connect(d, &CodeDocument::statusChanged, this, &CodeAssist::sync);
        connect(d, &CodeDocument::pathChanged, this, [this] {
            closeNow();
            sync();
        });
        connect(d, &CodeDocument::languageChanged, this, [this] {
            closeNow();
            sync();
        });
        connect(d, &CodeDocument::contentsChange, this, &CodeAssist::onChanged);
        connect(d, &CodeDocument::saved, this, &CodeAssist::onSaved);
        connect(d, &QObject::destroyed, this, [this] {
            // a buffer's document goes before its CodeAssist (declared
            // first): the server hears the file is closed now, or never
            if (m_open && m_client && m_client->isAlive())
                m_client->tell(QStringLiteral("textDocument/didClose"),
                                 QJsonObject{{QStringLiteral("textDocument"), textDocumentId()}});
            m_open = false;
            m_changeTimer.stop();
            Q_EMIT documentChanged();
            Q_EMIT connectedChanged();
        });
    }
    Q_EMIT documentChanged();
    clearDiagnostics();
    sync();
}

void CodeAssist::setClient(LanguageClient *c)
{
    if (c == m_client)
        return;
    if (m_client) {
        closeNow();
        m_client->disconnect(this);
        m_client->unhold();
    }
    m_client = c;
    if (c) {
        c->hold();
        connect(c, &LanguageClient::stateChanged, this, [this] {
            sync();
            m_hover->serverMoved();
            Q_EMIT canFormatChanged();
        });
        connect(c, &LanguageClient::capabilitiesChanged, this, &CodeAssist::canFormatChanged);
        connect(c, &LanguageClient::diagnostics, this, &CodeAssist::onDiagnostics);
        connect(c, &QObject::destroyed, this, &CodeAssist::onClientGone);
    }
    Q_EMIT clientChanged();
    Q_EMIT canFormatChanged();
    clearDiagnostics();
    sync();
}

void CodeAssist::onClientGone()
{
    m_client = nullptr;
    const bool was = m_open;
    m_open = false;
    m_changeTimer.stop();
    clearDiagnostics();
    if (m_formatting && m_formatId >= 0) {
        m_formatTimer.stop();
        m_formatId = -1;
        ++m_formatSeq;
        formatExternal(m_formatRevision, m_formatCursor, QStringLiteral("the server went away"));
    }
    m_hover->serverMoved();
    if (was)
        Q_EMIT connectedChanged();
    Q_EMIT clientChanged();
    Q_EMIT canFormatChanged();
}

void CodeAssist::setFormatter(const QString &v)
{
    if (v == m_formatterCommand)
        return;
    m_formatterCommand = v;
    const QStringList argv = criticality::splitCommand(v);
    m_formatterInstalled = !argv.isEmpty() && !criticality::findProgram(argv.first()).isEmpty();
    Q_EMIT formatterChanged();
    Q_EMIT canFormatChanged();
}

void CodeAssist::setDocsFolder(const QString &v)
{
    if (v == m_docsFolder)
        return;
    m_docsFolder = v;
    Q_EMIT docsChanged();
}

void CodeAssist::setPythonHelper(const QString &v)
{
    if (v == m_pythonHelper)
        return;
    m_pythonHelper = v;
    Q_EMIT docsChanged();
}

void CodeAssist::setFormatTimeout(int v)
{
    if (v == m_formatter.timeout())
        return;
    m_formatter.setTimeout(v);
    Q_EMIT formatTimeoutChanged();
}

bool CodeAssist::canFormat() const
{
    return (ready() && m_client->canFormat()) || (m_formatterInstalled && formatterTrusted());
}

bool CodeAssist::formatterTrusted() const
{
    // (an unsaved buffer's formatter runs in no project: Formatter)
    const QString path = m_document ? m_document->path() : QString();
    return path.isEmpty() || FolderTrust::instance()->allows(QFileInfo(FolderTrust::instance()->realPath(path)).absolutePath());
}

bool CodeAssist::triggers(const QString &typed) const
{
    return m_client && !typed.isEmpty() && m_client->triggerCharacters().contains(typed);
}

// ---- document sync --------------------------------------------------------

bool CodeAssist::ready() const
{
    return m_open && m_client && m_client->isReady();
}

bool CodeAssist::wanted() const
{
    if (!m_client || !m_client->isReady() || !m_document || !m_document->document())
        return false;
    if (m_document->status() != QLatin1String("ready") || m_document->path().isEmpty())
        return false;
    // big files stay off the server, as they stay without colours
    const qint64 limit = m_document->highlightBytes();
    return limit <= 0 || m_document->document()->characterCount() <= limit;
}

void CodeAssist::sync()
{
    const bool want = wanted();
    if (want && !m_open)
        openNow();
    else if (!want && m_open)
        closeNow();
    if (!m_client || !m_client->isAlive())
        clearDiagnostics();
}

QJsonObject CodeAssist::textDocumentId() const
{
    return {{QStringLiteral("uri"), m_uri}};
}

void CodeAssist::openNow()
{
    m_openPath = m_document->path();
    m_uri = uriOf(m_openPath);
    m_version = 1;
    m_changePending = false;
    m_changeTimer.stop();
    const QJsonObject item{{QStringLiteral("uri"), m_uri},
                           {QStringLiteral("languageId"), m_document->languageId()},
                           {QStringLiteral("version"), m_version},
                           {QStringLiteral("text"), m_document->text()}};
    m_client->tell(QStringLiteral("textDocument/didOpen"), QJsonObject{{QStringLiteral("textDocument"), item}});
    m_open = true;
    Q_EMIT connectedChanged();
    Q_EMIT canFormatChanged();
}

void CodeAssist::closeNow()
{
    m_changeTimer.stop();
    m_changePending = false;
    if (!m_open)
        return;
    m_open = false;
    if (m_client && m_client->isAlive())
        m_client->tell(QStringLiteral("textDocument/didClose"),
                         QJsonObject{{QStringLiteral("textDocument"), textDocumentId()}});
    clearDiagnostics();
    Q_EMIT connectedChanged();
    Q_EMIT canFormatChanged();
}

void CodeAssist::onChanged()
{
    if (!m_open) {
        // grown past the limit, or back under it
        sync();
        return;
    }
    m_changePending = true;
    m_changeTimer.start();
}

void CodeAssist::flushChange()
{
    m_changeTimer.stop();
    if (!m_changePending || !m_open || !m_client || !m_document)
        return;
    m_changePending = false;
    if (!wanted()) {
        closeNow();
        return;
    }
    ++m_version;
    const QJsonObject params{
        {QStringLiteral("textDocument"),
         QJsonObject{{QStringLiteral("uri"), m_uri}, {QStringLiteral("version"), m_version}}},
        {QStringLiteral("contentChanges"), QJsonArray{QJsonObject{{QStringLiteral("text"), m_document->text()}}}},
    };
    m_client->tell(QStringLiteral("textDocument/didChange"), params);
}

void CodeAssist::onSaved()
{
    if (!m_open || !m_client)
        return;
    // a save is when servers build (cargo check): the folder is asked about
    // again first, as a file may have been put above since the server
    // started, or the folder made again in its place
    if (!m_client->stillTrusted())
        return;
    flushChange();
    // only to a server that asked for saves: nil exits on one it didn't
    if (m_open && m_client && m_client->wantsSave())
        m_client->tell(QStringLiteral("textDocument/didSave"),
                         QJsonObject{{QStringLiteral("textDocument"), textDocumentId()}});
}

// ---- diagnostics ----------------------------------------------------------

void CodeAssist::onDiagnostics(const QString &path, const QVariantList &list)
{
    if (!m_open || !samePath(path, m_openPath))
        return;
    setDiagnostics(list);
}

void CodeAssist::setDiagnostics(const QVariantList &list)
{
    // a compiler that lost its footing: see the top of codeassist.h
    QVariantList sorted;
    sorted.reserve(list.size());
    int hidden = 0;
    QString why;
    bool lostHeader = false;
    for (const QVariant &v : list) {
        if (v.toMap().value(QStringLiteral("code")).toString() == QLatin1String("pp_file_not_found"))
            lostHeader = true;
    }
    for (const QVariant &v : list) {
        const QVariantMap d = v.toMap();
        const QString code = d.value(QStringLiteral("code")).toString();
        if (code == QLatin1String("fatal_too_many_errors"))
            continue;
        if (code == QLatin1String("pp_file_not_found")) {
            if (why.isEmpty())
                why = d.value(QStringLiteral("message")).toString().section(u'\n', 0, 0).remove(
                    QStringLiteral("In included file: "), Qt::CaseInsensitive);
        } else if (lostHeader && d.value(QStringLiteral("severity")).toInt() == 1
                   && d.value(QStringLiteral("source")).toString() == QLatin1String("clang")) {
            ++hidden;
            continue;
        }
        sorted.append(v);
    }
    if (hidden == 0)
        why.clear();
    std::stable_sort(sorted.begin(), sorted.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap(), y = b.toMap();
        const int lx = x.value(QStringLiteral("line")).toInt(), ly = y.value(QStringLiteral("line")).toInt();
        if (lx != ly)
            return lx < ly;
        return x.value(QStringLiteral("column")).toInt() < y.value(QStringLiteral("column")).toInt();
    });
    int errors = 0, warnings = 0;
    for (const QVariant &v : std::as_const(sorted)) {
        const int s = v.toMap().value(QStringLiteral("severity")).toInt();
        if (s == 1)
            ++errors;
        else if (s == 2)
            ++warnings;
    }
    if (sorted == m_diagnostics && hidden == m_hidden && why == m_hiddenWhy)
        return;
    m_hidden = hidden;
    m_hiddenWhy = why;
    m_diagnostics = sorted;
    m_errors = errors;
    m_warnings = warnings;
    if (m_document)
        m_document->setDiagnostics(m_diagnostics);
    Q_EMIT diagnosticsChanged();
}

void CodeAssist::clearDiagnostics()
{
    if (m_diagnostics.isEmpty() && m_hidden == 0)
        return;
    m_hidden = 0;
    m_hiddenWhy.clear();
    m_diagnostics.clear();
    m_errors = m_warnings = 0;
    if (m_document)
        m_document->setDiagnostics({});
    Q_EMIT diagnosticsChanged();
}

// ---- requests -------------------------------------------------------------

QJsonObject CodeAssist::position(int pos) const
{
    const QTextDocument *doc = m_document->document();
    const QTextBlock block = doc->findBlock(std::clamp(pos, 0, std::max(0, doc->characterCount() - 1)));
    return {{QStringLiteral("line"), block.blockNumber()}, {QStringLiteral("character"), pos - block.position()}};
}

void CodeAssist::cancel()
{
    if (m_client && m_completeId >= 0)
        m_client->cancel(m_completeId);
    m_completeId = -1;
    ++m_completeSeq;
    m_hover->cancel();
}

void CodeAssist::complete(int pos)
{
    if (!ready() || !m_client->canComplete()) {
        Q_EMIT completions(pos, {}, false);
        return;
    }
    flushChange();
    if (m_completeId >= 0)
        m_client->cancel(m_completeId);
    QJsonObject context{{QStringLiteral("triggerKind"), 1}};
    const QChar before = pos > 0 ? m_document->document()->characterAt(pos - 1) : QChar();
    if (!before.isNull() && m_client->triggerCharacters().contains(QString(before))) {
        context = {{QStringLiteral("triggerKind"), 2}, {QStringLiteral("triggerCharacter"), QString(before)}};
    }
    const QJsonObject params{{QStringLiteral("textDocument"), textDocumentId()},
                             {QStringLiteral("position"), position(pos)},
                             {QStringLiteral("context"), context}};
    const int seq = ++m_completeSeq;
    const int revision = m_document->revision();
    QPointer<CodeAssist> self(this);
    m_completeId = m_client->call(QStringLiteral("textDocument/completion"), params,
                                     [self, seq, revision, pos](const QJsonValue &result, const QJsonObject &error) {
                                         if (!self || seq != self->m_completeSeq)
                                             return;
                                         self->m_completeId = -1;
                                         if (!self->m_document)
                                             return;
                                         if (self->m_document->revision() != revision) {
                                             Q_EMIT self->stale(QStringLiteral("completion"));
                                             return;
                                         }
                                         bool incomplete = false;
                                         const QVariantList items =
                                             error.isEmpty() ? toItems(result, &incomplete) : QVariantList();
                                         Q_EMIT self->completions(pos, items, incomplete);
                                     });
}

QVariantMap CodeAssist::toEdit(const QJsonObject &edit)
{
    // a TextEdit, or an InsertReplaceEdit (its insert range)
    const QJsonObject range = edit.contains(QStringLiteral("range")) ? edit.value(QStringLiteral("range")).toObject()
                                                                     : edit.value(QStringLiteral("insert")).toObject();
    return rangeEdit(range, edit.value(QStringLiteral("newText")).toString());
}

QVariantList CodeAssist::toItems(const QJsonValue &result, bool *incomplete)
{
    QJsonArray list;
    if (result.isArray()) {
        list = result.toArray();
    } else if (result.isObject()) {
        const QJsonObject o = result.toObject();
        list = o.value(QStringLiteral("items")).toArray();
        *incomplete = o.value(QStringLiteral("isIncomplete")).toBool();
    }
    struct Entry
    {
        QString key;
        QJsonObject item;
    };
    std::vector<Entry> entries;
    entries.reserve(list.size());
    for (const QJsonValue &v : std::as_const(list)) {
        const QJsonObject o = v.toObject();
        const QString sort = o.value(QStringLiteral("sortText")).toString();
        entries.push_back({sort.isEmpty() ? o.value(QStringLiteral("label")).toString() : sort, o});
    }
    std::stable_sort(entries.begin(), entries.end(), [](const Entry &a, const Entry &b) { return a.key < b.key; });
    if (entries.size() > size_t(MaxItems)) {
        entries.resize(MaxItems);
        *incomplete = true;
    }

    QVariantList out;
    out.reserve(int(entries.size()));
    for (const Entry &e : entries) {
        const QJsonObject &o = e.item;
        const bool snippet = o.value(QStringLiteral("insertTextFormat")).toInt() == 2;
        QString insert = o.value(QStringLiteral("insertText")).toString();
        if (snippet)
            insert = plainSnippet(insert);
        const QJsonValue doc = o.value(QStringLiteral("documentation"));
        QVariant edit;
        if (o.value(QStringLiteral("textEdit")).isObject()) {
            QVariantMap m = toEdit(o.value(QStringLiteral("textEdit")).toObject());
            if (snippet)
                m[QStringLiteral("text")] = plainSnippet(m.value(QStringLiteral("text")).toString());
            edit = m;
        }
        QVariantList extra;
        for (const QJsonValue &x : o.value(QStringLiteral("additionalTextEdits")).toArray())
            extra.append(toEdit(x.toObject()));
        out.append(QVariantMap{
            {QStringLiteral("label"), o.value(QStringLiteral("label")).toString()},
            {QStringLiteral("detail"), o.value(QStringLiteral("detail")).toString()},
            {QStringLiteral("kind"), o.value(QStringLiteral("kind")).toInt()},
            {QStringLiteral("insertText"), insert},
            {QStringLiteral("filterText"), o.value(QStringLiteral("filterText")).toString()},
            {QStringLiteral("sortText"), o.value(QStringLiteral("sortText")).toString()},
            {QStringLiteral("documentation"),
             doc.isObject() ? doc.toObject().value(QStringLiteral("value")).toString() : doc.toString()},
            {QStringLiteral("edit"), edit},
            {QStringLiteral("extraEdits"), extra},
        });
    }
    return out;
}

int CodeAssist::accept(const QVariantMap &item, int pos)
{
    if (!m_document || !m_document->document())
        return pos;
    QVariantList edits;
    const QVariantMap edit = item.value(QStringLiteral("edit")).toMap();
    if (!edit.isEmpty()) {
        QVariantMap main = edit;
        // what was typed after the request belongs to the word too
        const int end = m_document->positionOf(edit.value(QStringLiteral("endLine")).toInt(),
                                               edit.value(QStringLiteral("endColumn")).toInt());
        const QJsonObject at = position(pos);
        if (pos > end && at.value(QStringLiteral("line")).toInt() == edit.value(QStringLiteral("endLine")).toInt())
            main[QStringLiteral("endColumn")] = at.value(QStringLiteral("character")).toInt();
        edits.append(main);
    } else {
        QString text = item.value(QStringLiteral("insertText")).toString();
        if (text.isEmpty())
            text = item.value(QStringLiteral("label")).toString();
        const int start = m_document->wordAt(pos).value(QStringLiteral("start")).toInt();
        const QJsonObject s = position(std::min(start, pos));
        const QJsonObject e = position(pos);
        edits.append(QVariantMap{{QStringLiteral("line"), s.value(QStringLiteral("line")).toInt()},
                                 {QStringLiteral("column"), s.value(QStringLiteral("character")).toInt()},
                                 {QStringLiteral("endLine"), e.value(QStringLiteral("line")).toInt()},
                                 {QStringLiteral("endColumn"), e.value(QStringLiteral("character")).toInt()},
                                 {QStringLiteral("text"), text}});
    }
    edits.append(item.value(QStringLiteral("extraEdits")).toList());
    cancel();
    return m_document->applyEdits(edits, pos).value(QStringLiteral("cursor")).toInt();
}

QString CodeAssist::hoverText(const QJsonValue &contents, bool *markdown)
{
    auto one = [](const QJsonValue &v, bool *md) -> QString {
        if (v.isString()) {
            *md = true; // a MarkedString string is markdown
            return v.toString();
        }
        const QJsonObject o = v.toObject();
        if (o.contains(QStringLiteral("kind"))) {
            *md = o.value(QStringLiteral("kind")).toString() == QLatin1String("markdown");
            return o.value(QStringLiteral("value")).toString();
        }
        if (o.contains(QStringLiteral("language"))) {
            *md = true;
            return QStringLiteral("```%1\n%2\n```")
                .arg(o.value(QStringLiteral("language")).toString(), o.value(QStringLiteral("value")).toString());
        }
        return QString();
    };
    *markdown = false;
    if (contents.isArray()) {
        QStringList parts;
        for (const QJsonValue &v : contents.toArray()) {
            bool md = false;
            const QString t = one(v, &md);
            if (!t.trimmed().isEmpty())
                parts << t;
        }
        *markdown = true;
        return parts.join(QStringLiteral("\n\n"));
    }
    return one(contents, markdown);
}

void CodeAssist::hover(int pos, bool keyed)
{
    m_hover->ask(pos, keyed);
}

void CodeAssist::cancelHover()
{
    m_hover->cancel();
}

void CodeAssist::definition(int pos)
{
    if (!ready() || !m_client->canDefinition()) {
        Q_EMIT notFound();
        return;
    }
    flushChange();
    if (m_definitionId >= 0)
        m_client->cancel(m_definitionId);
    const QJsonObject params{{QStringLiteral("textDocument"), textDocumentId()},
                             {QStringLiteral("position"), position(pos)}};
    const int seq = ++m_definitionSeq;
    QPointer<CodeAssist> self(this);
    m_definitionId = m_client->call(
        QStringLiteral("textDocument/definition"), params, [self, seq](const QJsonValue &result, const QJsonObject &error) {
            if (!self || seq != self->m_definitionSeq)
                return;
            self->m_definitionId = -1;
            QList<Place> found;
            if (error.isEmpty())
                found = placesOf(result);
            if (found.isEmpty()) {
                Q_EMIT self->notFound();
                return;
            }
            // the server's own name for this file may be another one (its
            // real path): the open one, or it would open twice
            const QString own = self->m_document ? self->m_document->path() : QString();
            // the files are looked at off the GUI's thread: one may be on a
            // slow disk or a share
            QThreadPool::globalInstance()->start([self, seq, own, found]() mutable {
                for (Place &p : found) {
                    if (samePath(p.path, own))
                        p.path = own;
                }
                if (found.size() > 1)
                    found = readPlaces(found);
                QMetaObject::invokeMethod(qApp, [self, seq, found] {
                    if (!self || seq != self->m_definitionSeq)
                        return;
                    if (found.size() == 1) {
                        Q_EMIT self->located(found.first().path, found.first().line, found.first().column);
                        return;
                    }
                    QVariantList list;
                    for (const Place &p : found) {
                        list.append(QVariantMap{{QStringLiteral("path"), p.path},
                                                {QStringLiteral("line"), p.line},
                                                {QStringLiteral("column"), p.column},
                                                {QStringLiteral("text"), p.text}});
                    }
                    Q_EMIT self->places(list);
                });
            });
        });
}

// ---- formatting -----------------------------------------------------------

bool CodeAssist::formatsUnasked() const
{
    if (!m_document || !m_document->document())
        return false;
    const qint64 limit = m_document->highlightBytes();
    return limit <= 0 || m_document->document()->characterCount() <= limit;
}

void CodeAssist::format(int cursor, int budget)
{
    if (m_formatting) {
        if (budget > 0)
            m_budgetTimer.start(budget);
        return;
    }
    if (!m_document || m_document->status() != QLatin1String("ready")) {
        Q_EMIT formatted(false, QStringLiteral("nothing to format"), -1);
        return;
    }
    if (budget > 0)
        m_budgetTimer.start(budget);
    m_formatting = true;
    Q_EMIT formattingChanged();
    m_formatRevision = m_document->revision();
    m_formatCursor = cursor;

    if (!(ready() && m_client->canFormat())) {
        formatExternal(m_formatRevision, cursor, QString());
        return;
    }
    flushChange();
    m_formatRevision = m_document->revision();
    const QString unit = m_document->indentUnit();
    const bool spaces = !unit.contains(u'\t');
    const QJsonObject params{
        {QStringLiteral("textDocument"), textDocumentId()},
        {QStringLiteral("options"),
         QJsonObject{{QStringLiteral("tabSize"), spaces && !unit.isEmpty() ? int(unit.size()) : m_document->tabWidth()},
                     {QStringLiteral("insertSpaces"), spaces}}},
    };
    const int seq = ++m_formatSeq;
    QPointer<CodeAssist> self(this);
    m_formatTimer.start(m_formatter.timeout());
    m_formatId = m_client->call(
        QStringLiteral("textDocument/formatting"), params, [self, seq](const QJsonValue &result, const QJsonObject &error) {
            if (!self || seq != self->m_formatSeq)
                return;
            self->m_formatTimer.stop();
            self->m_formatId = -1;
            if (!error.isEmpty()) {
                // nil answers an error when its formatter isn't set up
                self->formatExternal(self->m_formatRevision, self->m_formatCursor,
                                     error.value(QStringLiteral("message")).toString());
                return;
            }
            if (!self->m_document || self->m_document->revision() != self->m_formatRevision) {
                self->formatDone(false, QStringLiteral("the text changed while formatting"), -1);
                return;
            }
            const QJsonArray edits = result.toArray();
            if (edits.isEmpty()) {
                self->formatDone(true, QString(), self->m_formatCursor);
                return;
            }
            // as a whole new text, so the cursor stays on its token even
            // when the server replaces everything in one edit
            const QString text = self->applyToText(edits);
            Q_EMIT self->replacing();
            const int cursor = self->m_document->replaceText(text, std::max(0, self->m_formatCursor));
            self->formatDone(true, QString(), self->m_formatCursor < 0 ? -1 : cursor);
        });
    if (m_formatId < 0) {
        m_formatTimer.stop();
        formatExternal(m_formatRevision, cursor, QStringLiteral("the server is gone"));
    }
}

void CodeAssist::formatExternal(int revision, int cursor, const QString &why)
{
    if (!m_document || !m_formatterInstalled) {
        QString message = why;
        if (message.isEmpty()) {
            const QStringList argv = criticality::splitCommand(m_formatterCommand);
            message = argv.isEmpty() ? QStringLiteral("nothing to format with")
                                     : QStringLiteral("%1 is not installed").arg(argv.first());
        }
        formatDone(false, message, -1);
        return;
    }
    m_formatRevision = revision;
    m_formatCursor = cursor;
    m_formatJob = m_formatter.run(m_formatterCommand, m_document->text(), m_document->path());
}

void CodeAssist::formatDone(bool ok, const QString &message, int cursor)
{
    m_formatTimer.stop();
    m_budgetTimer.stop();
    m_formatting = false;
    m_formatId = -1;
    m_formatJob = -1;
    Q_EMIT formattingChanged();
    Q_EMIT formatted(ok, message, cursor);
}

QString CodeAssist::applyToText(const QJsonArray &edits) const
{
    QString text = m_document->text();
    // where each line starts
    std::vector<qsizetype> starts{0};
    for (qsizetype i = 0; i < text.size(); ++i) {
        if (text.at(i) == u'\n')
            starts.push_back(i + 1);
    }
    auto offset = [&](const QJsonObject &p) {
        const int line = p.value(QStringLiteral("line")).toInt();
        if (line < 0)
            return qsizetype(0);
        if (size_t(line) >= starts.size())
            return text.size();
        const qsizetype start = starts[line];
        const qsizetype end = size_t(line) + 1 < starts.size() ? starts[line + 1] - 1 : text.size();
        return std::clamp(start + p.value(QStringLiteral("character")).toInt(), start, end);
    };
    struct Edit
    {
        qsizetype start, end;
        int index;
        QString text;
    };
    std::vector<Edit> list;
    for (int i = 0; i < edits.size(); ++i) {
        const QJsonObject e = edits.at(i).toObject();
        const QJsonObject range = e.value(QStringLiteral("range")).toObject();
        qsizetype s = offset(range.value(QStringLiteral("start")).toObject());
        qsizetype t = offset(range.value(QStringLiteral("end")).toObject());
        if (t < s)
            std::swap(s, t);
        QString with = e.value(QStringLiteral("newText")).toString();
        with.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
        list.push_back({s, t, i, with});
    }
    // bottom up; at one position the later edit first, so inserts keep order
    std::sort(list.begin(), list.end(), [](const Edit &a, const Edit &b) {
        return a.start != b.start ? a.start > b.start : a.index > b.index;
    });
    for (const Edit &e : list)
        text.replace(e.start, e.end - e.start, e.text);
    return text;
}
