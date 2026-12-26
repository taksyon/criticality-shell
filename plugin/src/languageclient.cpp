// plugin/src/languageclient.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "languageclient.h"
#include "childprocess.h"
#include "foldertrust.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QJSValue>
#include <QJsonArray>
#include <QJsonDocument>
#include <QPointer>
#include <QRegularExpression>
#include <QUrl>

#include <csignal>

namespace {

constexpr qsizetype StderrKeep = 64 * 1024;
constexpr int StopStepMs = 2000;

QJsonValue nullValue()
{
    return QJsonValue(QJsonValue::Null);
}

bool provided(const QJsonValue &v)
{
    // a capability is "true" or an options object
    return v.isObject() || (v.isBool() && v.toBool());
}

QString uriOf(const QString &path)
{
    return QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded);
}

// a value from QML: JS objects and arrays arrive as a QJSValue
QJsonValue fromQml(const QVariant &v)
{
    if (v.metaType() == QMetaType::fromType<QJSValue>())
        return QJsonValue::fromVariant(v.value<QJSValue>().toVariant());
    return QJsonValue::fromVariant(v);
}

} // namespace

LanguageClient::LanguageClient(QObject *parent) : QObject(parent)
{
    m_startTimer.setSingleShot(true);
    connect(&m_startTimer, &QTimer::timeout, this, [this] {
        if (m_state == QLatin1String("starting"))
            fail(QStringLiteral("no answer to initialize in %1 s").arg(m_startTimeout / 1000));
    });
    m_stopTimer.setSingleShot(true);
    connect(&m_stopTimer, &QTimer::timeout, this, [this] {
        if (!m_process)
            return;
        if (m_stopStep == 0) {
            // no answer to shutdown: say exit anyway
            m_stopStep = 1;
            tell(QStringLiteral("exit"), nullValue());
            m_process->closeWriteChannel();
            m_stopTimer.start(StopStepMs);
        } else if (m_stopStep == 1) {
            m_stopStep = 2;
            criticality::killGroup(*m_process, SIGTERM);
            m_stopTimer.start(StopStepMs);
        } else {
            criticality::killGroup(*m_process, SIGKILL);
        }
    });
}

LanguageClient::~LanguageClient()
{
    m_startTimer.stop();
    m_stopTimer.stop();
    if (m_process) {
        m_process->disconnect(this);
        if (m_process->state() != QProcess::NotRunning) {
            if (m_state == QLatin1String("ready")) {
                QJsonObject exit{{QStringLiteral("jsonrpc"), QStringLiteral("2.0")},
                                 {QStringLiteral("method"), QStringLiteral("exit")}};
                sendNow(QJsonDocument(exit).toJson(QJsonDocument::Compact));
            }
            criticality::killGroup(*m_process, SIGTERM);
            if (!m_process->waitForFinished(500)) {
                criticality::killGroup(*m_process, SIGKILL);
                m_process->waitForFinished(1000);
            }
        }
        delete m_process;
        m_process = nullptr;
    }
}

// ---- properties -----------------------------------------------------------

void LanguageClient::setCommand(const QStringList &v)
{
    if (v == m_command)
        return;
    m_command = v;
    Q_EMIT commandChanged();
}

void LanguageClient::setRoot(const QString &v)
{
    if (v == m_root)
        return;
    m_root = v;
    Q_EMIT rootChanged();
}

void LanguageClient::setLanguageId(const QString &v)
{
    if (v == m_languageId)
        return;
    m_languageId = v;
    Q_EMIT languageIdChanged();
}

void LanguageClient::setStartTimeout(int v)
{
    if (v == m_startTimeout)
        return;
    m_startTimeout = v;
    Q_EMIT startTimeoutChanged();
}

QString LanguageClient::serverName() const
{
    if (!m_serverName.isEmpty())
        return m_serverName;
    return m_command.isEmpty() ? QString() : QFileInfo(m_command.first()).fileName();
}

bool LanguageClient::canComplete() const
{
    return m_capabilities.value(QStringLiteral("completionProvider")).isObject();
}

bool LanguageClient::canHover() const
{
    return provided(m_capabilities.value(QStringLiteral("hoverProvider")));
}

bool LanguageClient::canDefinition() const
{
    return provided(m_capabilities.value(QStringLiteral("definitionProvider")));
}

