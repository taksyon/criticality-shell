// plugin/src/logger.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QtQml/qqmlregistration.h>

namespace criticality {

// The stop line, once: from here on the log says that this session was
// ended, whatever becomes of the rest of it. `sig`: the signal that ends it,
// 0 for none.
void logStop(int sig);
// an info line of the log's own
void logLine(const QString &text);

} // namespace criticality

// The shell's log: one file on disk, $XDG_STATE_HOME/criticality/shell.log
// (or $CRITICALITY_LOG; "off" for none), so it outlives a crash, a hard
// reboot and the tmpfs Quickshell and Hyprland keep their own logs in.
//
// It takes:
//  - the Qt messages the process prints (QML errors and binding loops,
//    console.*, Quickshell's own), from warnings up: their info and debug
//    are chatter (a line per IPC call, every D-Bus property change) unless
//    their category is in `debugCategories`. All of them still go on to
//    Quickshell's handler as before;
//  - what the shell's QML logs here: Logger.info("lock", "sealed");
//  - a start line with the kernel's boot id (as `journalctl --list-boots`
//    shows it) and, if the session before never logged its stop, a line
//    saying when it went quiet and whether the machine went down with it;
//    the stop is logged as it is asked for, before what is left to write is
//    written (LastCall), and how long that took after it;
//  - a heartbeat (load, free memory, the shell's size, how late the main
//    thread ran), and a watchdog thread that notes a main thread stuck for
//    `stallSeconds`, while it is stuck.
//
// Cheap when quiet: a line below `level` is dropped before it is formatted;
// lines are buffered and written once a second (warnings and errors at
// once); a line that comes again within the second (alone or taking turns
// with others) is counted and written once, with "(N more times)"; past 200
// lines a second the rest are counted, not written. The file rotates at
// `maxSizeKb`, keeping `keep` old ones (shell.log.1 is the newest).
class Logger : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // "debug", "info", "warn" or "error": the least that gets written
    Q_PROPERTY(QString level READ level WRITE setLevel NOTIFY settingsChanged)
    // categories written down to debug whatever `level` says; one covers
    // those under it ("qs.dbus" takes in "qs.dbus.properties")
    Q_PROPERTY(QStringList debugCategories READ debugCategories WRITE setDebugCategories NOTIFY settingsChanged)
    Q_PROPERTY(int maxSizeKb READ maxSizeKb WRITE setMaxSizeKb NOTIFY settingsChanged)
    Q_PROPERTY(int keep READ keep WRITE setKeep NOTIFY settingsChanged)
    // seconds between heartbeats; 0 none
    Q_PROPERTY(int heartbeat READ heartbeat WRITE setHeartbeat NOTIFY settingsChanged)
    // seconds the main thread may hang before the watchdog says so; 0 off
    Q_PROPERTY(int stallSeconds READ stallSeconds WRITE setStallSeconds NOTIFY settingsChanged)
    // false: nothing is written (the file is closed)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY settingsChanged)
    Q_PROPERTY(bool started READ started NOTIFY startedChanged)
    Q_PROPERTY(QString path READ path CONSTANT)
    // How the session before this one ended, known once `started`: "" (it
    // logged its stop, or the log holds none), "crashed" (it never did, and
    // the machine hasn't booted since: the shell was killed or crashed) or
    // "machine" (it never did, and this is a new boot: the power went, the
    // machine froze). `previousLast` is the last line it wrote, as
    // "yyyy-MM-dd hh:mm:ss.zzz".
    Q_PROPERTY(QString previousEnd READ previousEnd NOTIFY startedChanged)
    Q_PROPERTY(QString previousLast READ previousLast NOTIFY startedChanged)

public:
    explicit Logger(QObject *parent = nullptr);

    QString level() const;
    void setLevel(const QString &level);
    QStringList debugCategories() const;
    void setDebugCategories(const QStringList &categories);
    int maxSizeKb() const;
    void setMaxSizeKb(int kb);
    int keep() const;
    void setKeep(int keep);
    int heartbeat() const;
    void setHeartbeat(int seconds);
    int stallSeconds() const;
    void setStallSeconds(int seconds);
    bool enabled() const;
    void setEnabled(bool enabled);
    bool started() const;
    QString path() const;
    QString previousEnd() const;
    QString previousLast() const;

    // Open the file and write what came before (call once the settings are
    // in). A second call, after Quickshell reloads the config, only notes it.
    Q_INVOKABLE void start();

    Q_INVOKABLE void debug(const QString &category, const QString &message);
    Q_INVOKABLE void info(const QString &category, const QString &message);
    Q_INVOKABLE void warn(const QString &category, const QString &message);
    Q_INVOKABLE void error(const QString &category, const QString &message);
    // would a debug line in this category be written? Check before
    // building an expensive message.
    Q_INVOKABLE bool wants(const QString &category) const;
    // the last `lines` lines written (at most 500 are kept), oldest first
    Q_INVOKABLE QString tail(int lines) const;
    Q_INVOKABLE void flush();

Q_SIGNALS:
    void settingsChanged();
    void startedChanged();
};
