// plugin/src/languageclient.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QByteArray>
#include <QElapsedTimer>
#include <QHash>
#include <QJsonObject>
#include <QJsonValue>
#include <QList>
#include <QObject>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariant>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <functional>

// One language server: its process, the JSON-RPC between us, and its life.
//
// The editor gets these from a LanguagePool (one per command and project
// folder, shared by the buffers in it), and CodeAssist does the talking for a
// buffer; QML rarely needs more than state, error, serverName and progress.
//
// start() runs command (argv) in root with the shell's environment scrubbed
// (childprocess.h) and tied to the shell's life, then sends initialize.
// Requests and notifications made before the server answers it wait in a
// queue and go out, in order, once it has (state "ready"). Messages are
// framed with Content-Length headers in UTF-8 bytes; positions are UTF-16
// (the LSP default, a QTextBlock's columns).
//
// The server's own requests are answered here, as a client that keeps few
// settings: workspace/configuration gets, per item, what the pool set for
// its section (setSettings; "deno.enable" is looked up as deno, then
// enable) or null, capability
// registration, progress creation and message prompts get null,
// workspace/applyEdit {applied: false}, workspace/workspaceFolders the root,
// anything else "method not found". Without these clangd and qmlls stall.
// publishDiagnostics comes out as diagnostics(path, list) in CodeDocument's
// form, $/progress as progress, and window messages of the error kind as
// warnings in the log.
//
// A command that is one of rustup's stand-ins (rust-analyzer, when rustup
// is what put it on PATH) is asked about first, `rustup which`: without the
// component the stand-in only ever ends in "infinite recursion detected",
// and the failure says what to install instead.
//
// It fails (state "failed", error saying why in a sentence the status strip
// shows: not installed, exited 1 before initialize with its last stderr
// line, no answer to initialize within startTimeout, or stopped on its own
// later) and never restarts on its own:
// LanguagePool::restart() does that when asked. stop() is polite: shutdown,
// exit, SIGTERM after 2 s, SIGKILL 2 s later, each to the process group.
// Deleting the client kills the server at once.
class LanguageClient : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // argv; the program is found on PATH
    Q_PROPERTY(QStringList command READ command WRITE setCommand NOTIFY commandChanged)
    // the workspace folder, and the server's working directory
    Q_PROPERTY(QString root READ root WRITE setRoot NOTIFY rootChanged)
    Q_PROPERTY(QString languageId READ languageId WRITE setLanguageId NOTIFY languageIdChanged)
    // ms to wait for initialize's answer before giving up
    Q_PROPERTY(int startTimeout READ startTimeout WRITE setStartTimeout NOTIFY startTimeoutChanged)
    // "idle" "starting" "ready" "stopping" "stopped" "failed"
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    // why it failed, in words ("" otherwise)
    Q_PROPERTY(QString error READ error NOTIFY stateChanged)
    // what it can't do in this folder though it runs, and what was found
    // for it (ServerSetup's, set by the pool)
    Q_PROPERTY(QString note READ note NOTIFY noteChanged)
    Q_PROPERTY(QString detail READ detail NOTIFY noteChanged)
    // initialize's serverInfo.name, else the program's name
    Q_PROPERTY(QString serverName READ serverName NOTIFY capabilitiesChanged)
    // what the server is busy with ($/progress), "" when nothing
    Q_PROPERTY(QString progress READ progress NOTIFY progressChanged)
    Q_PROPERTY(QVariantMap capabilities READ capabilities NOTIFY capabilitiesChanged)
    Q_PROPERTY(bool canComplete READ canComplete NOTIFY capabilitiesChanged)
    Q_PROPERTY(bool canHover READ canHover NOTIFY capabilitiesChanged)
    Q_PROPERTY(bool canDefinition READ canDefinition NOTIFY capabilitiesChanged)
    Q_PROPERTY(bool canFormat READ canFormat NOTIFY capabilitiesChanged)
    Q_PROPERTY(QStringList triggerCharacters READ triggerCharacters NOTIFY capabilitiesChanged)
    // the server process's pid while it runs, else 0 (for checks)
    Q_PROPERTY(qint64 pid READ pid NOTIFY stateChanged)
    // how many buffers use it (CodeAssist); the pool shuts it down at 0
    Q_PROPERTY(int holds READ holds NOTIFY holdsChanged)

