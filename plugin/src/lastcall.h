// plugin/src/lastcall.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

class QJSEngine;
class QQmlEngine;

// The last call before the shell goes: said once, on the main thread, with
// every window and service still there, so that what waits on a timer is
// written now. In two rounds: `called`, at which whoever holds something
// hands it on (a window what it shows, a buffer its recovery copy, a
// service its state), then `closing`, at which the files with a write
// waiting write it (services/StateFile.qml). What a handler starts is not
// waited for: write, and let the write be done, before returning.
//
// It comes however the process is stopped in an orderly way:
//  - SIGTERM, SIGINT, SIGHUP (a restart, a rebuild, the session's end),
//    which end the process as soon as it is done. The logger takes those
//    (Logger, watchSignals): nothing runs in the signal handler, and a main
//    thread that does not answer in time is not waited for;
//  - Qt.quit() and Qt.exit(), and Quickshell's own `kill`, which take the
//    windows down before Qt's aboutToQuit could be heard: before the first
//    of them goes.
// Not when Quickshell loads the files again, which goes on; nor for a kill,
// a crash or a compositor that goes first (Qt ends the process as the
// Wayland connection breaks), which leave no moment for it.
//
// From here on the process is on its way out whatever happens: a crash in
// what is left ends it, and does not have Quickshell start it again.
class LastCall : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    static LastCall *create(QQmlEngine *engine, QJSEngine *scripts);

    // `root`, the shell's root object, is one of those the call comes
    // before: with the last of them gone, not in a reload, the shell goes
    Q_INVOKABLE void watch(QObject *root);

    // ---- for C++ ----
    // whose signals every engine's own repeats: connect to this one
    static LastCall *bell();
    // make the call, unless it was made (main thread only)
    static void ring();
    // it is over: everybody has been called and has returned (any thread)
    static bool over();

Q_SIGNALS:
    void called();
    void closing();

protected:
    // (on the bell: the watched roots' events)
    bool eventFilter(QObject *root, QEvent *event) override;

private:
    explicit LastCall(QObject *parent);
    // that root is on its way out; with no other up, the shell is
    static void rootGoes(QObject *root);
};
