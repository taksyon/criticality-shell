// plugin/src/codehover.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "hovertidy.h"
#include "worddocs.h"

#include <QJsonObject>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariantMap>

class CodeAssist;
class LanguageClient;

// One buffer's question "what is this word" (internal to CodeAssist): the
// language server and the shell's own docs (worddocs.h, pythondocs.h) asked
// side by side, and one answer made of the two (hovertidy.h).
//
// The server is asked at the right time. While it is still starting, or
// says it has nothing (or "content modified") while it reads the project
// (rust-analyzer answers null until its crates are in), the question waits
// and is asked again, and what the shell knows itself is said meanwhile,
// with what is waited for. A server that takes its time over an answer does
// not hold back what is known either: after m_patience that is said, and
// python is asked for its own. The question ends with cancel(), a newer one
// or an edit.
class CodeHover : public QObject
{
    Q_OBJECT

public:
    explicit CodeHover(CodeAssist *assist);

    // `keyed`: asked at the cursor, which stands past a word's end too
    void ask(int pos, bool keyed);
    void cancel();
    // the server's state moved on: ready, busy, gone
    void serverMoved();

Q_SIGNALS:
    // as CodeAssist::hovered
    void answered(int pos, const QVariantMap &answer);
    void stale();

private:
    void askServer();
    void askWords();
    void askPython();
    void onReply(const QJsonValue &result, const QJsonObject &error);
    bool busy() const;
    QString waitingFor() const;
    void settle();
    void say(bool whole);
    void sayNothing(int pos);
    // names of JavaScript's that this engine does not have
    QString missing(const QStringList &builtins) const;

    CodeAssist *m_assist;
    QTimer m_again;    // the server, asked again
    QTimer m_patience; // what is known, said without the rest
    int m_seq = 0;
    bool m_active = false;
    int m_pos = -1;
    int m_at = -1; // the place asked about (m_pos, or the word before it)
    int m_revision = -1;
    int m_id = -1;
    QPointer<LanguageClient> m_asked;
    bool m_serverDone = false;
    bool m_wordsDone = false;
    bool m_pythonDone = false;
    bool m_constant = false;
    bool m_late = false; // m_patience is over
    criticality::Hover m_server;
    criticality::WordDoc m_words;
    QString m_said;
};
