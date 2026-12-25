// plugin/src/netsockets.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Every TCP and UDP socket on the machine and the bytes through each
// interface, for the effluent monitor (services/NetMon.qml): what
// `ss -tuanpi` and /proc/net/dev say, read off the GUI thread.
//
//   read()    starts one read; does nothing while one is still going
//   busy      a read is going
//   result    the last read, also handed over by `done(result)`:
//     socks     [{ proto, state, lip, lport, rip, rport, inode, name, pid,
//               bytes }] in ss's words: proto "tcp" or "udp", state "ESTAB",
//               "LISTEN", "UNCONN", "SYN-SENT", "TIME-WAIT" and the rest,
//               addresses as ss prints them less brackets and scope (an
//               IPv4-mapped address as plain IPv4, the IPv6 wildcard of a
//               socket that also takes IPv4 as "*"), port 0 for none.
//               `bytes` is tcp_info's bytes_acked + bytes_received, -1 for
//               UDP and for a socket that gives none (TIME-WAIT).
//     dev       [{ name, rx, tx }] every interface's byte counters, lo too
//     shellPid  this process: the shell itself
//     error     "" or why a table could not be read (that table is left
//               out; the rest is read all the same)
//
// The sockets come from the kernel's sock_diag netlink, which needs no
// privilege, as ss reads them. A socket's process is found through
// /proc/<pid>/fd, which is open for the user's own processes only: anyone
// else's sockets keep name "" and pid 0. There is no fallback to ss or to
// /proc/net/tcp: a kernel without sock_diag gets the error on the pane.
class NetSockets : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QVariantMap result READ result NOTIFY done)

public:
    explicit NetSockets(QObject *parent = nullptr);

    bool busy() const { return m_busy; }
    QVariantMap result() const { return m_result; }

    Q_INVOKABLE void read();

Q_SIGNALS:
    void busyChanged();
    void done(const QVariantMap &result);

private:
    bool m_busy = false;
    QVariantMap m_result;
};