bool LanguageClient::canFormat() const
{
    return provided(m_capabilities.value(QStringLiteral("documentFormattingProvider")));
}

bool LanguageClient::wantsSave() const
{
    // a bare TextDocumentSyncKind number says nothing of saves; only the
    // options object's `save` (true, or SaveOptions) asks for them
    const QJsonValue sync = m_capabilities.value(QStringLiteral("textDocumentSync"));
    if (!sync.isObject())
        return false;
    const QJsonValue save = sync.toObject().value(QStringLiteral("save"));
    return save.isObject() || (save.isBool() && save.toBool());
}

QStringList LanguageClient::triggerCharacters() const
{
    QStringList out;
    const QJsonArray list = m_capabilities.value(QStringLiteral("completionProvider"))
                                .toObject()
                                .value(QStringLiteral("triggerCharacters"))
                                .toArray();
    for (const QJsonValue &v : list)
        out << v.toString();
    return out;
}

qint64 LanguageClient::pid() const
{
    return m_process ? m_process->processId() : 0;
}

bool LanguageClient::isAlive() const
{
    return m_state != QLatin1String("failed") && m_state != QLatin1String("stopped")
        && m_state != QLatin1String("stopping");
}

void LanguageClient::hold()
{
    ++m_holds;
    Q_EMIT holdsChanged();
}

void LanguageClient::unhold()
{
    if (m_holds == 0)
        return;
    --m_holds;
    Q_EMIT holdsChanged();
}

void LanguageClient::setNote(const QString &note, const QString &detail)
{
    if (note == m_note && detail == m_detail)
        return;
    m_note = note;
    m_detail = detail;
    Q_EMIT noteChanged();
}

void LanguageClient::setState(const QString &state, const QString &error)
{
    if (state == m_state && error == m_error)
        return;
    m_state = state;
    m_error = error;
    Q_EMIT stateChanged();
}

QString LanguageClient::lastStderr() const
{
    const QStringList lines = QString::fromUtf8(m_stderr).split(u'\n', Qt::SkipEmptyParts);
    for (auto it = lines.crbegin(); it != lines.crend(); ++it) {
        const QString line = it->trimmed();
        if (!line.isEmpty())
            return line.size() > 300 ? line.left(300) + QStringLiteral("…") : line;
    }
    return QString();
}

// ---- life -----------------------------------------------------------------

void LanguageClient::start()
{
    if (m_state == QLatin1String("starting") || m_state == QLatin1String("ready")
        || m_state == QLatin1String("stopping"))
        return;
    m_stopping = false;
    m_stopStep = 0;
    m_in.clear();
    m_stderr.clear();
    m_capabilities = QJsonObject();
    m_serverName.clear();
    m_progress.clear();
    m_progressOrder.clear();
    if (!m_progressText.isEmpty()) {
        m_progressText.clear();
        Q_EMIT progressChanged();
    }
    Q_EMIT capabilitiesChanged();

    if (m_command.isEmpty()) {
        fail(QStringLiteral("no command"));
        return;
    }
    const QString program = criticality::findProgram(m_command.first());
    if (program.isEmpty()) {
        fail(QStringLiteral("%1 is not installed").arg(m_command.first()));
        return;
    }
    // (the pool asks first; this holds for a client made any other way)
    if (!FolderTrust::instance()->allows(m_root)) {
        fail(QStringLiteral("held: %1 is not a trusted folder").arg(m_root));
        return;
    }

    setState(QStringLiteral("starting"));
    m_startTimer.start(m_startTimeout);
    // one of rustup's stand-ins: every tool rustup manages is a link to
    // rustup itself, there whether or not the toolchain has the tool
    const QFileInfo real(QFileInfo(program).canonicalFilePath());
    if (real.fileName() == QLatin1String("rustup") && QFileInfo(program).fileName() != QLatin1String("rustup"))
        askRustup(program, real.absoluteFilePath());
    else
        launch(program);
}

