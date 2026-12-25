// plugin/src/formatter.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

class QProcess;
class QTemporaryFile;
class QTimer;

// Runs an external formatter over a buffer's text, once per run().
//
// The command template is split like a shell would (no expansions), and
// these are filled in, inside any word:
//   {file}  the buffer's path (a name hint: clang-format --assume-filename)
//   {ext}   its suffix ("ts")
//   {dir}   its folder
//   {edition}  the Rust edition of its crate (the Cargo.toml above it; 2021
//           without one), for rustfmt, which reads no Cargo.toml itself
//   {temp}  a temporary file in $XDG_RUNTIME_DIR with the same suffix,
//           holding the text (for formatters that can't read stdin); it is
//           removed when the run ends
// Without {temp} the text goes to stdin, which is then closed. The formatter
// runs in the file's folder with the shell's environment scrubbed and dies
// with the shell (childprocess.h). It runs only in a folder FolderTrust
// covers (the file's real folder): elsewhere finished() says it was held.
//
// finished(id, ok, output, error): ok on exit 0 with something on stdout,
// which is output; otherwise error holds the last lines of stderr (or how it
// ended). A run longer than timeout is killed (its whole process group).
class Formatter : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // ms before a run is killed
    Q_PROPERTY(int timeout READ timeout WRITE setTimeout NOTIFY timeoutChanged)
    // a run is going
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit Formatter(QObject *parent = nullptr);
    ~Formatter() override;

    int timeout() const { return m_timeout; }
    void setTimeout(int v);
    bool busy() const { return !m_jobs.isEmpty(); }

    // starts a run; its id comes back in finished() (always, and never
    // before run() returns)
    Q_INVOKABLE int run(const QString &commandTemplate, const QString &text, const QString &path);
    // stops a run: finished(id, false, "", "cancelled")
    Q_INVOKABLE void cancel(int id);
    // the template's words with {file} {ext} {dir} filled in ({temp} left)
    Q_INVOKABLE QStringList expand(const QString &commandTemplate, const QString &path) const;

Q_SIGNALS:
    void timeoutChanged();
    void busyChanged();
    void finished(int id, bool ok, const QString &output, const QString &error);

private:
    struct Job
    {
        QProcess *process = nullptr;
        QTemporaryFile *temp = nullptr;
        QTimer *timer = nullptr;
        QByteArray out;
        QByteArray err;
        bool timedOut = false;
        bool cancelled = false;
    };

    void finish(int id, bool ok, const QString &output, const QString &error);
    void ended(int id);

    int m_timeout = 10000;
    int m_nextId = 0;
    QHash<int, Job> m_jobs;
};