public:
    // a reply to a request made from C++: result, or error (code, message)
    using Reply = std::function<void(const QJsonValue &result, const QJsonObject &error)>;

    explicit LanguageClient(QObject *parent = nullptr);
    ~LanguageClient() override;

    QStringList command() const { return m_command; }
    void setCommand(const QStringList &v);
    QString root() const { return m_root; }
    void setRoot(const QString &v);
    QString languageId() const { return m_languageId; }
    void setLanguageId(const QString &v);
    int startTimeout() const { return m_startTimeout; }
    void setStartTimeout(int v);
    QString state() const { return m_state; }
    QString error() const { return m_error; }
    QString note() const { return m_note; }
    QString detail() const { return m_detail; }
    void setNote(const QString &note, const QString &detail);
    // set over the scrubbed environment, and initialize's
    // initializationOptions (before start())
    void setEnvironment(const QHash<QString, QString> &v) { m_environment = v; }
    void setOptions(const QJsonValue &v) { m_options = v; }
    // the answers to the server's workspace/configuration, by section
    void setSettings(const QJsonObject &v) { m_settings = v; }
    QString serverName() const;
    QString progress() const { return m_progressText; }
    QVariantMap capabilities() const { return m_capabilities.toVariantMap(); }
    bool canComplete() const;
    bool canHover() const;
    bool canDefinition() const;
    bool canFormat() const;
    // the server asked for didSave (textDocumentSync.save); some (nil) exit
    // on a notification they didn't ask for
    bool wantsSave() const;
    QStringList triggerCharacters() const;
    qint64 pid() const;
    int holds() const { return m_holds; }
    bool isReady() const { return m_state == QLatin1String("ready"); }
    // ms since it answered initialize (it may still be reading the project)
    qint64 readyFor() const { return isReady() ? m_readySince.elapsed() : 0; }
    // still of use: not failed or stopped
    bool isAlive() const;

    // held by a buffer (CodeAssist), or let go
    void hold();
    void unhold();

    Q_INVOKABLE void start();
    Q_INVOKABLE void stop();
    // the id, or -1 when the server is gone (failed, stopped); the answer
    // comes as response(id, result, error)
    Q_INVOKABLE int request(const QString &method, const QVariant &params);
    Q_INVOKABLE void notify(const QString &method, const QVariant &params);
    // $/cancelRequest (or dropped from the queue if not yet sent)
    Q_INVOKABLE void cancel(int id);
    // answers a request the server made
    Q_INVOKABLE void respond(const QVariant &id, const QVariant &result);

    // the same from C++, without the QVariant round trip: the reply goes to
    // the callback (and not to response()); the callback also gets an error
    // when the server exits first
    int call(const QString &method, const QJsonValue &params, Reply reply);
    void tell(const QString &method, const QJsonValue &params);
    // whether its folder is still one the user trusts (FolderTrust::allows);
    // if not, says so (untrusted) for the pool to stop it
    bool stillTrusted();

    // an LSP Diagnostic[] in CodeDocument's form: [{line, column, endLine,
    // endColumn, severity, message, source, code}]
    static QVariantList toDiagnostics(const QJsonArray &list);

Q_SIGNALS:
    void commandChanged();
    void rootChanged();
    void languageIdChanged();
    void startTimeoutChanged();
    void stateChanged();
    void noteChanged();
    void progressChanged();
    void capabilitiesChanged();
    void holdsChanged();
    // its folder is no longer one the user trusts, as stillTrusted() found:
    // the pool stops it
    void untrusted();

    void response(int id, const QVariant &result, const QVariantMap &error);
    void notification(const QString &method, const QVariant &params);
    // publishDiagnostics, the uri as a local path
    void diagnostics(const QString &path, const QVariantList &list);
    void exited(int code);

private:
    struct Outgoing
    {
        int id = -1; // -1: a notification
        QByteArray body;
    };

    void setState(const QString &state, const QString &error = QString());
    void fail(const QString &why);
    void launch(const QString &program);
    void askRustup(const QString &program, const QString &rustup);
    void send(const QJsonObject &message);
    void sendNow(const QByteArray &body);
    void flushQueue();
    void initialize();
    void onInitialized(const QJsonValue &result, const QJsonObject &error);
    void onReadyRead();
    void onStderr();
    void onFinished(int code, QProcess::ExitStatus status);
    void handle(const QJsonObject &message);
    void handleServerRequest(const QJsonValue &id, const QString &method, const QJsonValue &params);
    void handleNotification(const QString &method, const QJsonValue &params);
    void reply(const QJsonValue &id, const QJsonValue &result);
    void replyError(const QJsonValue &id, int code, const QString &message);
    void failPending(const QString &why);
    void finishStop();
    QString lastStderr() const;

    QStringList m_command;
    QString m_root;
    QString m_languageId;
    int m_startTimeout = 30000;
    QString m_state = QStringLiteral("idle");
    QString m_error;
    QString m_note;
    QString m_detail;
    QHash<QString, QString> m_environment;
    QJsonValue m_options = QJsonValue(QJsonValue::Undefined);
    QJsonObject m_settings;
    QProcess *m_preflight = nullptr;
    QJsonObject m_capabilities;
    QString m_serverName;
    QHash<QString, QString> m_progress; // token -> text
    QStringList m_progressOrder;
    QString m_progressText;
    int m_holds = 0;
    QElapsedTimer m_readySince;

    QProcess *m_process = nullptr;
    QByteArray m_in;
    QByteArray m_stderr; // the last 64 KiB
    int m_nextId = 0;
    int m_initId = -1;
    int m_shutdownId = -1;
    QList<Outgoing> m_queue;
    QHash<int, Reply> m_replies;   // C++ requests in flight
    QList<int> m_qmlPending;       // QML requests in flight
    QTimer m_startTimer;
    QTimer m_stopTimer;
    int m_stopStep = 0;
    bool m_stopping = false;
};