// `rustup which <tool>` in the project folder (the folder's toolchain
// override counts): the tool's path, or why there is none
void LanguageClient::askRustup(const QString &program, const QString &rustup)
{
    const QString tool = QFileInfo(program).fileName();
    if (m_preflight) {
        m_preflight->disconnect(this);
        m_preflight->deleteLater();
    }
    auto *p = new QProcess(this);
    m_preflight = p;
    p->setProgram(rustup);
    p->setArguments({QStringLiteral("which"), tool});
    p->setProcessEnvironment(criticality::scrubbedEnvironment());
    p->setWorkingDirectory(!m_root.isEmpty() && QFileInfo(m_root).isDir() ? m_root : QDir::homePath());
    p->setStandardInputFile(QProcess::nullDevice());
    criticality::dieWithParent(*p);
    connect(p, &QProcess::errorOccurred, this, [this, p, program](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart || p != m_preflight)
            return;
        // rustup itself can't be asked: let the stand-in speak for itself
        m_preflight = nullptr;
        p->deleteLater();
        if (m_state == QLatin1String("starting"))
            launch(program);
    });
    connect(p, &QProcess::finished, this, [this, p, program, tool](int code, QProcess::ExitStatus status) {
        if (p != m_preflight)
            return;
        m_preflight = nullptr;
        p->deleteLater();
        if (m_state != QLatin1String("starting"))
            return;
        if (status == QProcess::NormalExit && code == 0) {
            launch(program);
            return;
        }
        // error: unknown binary 'rust-analyzer' in toolchain 'stable-…'
        const QString said = QString::fromUtf8(p->readAllStandardError());
        static const QRegularExpression chain(QStringLiteral("toolchain '([^']+)'"));
        const QString toolchain = chain.match(said).captured(1);
        if (said.contains(QLatin1String("unknown binary")) || said.contains(QLatin1String("is not installed"))) {
            fail(QStringLiteral("%1 isn't installed for the Rust toolchain in use%2. Run: rustup component add %1")
                     .arg(tool, toolchain.isEmpty() ? QString() : QStringLiteral(" (%1)").arg(toolchain)));
        } else {
            const QString line = said.trimmed().section(u'\n', 0, 0);
            fail(QStringLiteral("rustup can't run %1%2").arg(tool, line.isEmpty() ? QString() : QStringLiteral(": ") + line));
        }
    });
    p->start();
}

void LanguageClient::launch(const QString &program)
{
    if (m_process) {
        m_process->disconnect(this);
        m_process->deleteLater();
    }
    m_process = new QProcess(this);
    m_process->setProgram(program);
    m_process->setArguments(m_command.mid(1));
    m_process->setProcessChannelMode(QProcess::SeparateChannels);
    QProcessEnvironment env = criticality::scrubbedEnvironment();
    for (auto it = m_environment.cbegin(); it != m_environment.cend(); ++it)
        env.insert(it.key(), it.value());
    m_process->setProcessEnvironment(env);
    m_process->setWorkingDirectory(!m_root.isEmpty() && QFileInfo(m_root).isDir() ? m_root : QDir::homePath());
    criticality::dieWithParent(*m_process);
    connect(m_process, &QProcess::readyReadStandardOutput, this, &LanguageClient::onReadyRead);
    connect(m_process, &QProcess::readyReadStandardError, this, &LanguageClient::onStderr);
    connect(m_process, &QProcess::started, this, &LanguageClient::initialize);
    connect(m_process, &QProcess::finished, this, &LanguageClient::onFinished);
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            fail(QStringLiteral("%1 did not start: %2").arg(serverName(), m_process->errorString()));
    });
    m_process->start();
}

void LanguageClient::stop()
{
    m_queue.clear();
    m_startTimer.stop();
    if (!m_process || m_process->state() == QProcess::NotRunning) {
        if (m_state != QLatin1String("idle") && m_state != QLatin1String("failed"))
            setState(QStringLiteral("stopped"));
        failPending(QStringLiteral("the server was stopped"));
        return;
    }
    if (m_stopping)
        return;
    const bool wasReady = isReady();
    m_stopping = true;
    setState(QStringLiteral("stopping"));
    failPending(QStringLiteral("the server was stopped"));
    if (wasReady) {
        m_stopStep = 0;
        m_shutdownId = ++m_nextId;
        QPointer<LanguageClient> self(this);
        m_replies.insert(m_shutdownId, [self](const QJsonValue &, const QJsonObject &) {
            if (!self || !self->m_process || self->m_stopStep != 0)
                return;
            self->m_stopStep = 1;
            self->tell(QStringLiteral("exit"), nullValue());
            self->m_process->closeWriteChannel();
            self->m_stopTimer.start(StopStepMs);
        });
        QJsonObject msg{{QStringLiteral("jsonrpc"), QStringLiteral("2.0")},
                        {QStringLiteral("id"), m_shutdownId},
                        {QStringLiteral("method"), QStringLiteral("shutdown")},
                        {QStringLiteral("params"), nullValue()}};
        sendNow(QJsonDocument(msg).toJson(QJsonDocument::Compact));
        m_stopTimer.start(StopStepMs);
    } else {
        // not talking yet: no shutdown to ask for
        m_stopStep = 2;
        criticality::killGroup(*m_process, SIGTERM);
        m_stopTimer.start(StopStepMs);
    }
}

