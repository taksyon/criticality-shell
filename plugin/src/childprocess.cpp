// plugin/src/childprocess.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "childprocess.h"

#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>

#include <csignal>
#include <sys/prctl.h>
#include <unistd.h>

namespace criticality {

QProcessEnvironment scrubbedEnvironment()
{
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    for (const char *name : {"TERM", "COLORTERM", "TERM_PROGRAM", "COLUMNS", "LINES", "CRITICALITY_ROLE", "CRITICALITY_APP"})
        env.remove(QString::fromLatin1(name));
    for (const char *var : {"QML_IMPORT_PATH", "QML2_IMPORT_PATH"}) {
        const QString name = QString::fromLatin1(var);
        if (!env.contains(name))
            continue;
        QStringList kept;
        const QStringList parts = env.value(name).split(u':');
        for (const QString &part : parts) {
            if (part.isEmpty() || part.contains(QLatin1String("criticality-shell"))
                || QFileInfo::exists(part + QStringLiteral("/Criticality/qmldir")))
                continue;
            kept << part;
        }
        if (kept.isEmpty())
            env.remove(name);
        else
            env.insert(name, kept.join(u':'));
    }
    return env;
}

void dieWithParent(QProcess &p)
{
    const pid_t parent = getpid();
    // runs in the child between fork and exec: async-signal-safe calls only
    p.setChildProcessModifier([parent] {
        setsid();
        prctl(PR_SET_PDEATHSIG, SIGTERM);
        // the shell died before the line above: nobody would send it
        if (getppid() != parent)
            _exit(127);
    });
}

void killGroup(const QProcess &p, int signal)
{
    const qint64 pid = p.processId();
    if (pid <= 0)
        return;
    // the group is the process's own (setsid in dieWithParent); fall back to
    // the process alone if it never got that far
    if (::kill(-pid_t(pid), signal) != 0)
        ::kill(pid_t(pid), signal);
}

QStringList splitCommand(const QString &command)
{
    QStringList words;
    QString word;
    bool inWord = false;
    enum { None, Single, Double } quote = None;
    for (qsizetype i = 0; i < command.size(); ++i) {
        const QChar c = command.at(i);
        if (quote == Single) {
            if (c == u'\'')
                quote = None;
            else
                word += c;
            continue;
        }
        if (quote == Double) {
            if (c == u'"') {
                quote = None;
            } else if (c == u'\\' && i + 1 < command.size()
                       && (command.at(i + 1) == u'"' || command.at(i + 1) == u'\\')) {
                word += command.at(++i);
            } else {
                word += c;
            }
            continue;
        }
        if (c.isSpace()) {
            if (inWord)
                words << word;
            word.clear();
            inWord = false;
            continue;
        }
        inWord = true;
        if (c == u'\'')
            quote = Single;
        else if (c == u'"')
            quote = Double;
        else if (c == u'\\' && i + 1 < command.size())
            word += command.at(++i);
        else
            word += c;
    }
    if (inWord)
        words << word;
    return words;
}

QString findProgram(const QString &program)
{
    if (program.isEmpty())
        return QString();
    if (program.contains(u'/')) {
        const QFileInfo info(program);
        return info.isFile() && info.isExecutable() ? info.absoluteFilePath() : QString();
    }
    return QStandardPaths::findExecutable(program);
}

} // namespace criticality
