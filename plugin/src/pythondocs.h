// plugin/src/pythondocs.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QObject>
#include <QString>

#include <functional>

class QProcess;

// What the Python that is installed says of a name of its own standard
// library ("math.pi", "builtins.len"), for the editor's hover card. It runs
// modules/editor/python_docs.py, which imports nothing of the user's: -I and
// -S keep the project, PYTHONPATH and every site package out, and it runs in
// /. The python is the first python3 on PATH, else the shell's own.
//
// An answer is kept; a newer question ends the one before it. One instance
// for the process (GUI thread), no program running between questions.
class PythonDocs : public QObject
{
    Q_OBJECT

public:
    struct Answer
    {
        QString text; // Markdown ("" nothing is known)
        QString source;
        // a value, not a function or a type: the server's words may be of
        // its type
        bool constant = false;
    };
    using Reply = std::function<void(const Answer &)>;

    static PythonDocs *instance();
    ~PythonDocs() override;

    // the reply comes later, always, unless forget() or a newer ask() came
    // first (at once for what is kept)
    void ask(const QString &helper, const QString &name, Reply reply);
    void forget();

private:
    explicit PythonDocs(QObject *parent = nullptr) : QObject(parent) {}

    QHash<QString, Answer> m_kept;
    QProcess *m_process = nullptr;
};