void LanguageClient::fail(const QString &why)
{
    m_startTimer.stop();
    m_stopTimer.stop();
    m_queue.clear();
    setState(QStringLiteral("failed"), why);
    failPending(why);
    if (m_process && m_process->state() != QProcess::NotRunning) {
        // it may still be running (no answer to initialize): end it
        m_stopping = true;
        m_stopStep = 2;
        criticality::killGroup(*m_process, SIGTERM);
        m_stopTimer.start(StopStepMs);
    }
}

void LanguageClient::failPending(const QString &why)
{
    const QJsonObject error{{QStringLiteral("code"), -32099}, {QStringLiteral("message"), why}};
    const auto replies = std::exchange(m_replies, {});
    const QList<int> qml = std::exchange(m_qmlPending, {});
    QPointer<LanguageClient> self(this);
    for (auto it = replies.cbegin(); it != replies.cend(); ++it) {
        if (it.key() == m_shutdownId)
            continue;
        it.value()(QJsonValue(), error);
        if (!self)
            return;
    }
    for (int id : qml) {
        Q_EMIT response(id, QVariant(), error.toVariantMap());
        if (!self)
            return;
    }
}

void LanguageClient::onFinished(int code, QProcess::ExitStatus status)
{
    m_startTimer.stop();
    m_stopTimer.stop();
    QPointer<LanguageClient> self(this);
    const QString tail = lastStderr();
    if (m_stopping) {
        if (m_state != QLatin1String("failed"))
            setState(QStringLiteral("stopped"));
    } else if (m_state == QLatin1String("starting")) {
        const QString how = status == QProcess::CrashExit ? QStringLiteral("crashed")
                                                          : QStringLiteral("exited %1").arg(code);
        fail(QStringLiteral("%1 before initialize%2").arg(how, tail.isEmpty() ? QString() : QStringLiteral(": ") + tail));
    } else if (m_state == QLatin1String("ready")) {
        const QString how = status == QProcess::CrashExit ? QStringLiteral("crashed")
                                                          : QStringLiteral("stopped on its own (exit %1)").arg(code);
        fail(tail.isEmpty() ? how : how + QStringLiteral(": ") + tail);
    }
    if (!self)
        return;
    failPending(QStringLiteral("the server exited"));
    if (!self)
        return;
    if (!m_progressText.isEmpty()) {
        m_progress.clear();
        m_progressOrder.clear();
        m_progressText.clear();
        Q_EMIT progressChanged();
    }
    if (m_process) {
        m_process->disconnect(this);
        m_process->deleteLater();
        m_process = nullptr;
    }
    Q_EMIT stateChanged(); // pid
    Q_EMIT exited(status == QProcess::CrashExit ? -1 : code);
}

// ---- sending --------------------------------------------------------------

void LanguageClient::sendNow(const QByteArray &body)
{
    if (body.isEmpty() || !m_process || m_process->state() != QProcess::Running)
        return;
    QByteArray frame = "Content-Length: " + QByteArray::number(body.size()) + "\r\n\r\n";
    frame += body;
    m_process->write(frame);
}

void LanguageClient::send(const QJsonObject &message)
{
    const QByteArray body = QJsonDocument(message).toJson(QJsonDocument::Compact);
    const int id = message.contains(QStringLiteral("id")) && message.contains(QStringLiteral("method"))
                       ? message.value(QStringLiteral("id")).toInt(-1)
                       : -1;
    if (isReady()) {
        sendNow(body);
        return;
    }
    m_queue.append({id, body});
    if (m_state == QLatin1String("idle"))
        start();
}

void LanguageClient::flushQueue()
{
    const QList<Outgoing> queue = std::exchange(m_queue, {});
    for (const Outgoing &o : queue)
        sendNow(o.body);
}

