// plugin/src/appline.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QSocketNotifier;

// What ties an app that runs as a process of its own to the core that
// started it, as far as QML can't see it (services/CoreLink.qml and
// services/AppProcesses.qml use it; docs/dev/app-processes.md).
//
// The core holds the write end of a pipe that is the app's stdin. It says
// one line there, who it is and what it gives, and nothing after. The pipe
// closes with the core however the core goes: as it dies, and also as it
// crashes and Quickshell relaunches it inside the same pid, when no parent
// died and no death signal comes. Nothing of this is in the environment,
// so nothing the app starts (its terminal, a program) inherits it.
class AppLine : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit AppLine(QObject *parent = nullptr);

    // ---- in an app ----
    // What the core that started this process gave: { core: its pid, ... },
    // or {} when no core did (by hand, or from a terminal of the shell's).
    // Only the real parent counts. From here on this process ends by
    // ended(), not suddenly: SIGTERM and the end of the pipe both give it,
    // once, and a process still there GraceMs later is ended outright. (Its
    // crashes are the core's to deal with: Quickshell's own relaunch, which
    // would make two of it, is taken off.)
    Q_INVOKABLE QVariantMap begin();

    // ---- in the core ----
    // No app of an earlier life of this very process (one that crashed and
    // was relaunched in its pid) is left. Looks for them the first time it
    // is asked, before the core starts any, and tells them to end; ask again
    // until it says true.
    Q_INVOKABLE bool clear();
    // As `root` (the shell's root object) goes, the core quitting or loading
    // its files again, its apps end by themselves first: its Process objects,
    // which go after it, would kill them outright.
    Q_INVOKABLE void endAppsWith(QObject *root);

    // how long an app has to end by itself
    static constexpr int GraceMs = 2500;

Q_SIGNALS:
    // the core has gone, or this process is asked to end: write what waits,
    // and quit
    void ended();

private:
    void end();

    bool m_ended = false;
};
