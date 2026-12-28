// plugin/src/procmonitor.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// The busiest processes, for the fuel channel panel: what `top` shows,
// read from /proc on a timer, only while `running`.
//
//   channels  [{ pid, name, command, cpu, mem, own, state }], the `limit`
//             heaviest by `sortBy` ("cpu" or "mem"). `cpu` is in cores (1.0 is
//             one core flat out, as top's 100%), `mem` resident bytes, `own`
//             whether the process is this user's (so it can be signalled).
//   total     how many processes there are
//   everything  true for every process, unsorted, as the processes window
//             (services/Processes.qml) takes them: { pid, ppid, name, state,
//             cpu, mem, uid, own }, `cpu` in per cent of a core, the kernel's comm for the name and
//             no command line read. `limit` and `sortBy` are then not used.
//   watched   one process read by itself four times a second while
//             `running`, for a chart that moves smoothly: its one stat file,
//             so it costs next to nothing beside a read of them all. Each
//             reading comes as watchedRead(cpu, mem): `cpu` in per cent of a
//             core over the second gone by (the kernel counts in
//             hundredths of a second: a quarter of one alone would go up
//             and down in steps of four per cent), `mem` resident bytes.
//             None come for a process that is gone.
//
// A process's CPU is the change in its utime + stime between two samples,
// so the first sample after `running` goes true reads 0 for everything; a
// second one follows shortly after to fill the rates in.
class ProcessMonitor : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)
    Q_PROPERTY(int interval READ interval WRITE setInterval NOTIFY intervalChanged)
    Q_PROPERTY(int limit READ limit WRITE setLimit NOTIFY limitChanged)
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY sortByChanged)
    Q_PROPERTY(bool everything READ everything WRITE setEverything NOTIFY everythingChanged)
    Q_PROPERTY(QVariantList channels READ channels NOTIFY updated)
    Q_PROPERTY(int total READ total NOTIFY updated)
    Q_PROPERTY(qint64 watched READ watched WRITE setWatched NOTIFY watchedChanged)

public:
    explicit ProcessMonitor(QObject *parent = nullptr);

    bool running() const { return m_timer.isActive(); }
    void setRunning(bool running);
    int interval() const { return m_timer.interval(); }
    void setInterval(int ms);
    int limit() const { return m_limit; }
    void setLimit(int limit);
    QString sortBy() const { return m_sortBy; }
    void setSortBy(const QString &key);

    bool everything() const { return m_everything; }
    void setEverything(bool everything);

    QVariantList channels() const { return m_channels; }
    int total() const { return m_total; }

    qint64 watched() const { return m_watched; }
    void setWatched(qint64 pid);

    // sample now, without waiting for the timer
    Q_INVOKABLE void refresh();
    // SIGTERM (or SIGKILL with `force`) to one of the user's own processes.
    // False when it's gone, isn't the one last sampled under that pid, or
    // the signal was refused.
    Q_INVOKABLE bool signalProcess(qint64 pid, bool force);

Q_SIGNALS:
    void runningChanged();
    void intervalChanged();
    void limitChanged();
    void sortByChanged();
    void everythingChanged();
    void updated();
    void watchedChanged();
    void watchedRead(double cpu, double mem);

private:
    void watchAgain();
    void readWatched();

    struct Seen {
        quint64 ticks = 0;
        quint64 start = 0;
    };

    QTimer m_timer;
    QElapsedTimer m_clock;
    qint64 m_lastMs = -1;
    int m_limit = 8;
    bool m_everything = false;
    QString m_sortBy = QStringLiteral("cpu");
    QHash<qint64, Seen> m_seen;
    QVariantList m_channels;
    int m_total = 0;

    struct Reading {
        qint64 ms = 0;
        quint64 ticks = 0;
    };
    qint64 m_watched = -1;
    quint64 m_watchedStart = 0;
    QTimer m_watch;
    // the readings of the last second, oldest first
    QList<Reading> m_readings;
};