int LanguageClient::call(const QString &method, const QJsonValue &params, Reply reply)
{
    if (!isAlive())
        return -1;
    const int id = ++m_nextId;
    if (reply)
        m_replies.insert(id, std::move(reply));
    QJsonObject msg{{QStringLiteral("jsonrpc"), QStringLiteral("2.0")},
                    {QStringLiteral("id"), id},
                    {QStringLiteral("method"), method}};
    if (!params.isUndefined())
        msg.insert(QStringLiteral("params"), params);
    send(msg);
    return id;
}

bool LanguageClient::stillTrusted()
{
    if (FolderTrust::instance()->allows(m_root))
        return true;
    Q_EMIT untrusted();
    return false;
}

void LanguageClient::tell(const QString &method, const QJsonValue &params)
{
    if (!m_process && !isAlive())
        return;
    QJsonObject msg{{QStringLiteral("jsonrpc"), QStringLiteral("2.0")}, {QStringLiteral("method"), method}};
    if (!params.isUndefined())
        msg.insert(QStringLiteral("params"), params);
    // exit goes out even while stopping
    if (method == QLatin1String("exit")) {
        sendNow(QJsonDocument(msg).toJson(QJsonDocument::Compact));
        return;
    }
    if (!isAlive())
        return;
    send(msg);
}

int LanguageClient::request(const QString &method, const QVariant &params)
{
    const int id = call(method, fromQml(params), Reply());
    if (id >= 0)
        m_qmlPending.append(id);
    return id;
}

void LanguageClient::notify(const QString &method, const QVariant &params)
{
    tell(method, fromQml(params));
}

void LanguageClient::cancel(int id)
{
    m_replies.remove(id);
    m_qmlPending.removeOne(id);
    for (qsizetype i = 0; i < m_queue.size(); ++i) {
        if (m_queue.at(i).id == id) {
            // never sent: nothing to cancel on the server
            m_queue.removeAt(i);
            return;
        }
    }
    if (isReady())
        tell(QStringLiteral("$/cancelRequest"), QJsonObject{{QStringLiteral("id"), id}});
}

void LanguageClient::respond(const QVariant &id, const QVariant &result)
{
    reply(fromQml(id), fromQml(result));
}

void LanguageClient::reply(const QJsonValue &id, const QJsonValue &result)
{
    QJsonObject msg{{QStringLiteral("jsonrpc"), QStringLiteral("2.0")},
                    {QStringLiteral("id"), id},
                    {QStringLiteral("result"), result.isUndefined() ? nullValue() : result}};
    sendNow(QJsonDocument(msg).toJson(QJsonDocument::Compact));
}

void LanguageClient::replyError(const QJsonValue &id, int code, const QString &message)
{
    QJsonObject msg{{QStringLiteral("jsonrpc"), QStringLiteral("2.0")},
                    {QStringLiteral("id"), id},
                    {QStringLiteral("error"),
                     QJsonObject{{QStringLiteral("code"), code}, {QStringLiteral("message"), message}}}};
    sendNow(QJsonDocument(msg).toJson(QJsonDocument::Compact));
}

