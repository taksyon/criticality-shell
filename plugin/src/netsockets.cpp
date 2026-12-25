// plugin/src/netsockets.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "netsockets.h"

#include "fileutil.h"

#include <QHash>
#include <QPointer>
#include <QThreadPool>
#include <QVariantList>

#include <arpa/inet.h>
#include <cerrno>
#include <cstring>
#include <dirent.h>
#include <fcntl.h>
#include <linux/inet_diag.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <linux/sock_diag.h>
#include <linux/tcp.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <algorithm>
#include <cstddef>
#include <cstdio>
#include <cstdlib>
#include <iterator>
#include <vector>

namespace {

struct Sock {
    const char *proto;
    int state;
    QString lip, rip;
    int lport, rport;
    quint32 inode;
    qint64 bytes;
};

struct Owner {
    int pid;
    QString name;
};

// ss's names for the kernel's states (include/net/tcp_states.h)
QString stateName(int s)
{
    // (12 is TCP_NEW_SYN_RECV, a request socket, which ss also calls SYN-RECV;
    // 13 is TCP_BOUND_INACTIVE, bound but not listening, which ss calls UNCONN)
    static const char *const names[] = {"UNKNOWN",    "ESTAB",      "SYN-SENT", "SYN-RECV", "FIN-WAIT-1",
                                        "FIN-WAIT-2", "TIME-WAIT",  "UNCONN",   "CLOSE-WAIT", "LAST-ACK",
                                        "LISTEN",     "CLOSING",    "SYN-RECV", "UNCONN"};
    return QString::fromLatin1(s >= 0 && s < int(std::size(names)) ? names[s] : "UNKNOWN");
}

// An address as the JS parser left ss's text: no brackets, no scope, an
// IPv4-mapped one as plain IPv4. ss prints the IPv6 wildcard of a socket
// that takes IPv4 too as "*", and "[::]" for one that is IPv6 only.
QString addrText(int family, const __be32 *raw, bool v6only)
{
    char buf[INET6_ADDRSTRLEN] = {};
    if (family == AF_INET) {
        ::inet_ntop(AF_INET, raw, buf, sizeof buf);
        return QString::fromLatin1(buf);
    }
    in6_addr a;
    std::memcpy(&a, raw, sizeof a);
    if (IN6_IS_ADDR_UNSPECIFIED(&a))
        return v6only ? QStringLiteral("::") : QStringLiteral("*");
    if (IN6_IS_ADDR_V4MAPPED(&a))
        ::inet_ntop(AF_INET, &a.s6_addr[12], buf, sizeof buf);
    else
        ::inet_ntop(AF_INET6, &a, buf, sizeof buf);
    return QString::fromLatin1(buf);
}

QString errText(int err)
{
    return QString::fromLocal8Bit(std::strerror(err));
}

// One table of the kernel's (a family and a protocol), appended to `out`;
// "" when it was read whole, otherwise why not.
QString dump(int fd, quint32 seq, int family, int protocol, std::vector<Sock> &out)
{
    struct {
        nlmsghdr nh;
        inet_diag_req_v2 req;
    } msg{};
    msg.nh.nlmsg_len = sizeof msg;
    msg.nh.nlmsg_type = SOCK_DIAG_BY_FAMILY;
    msg.nh.nlmsg_flags = NLM_F_REQUEST | NLM_F_DUMP;
    msg.nh.nlmsg_seq = seq;
    msg.req.sdiag_family = quint8(family);
    msg.req.sdiag_protocol = quint8(protocol);
    // every state, as ss -a asks; tcp_info for TCP's byte counts
    msg.req.idiag_states = ~0u;
    if (protocol == IPPROTO_TCP)
        msg.req.idiag_ext = 1 << (INET_DIAG_INFO - 1);

    sockaddr_nl kernel{};
    kernel.nl_family = AF_NETLINK;
    if (::sendto(fd, &msg, sizeof msg, 0, reinterpret_cast<sockaddr *>(&kernel), sizeof kernel) < 0)
        return errText(errno);

    const char *proto = protocol == IPPROTO_TCP ? "tcp" : "udp";
    std::vector<char> buf(1 << 16);
    for (;;) {
        const ssize_t got = ::recv(fd, buf.data(), buf.size(), 0);
        if (got < 0) {
            if (errno == EINTR)
                continue;
            return errText(errno);
        }
        if (got == 0)
            return QStringLiteral("netlink closed");
        int left = int(got);
        for (auto *h = reinterpret_cast<nlmsghdr *>(buf.data()); NLMSG_OK(h, left); h = NLMSG_NEXT(h, left)) {
            if (h->nlmsg_seq != seq)
                continue;
            if (h->nlmsg_type == NLMSG_DONE) {
                // (a dump that failed part way says so here)
                if (h->nlmsg_len >= NLMSG_LENGTH(sizeof(int))) {
                    const int err = *static_cast<const int *>(NLMSG_DATA(h));
                    if (err < 0)
                        return errText(-err);
                }
                return {};
            }
            if (h->nlmsg_type == NLMSG_ERROR) {
                const auto *e = static_cast<const nlmsgerr *>(NLMSG_DATA(h));
                return h->nlmsg_len >= NLMSG_LENGTH(sizeof *e) ? errText(-e->error) : QStringLiteral("netlink error");
            }
            if (h->nlmsg_type != SOCK_DIAG_BY_FAMILY || h->nlmsg_len < NLMSG_LENGTH(sizeof(inet_diag_msg)))
                continue;
            const auto *m = static_cast<const inet_diag_msg *>(NLMSG_DATA(h));
            bool v6only = false;
            qint64 bytes = -1;
            int alen = int(h->nlmsg_len - NLMSG_LENGTH(sizeof *m));
            for (auto *a = reinterpret_cast<const rtattr *>(m + 1); RTA_OK(a, alen); a = RTA_NEXT(a, alen)) {
                const size_t len = RTA_PAYLOAD(a);
                if (a->rta_type == INET_DIAG_INFO && protocol == IPPROTO_TCP) {
                    // an older kernel's tcp_info is shorter: the counters
                    // only where it reaches them
                    tcp_info info{};
                    std::memcpy(&info, RTA_DATA(a), std::min(len, sizeof info));
                    if (len >= offsetof(tcp_info, tcpi_bytes_received) + sizeof info.tcpi_bytes_received)
                        bytes = qint64(info.tcpi_bytes_acked + info.tcpi_bytes_received);
                } else if (a->rta_type == INET_DIAG_SKV6ONLY && len >= 1) {
                    v6only = *static_cast<const quint8 *>(RTA_DATA(a)) != 0;
                }
            }
            out.push_back(Sock{proto,
                               m->idiag_state,
                               addrText(m->idiag_family, m->id.idiag_src, v6only),
                               addrText(m->idiag_family, m->id.idiag_dst, v6only),
                               ntohs(m->id.idiag_sport),
                               ntohs(m->id.idiag_dport),
                               m->idiag_inode,
                               bytes});
        }
    }
}

// The process behind each socket inode, from the fds of every process
// whose /proc/<pid>/fd we may read: the user's own. Where several hold one
// socket the last one met wins, as the first ss lists.
QHash<quint32, Owner> owners()
{
    QHash<quint32, Owner> out;
    DIR *proc = ::opendir("/proc");
    if (!proc)
        return out;
    while (const dirent *e = ::readdir(proc)) {
        char *end = nullptr;
        const long pid = std::strtol(e->d_name, &end, 10);
        if (pid <= 0 || *end)
            continue;
        char path[64];
        std::snprintf(path, sizeof path, "/proc/%ld/fd", pid);
        const int dfd = ::open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (dfd < 0)
            continue;
        DIR *fds = ::fdopendir(dfd);
        if (!fds) {
            ::close(dfd);
            continue;
        }
        QString name;
        bool named = false;
        while (const dirent *f = ::readdir(fds)) {
            if (f->d_name[0] == '.')
                continue;
            char link[64];
            const ssize_t n = ::readlinkat(dfd, f->d_name, link, sizeof link - 1);
            if (n < 9 || std::strncmp(link, "socket:[", 8) != 0)
                continue;
            link[n] = 0;
            const quint32 inode = quint32(std::strtoul(link + 8, nullptr, 10));
            if (!named) {
                // the kernel's comm, as ss shows it
                std::snprintf(path, sizeof path, "/proc/%ld/comm", pid);
                const int cfd = ::open(path, O_RDONLY | O_CLOEXEC);
                if (cfd >= 0) {
                    char comm[64];
                    const ssize_t c = ::read(cfd, comm, sizeof comm);
                    if (c > 0)
                        name = QString::fromUtf8(comm, c).trimmed();
                    ::close(cfd);
                }
                named = true;
            }
            out.insert(inode, Owner{int(pid), name});
        }
        ::closedir(fds);
    }
    ::closedir(proc);
    return out;
}

// /proc/net/dev: "  name: rx_bytes packets ... (8 receive fields) tx_bytes ..."
QVariantList devices()
{
    QVariantList out;
    FILE *f = std::fopen("/proc/net/dev", "re");
    if (!f)
        return out;
    char line[512];
    while (std::fgets(line, sizeof line, f)) {
        char *colon = std::strchr(line, ':');
        if (!colon)
            continue;
        *colon = 0;
        const QString name = QString::fromUtf8(line).trimmed();
        const QList<QByteArray> fields = QByteArray(colon + 1).simplified().split(' ');
        if (name.isEmpty() || fields.size() < 9)
            continue;
        out.append(QVariantMap{{QStringLiteral("name"), name},
                               {QStringLiteral("rx"), double(fields[0].toULongLong())},
                               {QStringLiteral("tx"), double(fields[8].toULongLong())}});
    }
    std::fclose(f);
    return out;
}

QVariantMap readAll()
{
    std::vector<Sock> socks;
    QStringList errors;
    const int fd = ::socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC, NETLINK_SOCK_DIAG);
    if (fd < 0) {
        errors << QStringLiteral("no socket diagnostics (%1)").arg(errText(errno));
    } else {
        // ss's order: TCP before UDP, IPv4 before IPv6
        static const struct {
            int protocol, family;
            const char *what;
        } tables[] = {{IPPROTO_TCP, AF_INET, "TCP"}, {IPPROTO_TCP, AF_INET6, "TCP6"}, {IPPROTO_UDP, AF_INET, "UDP"}, {IPPROTO_UDP, AF_INET6, "UDP6"}};
        quint32 seq = 0;
        for (const auto &t : tables) {
            const QString err = dump(fd, ++seq, t.family, t.protocol, socks);
            if (!err.isEmpty())
                errors << QStringLiteral("%1 unread (%2)").arg(QLatin1String(t.what), err);
        }
        ::close(fd);
    }

