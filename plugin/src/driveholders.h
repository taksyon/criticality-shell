// plugin/src/driveholders.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// Who keeps a mounted drive busy, for services/DriveOut: every process with
// its working folder, its program, a library or an open file in one of the
// folders, read from /proc off the GUI's thread. Only this user's own
// processes can be looked into; another's (root's) are not in the list, and
// an unmount refused with nobody in it means one of those.
//
//   scan(folders)  answered by found(): [{ pid, start, name, path, how,
//                  idle, shell, own, ours, vital }], one entry a process
//     how    "writes" (a file open to be written), "reads" (a file open),
//            "runs" (its program or a library is there), "sits" (it only
//            has its working folder there)
//     path   the file or folder meant
//     idle   a shell at its prompt that only sits there: an interactive one
//            (no script, no -c) with its terminal to itself and no children
//     shell  a shell (it heeds a hangup, not SIGTERM)
//     own    this program itself (the shell, or an app of it)
//     ours   started by it: a terminal or a job of the shell's
//     vital  the session hangs on it: never to be signalled
//   signal(pid, start, sig)  only if it is still the process that was
//            listed (`start`, its start time) and this user's
//   unwritten()  bytes the system has yet to write out, to all its disks
//            together (the kernel tells an ordinary user no more)
class DriveHolders : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit DriveHolders(QObject *parent = nullptr);

    Q_INVOKABLE void scan(const QStringList &folders);
    Q_INVOKABLE bool signal(int pid, const QString &start, int sig) const;
    Q_INVOKABLE double unwritten() const;

Q_SIGNALS:
    void found(const QVariantList &holders);

private:
    int m_seq = 0;
};