void LanguageClient::initialize()
{
    const QString rootUri = m_root.isEmpty() ? QString() : uriOf(m_root);
    const QJsonValue rootValue = m_root.isEmpty() ? nullValue() : QJsonValue(rootUri);
    QJsonArray folders;
    if (!m_root.isEmpty())
        folders.append(QJsonObject{{QStringLiteral("uri"), rootUri},
                                   {QStringLiteral("name"), QFileInfo(m_root).fileName()}});

    const QJsonObject textDocument{
        {QStringLiteral("synchronization"),
         QJsonObject{{QStringLiteral("didSave"), true}, {QStringLiteral("dynamicRegistration"), false}}},
        {QStringLiteral("completion"),
         QJsonObject{{QStringLiteral("completionItem"),
                      QJsonObject{{QStringLiteral("snippetSupport"), false},
                                  {QStringLiteral("documentationFormat"),
                                   QJsonArray{QStringLiteral("plaintext"), QStringLiteral("markdown")}}}},
                     {QStringLiteral("contextSupport"), true}}},
        {QStringLiteral("hover"),
         QJsonObject{{QStringLiteral("contentFormat"), QJsonArray{QStringLiteral("markdown"), QStringLiteral("plaintext")}}}},
        {QStringLiteral("definition"), QJsonObject{{QStringLiteral("linkSupport"), true}}},
        {QStringLiteral("publishDiagnostics"), QJsonObject{}},
        {QStringLiteral("formatting"), QJsonObject{{QStringLiteral("dynamicRegistration"), false}}},
    };
    const QJsonObject capabilities{
        {QStringLiteral("general"),
         QJsonObject{{QStringLiteral("positionEncodings"), QJsonArray{QStringLiteral("utf-16")}}}},
        {QStringLiteral("textDocument"), textDocument},
        {QStringLiteral("window"), QJsonObject{{QStringLiteral("workDoneProgress"), true}}},
        {QStringLiteral("workspace"),
         QJsonObject{{QStringLiteral("configuration"), true}, {QStringLiteral("workspaceFolders"), true}}},
    };
    const QJsonObject params{
        {QStringLiteral("processId"), QCoreApplication::applicationPid()},
        {QStringLiteral("clientInfo"),
         QJsonObject{{QStringLiteral("name"), QStringLiteral("criticality-shell")},
#ifdef CRITICALITY_VERSION
                     {QStringLiteral("version"), QStringLiteral(CRITICALITY_VERSION)}
#endif
         }},
        {QStringLiteral("rootUri"), rootValue},
        {QStringLiteral("rootPath"), m_root.isEmpty() ? nullValue() : QJsonValue(m_root)},
        {QStringLiteral("workspaceFolders"), m_root.isEmpty() ? nullValue() : QJsonValue(folders)},
        {QStringLiteral("capabilities"), capabilities},
        {QStringLiteral("trace"), QStringLiteral("off")},
    };
    QJsonObject withOptions = params;
    if (!m_options.isUndefined())
        withOptions.insert(QStringLiteral("initializationOptions"), m_options);
    m_initId = ++m_nextId;
    QPointer<LanguageClient> self(this);
    m_replies.insert(m_initId, [self](const QJsonValue &result, const QJsonObject &error) {
        if (self)
            self->onInitialized(result, error);
    });
    const QJsonObject msg{{QStringLiteral("jsonrpc"), QStringLiteral("2.0")},
                          {QStringLiteral("id"), m_initId},
                          {QStringLiteral("method"), QStringLiteral("initialize")},
                          {QStringLiteral("params"), withOptions}};
    sendNow(QJsonDocument(msg).toJson(QJsonDocument::Compact));
}

void LanguageClient::onInitialized(const QJsonValue &result, const QJsonObject &error)
{
    if (m_state != QLatin1String("starting"))
        return;
    if (!error.isEmpty()) {
        fail(QStringLiteral("initialize failed: %1").arg(error.value(QStringLiteral("message")).toString()));
        return;
    }
    m_startTimer.stop();
    const QJsonObject r = result.toObject();
    m_capabilities = r.value(QStringLiteral("capabilities")).toObject();
    m_serverName = r.value(QStringLiteral("serverInfo")).toObject().value(QStringLiteral("name")).toString();
    const QJsonObject msg{{QStringLiteral("jsonrpc"), QStringLiteral("2.0")},
                          {QStringLiteral("method"), QStringLiteral("initialized")},
                          {QStringLiteral("params"), QJsonObject{}}};
    sendNow(QJsonDocument(msg).toJson(QJsonDocument::Compact));
    m_readySince.start();
    setState(QStringLiteral("ready"));
    Q_EMIT capabilitiesChanged();
    flushQueue();
}

// ---- receiving ------------------------------------------------------------

void LanguageClient::onStderr()
{
    if (!m_process)
        return;
    m_stderr += m_process->readAllStandardError();
    if (m_stderr.size() > StderrKeep)
        m_stderr.remove(0, m_stderr.size() - StderrKeep);
}

