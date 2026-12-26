// plugin/src/lastcall.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "lastcall.h"
#include "logger.h"

#include <QElapsedTimer>
#include <QEvent>
#include <QList>
#include <QQmlEngine>

#include <atomic>
#include <csignal>

namespace {

bool s_rung = false;
std::atomic<bool> s_over{false};
// the roots of the shell that are up: two while its files are loaded again
QList<QObject *> s_roots;

} // namespace

LastCall::LastCall(QObject *parent)
    : QObject(parent)
{
}

LastCall *LastCall::bell()
{
    // (never destroyed: a buffer going late may still be connected)
    static auto *one = new LastCall(nullptr);
    return one;
}

LastCall *LastCall::create(QQmlEngine *engine, QJSEngine *)
{
    auto *mine = new LastCall(nullptr);
    connect(bell(), &LastCall::called, mine, &LastCall::called);
    connect(bell(), &LastCall::closing, mine, &LastCall::closing);
    // (Quickshell's own answer to these only marks the root to be deleted)
    connect(engine, &QQmlEngine::quit, bell(), &LastCall::ring);
    connect(engine, &QQmlEngine::exit, bell(), &LastCall::ring);
    return mine;
}

void LastCall::watch(QObject *root)
{
    if (!root || s_roots.contains(root))
        return;
    s_roots.append(root);
    // Quickshell has it deleted later, on every way out but a signal's.
    // Heard as that comes round, with the root still whole: by the time it
    // says that it is destroyed its QML is dead, and that of the windows
    // under it, which could no longer say what they show. (One loaded again
    // is made, and watched, before the old one goes.)
    root->installEventFilter(bell());
    connect(root, &QObject::destroyed, bell(), [root] { rootGoes(root); });
}

bool LastCall::eventFilter(QObject *root, QEvent *event)
{
    if (event->type() == QEvent::DeferredDelete)
        rootGoes(root);
    return QObject::eventFilter(root, event);
}

void LastCall::rootGoes(QObject *root)
{
    if (s_roots.removeOne(root) && s_roots.isEmpty())
        ring();
}

void LastCall::ring()
{
    if (s_rung)
        return;
    s_rung = true;
    // Quickshell's crash handler would bring up a new shell where this one
    // was told to go
    for (const int sig : {SIGSEGV, SIGABRT, SIGFPE, SIGILL, SIGBUS, SIGTRAP})
        ::signal(sig, SIG_DFL);
    criticality::logStop(0);
    QElapsedTimer took;
    took.start();
    Q_EMIT bell()->called();
    Q_EMIT bell()->closing();
    criticality::logLine(QStringLiteral("what was waiting was written in %1 ms").arg(took.elapsed()));
    s_over = true;
}

bool LastCall::over()
{
    return s_over;
}
