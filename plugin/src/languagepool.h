// plugin/src/languagepool.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class LanguageClient;
class QTimer;

// The text editor's language servers and formatters: which command serves
// which language, which project folder a file belongs to, and one running
// server per (command, folder), shared by every buffer in it. Each is
// started with what it needs in that folder beyond its command
// (serversetup.h: clangd's compile database and include folders).
//
// Built-in tables (commandFor / formatterFor) cover the common servers and
// formatters; servers and formatters (editor.servers / editor.formatters)
// override them per LSP language id, a value of "" turning one off. Commands
// are split like a shell would, without expansions; a formatter's command may
// hold {file} {ext} {dir} {temp} (Formatter).
//
// clientFor(languageId, path) gives the running client, starting one as
// needed, or null: no server for the language, not on PATH, LSP off, the
// folder not trusted (FolderTrust: serverHeld says so, and trust given
// starts it, through revision), or the server failed this session (it isn't retried until restart(languageId)).
// Missing servers are quiet: nothing is logged. statusFor() says which.
//
// A client nobody holds (CodeAssist holds the one it uses) is shut down
// idleTimeout after the last buffer let go, or after the last clientFor()
// that nothing took up. stopAll(), and the pool's end, stop every server.
//
// clientFor()'s answers change when revision goes up (a server failed or was
// restarted, the tables or enabled changed): bind with
// `pool.revision, pool.clientFor(id, path)` so QML asks again.
class LanguagePool : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    // languageId -> command string (or argv list); "" turns a built-in off
    Q_PROPERTY(QVariantMap servers READ servers WRITE setServers NOTIFY tablesChanged)
    // languageId -> formatter command template; "" turns a built-in off
    Q_PROPERTY(QVariantMap formatters READ formatters WRITE setFormatters NOTIFY tablesChanged)
    // the editor's project folder: the root for files inside it that have no
    // project markers of their own
    Q_PROPERTY(QString fallbackRoot READ fallbackRoot WRITE setFallbackRoot NOTIFY fallbackRootChanged)
    // ms an unheld server lives on
    Q_PROPERTY(int idleTimeout READ idleTimeout WRITE setIdleTimeout NOTIFY idleTimeoutChanged)
    // ms a server gets to answer initialize
    Q_PROPERTY(int startTimeout READ startTimeout WRITE setStartTimeout NOTIFY startTimeoutChanged)
    // [{languageId, root, command, state, serverName, error, progress, holds}]
    Q_PROPERTY(QVariantList clients READ clients NOTIFY clientsChanged)
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    explicit LanguagePool(QObject *parent = nullptr);
    ~LanguagePool() override;

    bool enabled() const { return m_enabled; }
    void setEnabled(bool v);
    QVariantMap servers() const { return m_servers; }
    void setServers(const QVariantMap &v);
    QVariantMap formatters() const { return m_formatters; }
    void setFormatters(const QVariantMap &v);
    QString fallbackRoot() const { return m_fallbackRoot; }
    void setFallbackRoot(const QString &v);
    int idleTimeout() const { return m_idleTimeout; }
    void setIdleTimeout(int v);
    int startTimeout() const { return m_startTimeout; }
    void setStartTimeout(int v);
    QVariantList clients() const;
    int revision() const { return m_revision; }

    Q_INVOKABLE LanguageClient *clientFor(const QString &languageId, const QString &path);
    // a holder let go of c: shut it down after idleTimeout if nothing
    // holds it (CodeAssist lets go by itself)
    Q_INVOKABLE void release(LanguageClient *c);
    // the server command for a language ("" none), and the formatter's
    Q_INVOKABLE QString commandFor(const QString &languageId) const;
    Q_INVOKABLE QString formatterFor(const QString &languageId) const;
    // the project folder a file's server runs in
    Q_INVOKABLE QString rootFor(const QString &languageId, const QString &path) const;
    // for the status strip: {state, command, root, serverName, error, note,
    // detail}, state "off" (LSP off), "none" (no server for it), "missing"
    // (not on PATH), or the client's ("idle" before one is asked for). note
    // is what a running server can't do in this folder (no compile
    // database, no Cargo.toml), detail what was found for it
    Q_INVOKABLE QVariantMap statusFor(const QString &languageId, const QString &path) const;
    // where a language's server is to be had, by package manager ("" for a
    // command of the user's own)
    Q_INVOKABLE QString packageFor(const QString &languageId) const;
    // what the trust gate holds for a file (FolderTrust): {root (real), server
    // and formatter (the program names that would run there, "" none),
    // trusted, above (stray files over a trusted root), target (the folder
    // trusting would clear: root, or the nearest stray file's), offer and
    // whyNot (FolderTrust's, for target), lone (root is the file's own
    // folder and holds no project file)}
    Q_INVOKABLE QVariantMap trustFor(const QString &languageId, const QString &path) const;
    // the folders on disk may have changed (a file above taken away, or
    // put there): a server whose folder is no longer allowed is stopped,
    // and every binding on revision asks again
    Q_INVOKABLE void recheck();
    // The drive mounted at folder is to be unmounted: a server's working
    // folder is its project, which keeps the drive busy for as long as it
    // runs. Those in it are stopped, and none is started there until
    // readmit(folder), the unmount done or refused. vacated(folder) says
    // when the last has gone (always later, never from in here).
    Q_INVOKABLE void vacate(const QString &folder);
    // servers may run in folder (again): every binding on revision asks
    Q_INVOKABLE void readmit(const QString &folder);
    // stops the language's servers and forgets their failures
    Q_INVOKABLE void restart(const QString &languageId);
    Q_INVOKABLE void stopAll();
    // the built-in tables, languageId -> command
    Q_INVOKABLE QVariantMap builtInServers() const;
    Q_INVOKABLE QVariantMap builtInFormatters() const;

    // argv for a language, from the tables ([] none)
    QStringList argvFor(const QString &languageId) const;

Q_SIGNALS:
    void enabledChanged();
    void tablesChanged();
    void fallbackRootChanged();
    void idleTimeoutChanged();
    void startTimeoutChanged();
    void clientsChanged();
    void revisionChanged();
    // a server ended in "failed" (it did not start, crashed, or never
    // answered initialize): once per failure, error a sentence to show
    void serverFailed(const QString &languageId, const QString &serverName, const QString &error, const QString &root);
    // a server was not started because root is not trusted: once a session
    // for each server and folder
    void serverHeld(const QString &languageId, const QString &serverName, const QString &root);
    // no server runs in folder (as vacate() was given it) any more
    void vacated(const QString &folder);

private:
    QString keyOf(const QStringList &argv, const QString &root) const;
    void bump();
    void armIdle(LanguageClient *c);
    void retire(LanguageClient *c);
    bool isVacated(const QString &root) const;
    void tellVacated();

    bool m_enabled = true;
    QVariantMap m_servers;
    QVariantMap m_formatters;
    QString m_fallbackRoot;
    int m_idleTimeout = 30000;
    int m_startTimeout = 30000;
    int m_revision = 0;
    QHash<QString, LanguageClient *> m_clients; // key -> client
    QHash<LanguageClient *, QTimer *> m_idle;
    QSet<QString> m_heldSeen;
    QHash<QString, QString> m_vacated; // folder as given -> its real path
    QSet<QString> m_vacating;          // those vacated() is still owed for
};