void LanguageClient::onReadyRead()
{
    if (!m_process)
        return;
    // turned away for what it sent: the rest is not read
    if (m_state == QLatin1String("failed")) {
        m_process->readAllStandardOutput();
        return;
    }
    m_in += m_process->readAllStandardOutput();
    // (what the server says is not trusted for a size: a length near the
    // largest number made "headerEnd + 4 + length" wrap, and the loop read
    // the same header for ever on the GUI thread; a merely huge one let the
    // buffer grow without end)
    constexpr qint64 MaxMessage = 64ll * 1024 * 1024;
    constexpr qsizetype MaxHeader = 64 * 1024;
    QPointer<LanguageClient> self(this);
    while (self && m_process) {
        const qsizetype headerEnd = m_in.indexOf("\r\n\r\n");
        if (headerEnd < 0) {
            // a header that never ends: the server is not speaking LSP
            if (m_in.size() > MaxHeader) {
                m_in.clear();
                qWarning("language server %s: a header longer than %lld bytes, stopped", qPrintable(serverName()),
                         qlonglong(MaxHeader));
                fail(QStringLiteral("%1 sent a header that never ended").arg(serverName()));
            }
            return;
        }
        if (headerEnd > MaxHeader) {
            m_in.clear();
            qWarning("language server %s: a header longer than %lld bytes, stopped", qPrintable(serverName()),
                     qlonglong(MaxHeader));
            fail(QStringLiteral("%1 sent a header that never ended").arg(serverName()));
            return;
        }
        qint64 length = -1;
        bool bad = false;
        const QList<QByteArray> headers = m_in.left(headerEnd).split('\n');
        for (const QByteArray &raw : headers) {
            const QByteArray h = raw.trimmed();
            const qsizetype colon = h.indexOf(':');
            if (colon > 0 && h.left(colon).trimmed().toLower() == "content-length") {
                bool ok = false;
                length = h.mid(colon + 1).trimmed().toLongLong(&ok);
                if (!ok || length < 0 || length > MaxMessage)
                    bad = true;
            }
        }
        if (bad) {
            m_in.clear();
            qWarning("language server %s: a Content-Length that is not 0 to %lld bytes, stopped",
                     qPrintable(serverName()), qlonglong(MaxMessage));
            fail(QStringLiteral("%1 sent a message size that can't be right").arg(serverName()));
            return;
        }
        if (length < 0) {
            m_in.remove(0, headerEnd + 4);
            continue;
        }
        if (m_in.size() - headerEnd - 4 < length)
            return;
        const QByteArray body = m_in.mid(headerEnd + 4, length);
        m_in.remove(0, headerEnd + 4 + length);
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(body, &err);
        if (err.error != QJsonParseError::NoError || !doc.isObject()) {
            qWarning("language server %s: unreadable message (%s)", qPrintable(serverName()),
                     qPrintable(err.errorString()));
            continue;
        }
        handle(doc.object());
    }
}

void LanguageClient::handle(const QJsonObject &message)
{
    const QJsonValue id = message.value(QStringLiteral("id"));
    const QString method = message.value(QStringLiteral("method")).toString();
    if (!method.isEmpty()) {
        const QJsonValue params = message.value(QStringLiteral("params"));
        if (!id.isUndefined() && !id.isNull())
            handleServerRequest(id, method, params);
        else
            handleNotification(method, params);
        return;
    }
    if (id.isUndefined())
        return;
    const int n = id.toInt(-1);
    const QJsonValue result = message.value(QStringLiteral("result"));
    const QJsonObject error = message.value(QStringLiteral("error")).toObject();
    if (auto it = m_replies.find(n); it != m_replies.end()) {
        const Reply reply = it.value();
        m_replies.erase(it);
        reply(result, error);
    } else if (m_qmlPending.removeOne(n)) {
        Q_EMIT response(n, result.toVariant(), error.toVariantMap());
    }
}

void LanguageClient::handleServerRequest(const QJsonValue &id, const QString &method, const QJsonValue &params)
{
    if (method == QLatin1String("workspace/configuration")) {
        // the few settings the pool set for this server, by section; null
        // (the server's default) for the rest
        QJsonArray out;
        const QJsonArray items = params.toObject().value(QStringLiteral("items")).toArray();
        for (const QJsonValue &item : items) {
            QJsonValue at = m_settings;
            const QStringList keys = item.toObject().value(QStringLiteral("section")).toString().split(u'.', Qt::SkipEmptyParts);
            if (keys.isEmpty())
                at = nullValue();
            for (const QString &key : keys)
                at = at.toObject().value(key);
            out.append(at.isUndefined() ? nullValue() : at);
        }
        reply(id, out);
    } else if (method == QLatin1String("client/registerCapability")
               || method == QLatin1String("client/unregisterCapability")
               || method == QLatin1String("window/workDoneProgress/create")
               || method == QLatin1String("window/showMessageRequest")) {
        reply(id, nullValue());
    } else if (method == QLatin1String("workspace/applyEdit")) {
        reply(id, QJsonObject{{QStringLiteral("applied"), false}});
    } else if (method == QLatin1String("workspace/workspaceFolders")) {
        QJsonArray folders;
        if (!m_root.isEmpty())
            folders.append(QJsonObject{{QStringLiteral("uri"), uriOf(m_root)},
                                       {QStringLiteral("name"), QFileInfo(m_root).fileName()}});
        reply(id, folders);
    } else {
        replyError(id, -32601, QStringLiteral("method not found: ") + method);
    }
}

