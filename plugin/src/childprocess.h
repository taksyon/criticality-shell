// plugin/src/childprocess.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QProcessEnvironment>
#include <QString>
#include <QStringList>

class QProcess;

// What the text editor's helper processes (language servers, formatters)
// share: the environment they get, a death tied to the shell's, and how
// their command lines are read.
namespace criticality {

// The shell's environment, minus what belongs to the shell alone: the
// criticality QML module's folders in QML_IMPORT_PATH / QML2_IMPORT_PATH
// (any entry naming criticality-shell or holding a Criticality/qmldir; a
// Qt program of another Qt version would trip over them) and the terminal's
// TERM, COLORTERM, TERM_PROGRAM, COLUMNS and LINES (no tty here), and what
// the root file says this process is (CRITICALITY_ROLE, CRITICALITY_APP).
// The same rules as the Terminal's childEnvironment().
QProcessEnvironment scrubbedEnvironment();

// Sets up p so its process dies with the shell, however the shell ends:
// PR_SET_PDEATHSIG (SIGTERM) in the child, and its own session (setsid), so
// killGroup() reaches whatever it started too. Call before start().
void dieWithParent(QProcess &p);

// Signals p's process group (the process and its children). Safe on a
// process that isn't running.
void killGroup(const QProcess &p, int signal);

// A command line split into words the way a shell would, without the
// expansions: whitespace separates, '...' is literal, "..." honours \" and
// \\, and a backslash outside quotes takes the next character as is.
QStringList splitCommand(const QString &command);

// argv[0] as an absolute path: itself when it holds a '/', else found on
// PATH; "" when there is no such executable.
QString findProgram(const QString &program);

} // namespace criticality