    const QHash<quint32, Owner> own = socks.empty() ? QHash<quint32, Owner>() : owners();
    QVariantList list;
    list.reserve(qsizetype(socks.size()));
    for (const Sock &s : socks) {
        const auto o = s.inode ? own.constFind(s.inode) : own.constEnd();
        const bool found = o != own.constEnd();
        list.append(QVariantMap{{QStringLiteral("proto"), QString::fromLatin1(s.proto)},
                                {QStringLiteral("state"), stateName(s.state)},
                                {QStringLiteral("lip"), s.lip},
                                {QStringLiteral("lport"), s.lport},
                                {QStringLiteral("rip"), s.rip},
                                {QStringLiteral("rport"), s.rport},
                                {QStringLiteral("inode"), double(s.inode)},
                                {QStringLiteral("name"), found ? o->name : QString()},
                                {QStringLiteral("pid"), found ? o->pid : 0},
                                {QStringLiteral("bytes"), double(s.bytes)}});
    }
    return QVariantMap{{QStringLiteral("socks"), list},
                       {QStringLiteral("dev"), devices()},
                       {QStringLiteral("shellPid"), int(::getpid())},
                       {QStringLiteral("error"), errors.join(QStringLiteral("; "))}};
}

} // namespace

NetSockets::NetSockets(QObject *parent)
    : QObject(parent)
{
}

void NetSockets::read()
{
    if (m_busy)
        return;
    m_busy = true;
    Q_EMIT busyChanged();
    QPointer<NetSockets> self(this);
    fileutil::pool()->start([self] {
        QVariantMap out = readAll();
        fileutil::post([self, out = std::move(out)] {
            if (!self)
                return;
            self->m_busy = false;
            self->m_result = out;
            Q_EMIT self->busyChanged();
            Q_EMIT self->done(self->m_result);
        });
    });
}