void LanguageClient::handleNotification(const QString &method, const QJsonValue &params)
{
    const QJsonObject p = params.toObject();
    if (method == QLatin1String("textDocument/publishDiagnostics")) {
        const QString path = QUrl(p.value(QStringLiteral("uri")).toString()).toLocalFile();
        Q_EMIT diagnostics(path, toDiagnostics(p.value(QStringLiteral("diagnostics")).toArray()));
        return;
    }
    if (method == QLatin1String("$/progress")) {
        const QString token = p.value(QStringLiteral("token")).toVariant().toString();
        const QJsonObject value = p.value(QStringLiteral("value")).toObject();
        const QString kind = value.value(QStringLiteral("kind")).toString();
        if (kind == QLatin1String("end")) {
            m_progress.remove(token);
            m_progressOrder.removeAll(token);
        } else if (kind == QLatin1String("begin") || kind == QLatin1String("report")) {
            // begin carries the title; reports keep it and update the rest
            QString title = kind == QLatin1String("begin") ? value.value(QStringLiteral("title")).toString()
                                                           : m_progress.value(token).section(u'\x1f', 0, 0);
            const QString message = value.value(QStringLiteral("message")).toString();
            const QJsonValue pct = value.value(QStringLiteral("percentage"));
            QString text = title;
            if (!message.isEmpty())
                text += (text.isEmpty() ? QString() : QStringLiteral(": ")) + message;
            if (pct.isDouble())
                text += QStringLiteral(" (%1%)").arg(pct.toInt());
            m_progress.insert(token, title + u'\x1f' + text);
            m_progressOrder.removeAll(token);
            m_progressOrder.append(token);
        }
        const QString now = m_progressOrder.isEmpty()
                                ? QString()
                                : m_progress.value(m_progressOrder.constLast()).section(u'\x1f', 1);
        if (now != m_progressText) {
            m_progressText = now;
            Q_EMIT progressChanged();
        }
        return;
    }
    if (method == QLatin1String("window/showMessage") || method == QLatin1String("window/logMessage")) {
        // 1 is an error; the rest is chatter
        if (p.value(QStringLiteral("type")).toInt() == 1)
            qWarning("language server %s: %s", qPrintable(serverName()),
                     qPrintable(p.value(QStringLiteral("message")).toString().left(500)));
    }
    Q_EMIT notification(method, params.toVariant());
}

QVariantList LanguageClient::toDiagnostics(const QJsonArray &list)
{
    QVariantList out;
    out.reserve(list.size());
    for (const QJsonValue &v : list) {
        const QJsonObject d = v.toObject();
        const QJsonObject range = d.value(QStringLiteral("range")).toObject();
        const QJsonObject start = range.value(QStringLiteral("start")).toObject();
        const QJsonObject end = range.value(QStringLiteral("end")).toObject();
        const QJsonValue code = d.value(QStringLiteral("code"));
        out.append(QVariantMap{
            {QStringLiteral("line"), start.value(QStringLiteral("line")).toInt()},
            {QStringLiteral("column"), start.value(QStringLiteral("character")).toInt()},
            {QStringLiteral("endLine"), end.value(QStringLiteral("line")).toInt()},
            {QStringLiteral("endColumn"), end.value(QStringLiteral("character")).toInt()},
            {QStringLiteral("severity"), d.value(QStringLiteral("severity")).toInt(1)},
            {QStringLiteral("message"), d.value(QStringLiteral("message")).toString()},
            {QStringLiteral("source"), d.value(QStringLiteral("source")).toString()},
            {QStringLiteral("code"), code.isString() ? code.toString() : code.isDouble() ? QString::number(code.toInt()) : QString()},
        });
    }
    return out;
}
