// plugin/src/driveholders.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "driveholders.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QPointer>
#include <QSet>
#include <QThreadPool>
#include <QVariantMap>

#include <csignal>
#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

// (named: several sources are compiled as one, and others have a slurp too)
namespace holding {
namespace {

struct Proc
{
    QByteArray comm;
    char state = '?';
    int ppid = 0;
    int pgrp = 0;
    int tty = 0;
    int tpgid = 0;
    QByteArray start;
    bool ok = false;
};

QByteArray slurp(const QString &path, qint64 max)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.read(max) : QByteArray();
}

// "pid (comm) state ppid pgrp session tty_nr tpgid ... starttime ...": the
// comm may hold spaces and brackets, so counted from the last ')'
Proc readProc(int pid)
{
    Proc p;
    const QByteArray raw = slurp(QStringLiteral("/proc/%1/stat").arg(pid), 4096);
    const qsizetype open = raw.indexOf('(');
    const qsizetype close = raw.lastIndexOf(')');
    if (open < 0 || close < open)
        return p;
    const QList<QByteArray> f = raw.mid(close + 2).split(' ');
    if (f.size() < 20)
        return p;
    p.comm = raw.mid(open + 1, close - open - 1);
    p.state = f[0].isEmpty() ? '?' : f[0][0];
    p.ppid = f[1].toInt();
    p.pgrp = f[2].toInt();
    p.tty = f[4].toInt();
    p.tpgid = f[5].toInt();
    p.start = f[19];
    p.ok = true;
    return p;
}

// a link of /proc's as it reads: the target is not looked at (it may be on
// a share that no longer answers)
QByteArray link(const QByteArray &path)
{
    QByteArray buf(4096, Qt::Uninitialized);
    const ssize_t n = ::readlink(path.constData(), buf.data(), size_t(buf.size()));
    if (n <= 0)
        return {};
    buf.truncate(n);
    return buf;
}

// a folder's entries that are numbers (QDir would stat what each fd's link
// leads to)
QList<QByteArray> numbersIn(const QByteArray &folder)
{
    QList<QByteArray> out;
    DIR *dir = ::opendir(folder.constData());
    if (!dir)
        return out;
    while (const dirent *e = ::readdir(dir)) {
        if (e->d_name[0] >= '0' && e->d_name[0] <= '9')
            out << QByteArray(e->d_name);
    }
    ::closedir(dir);
    return out;
}

bool within(const QByteArray &path, const QList<QByteArray> &folders)
{
    for (const QByteArray &f : folders) {
        if (path.startsWith(f) && (path.size() == f.size() || path[f.size()] == '/' || path.mid(f.size()) == " (deleted)"))
            return true;
    }
    return false;
}

QString shown(QByteArray path)
{
    if (path.endsWith(" (deleted)"))
        path.chop(10);
    return QFile::decodeName(path);
}

// Nix's wrappers: ".vlc-wrapped"
QString unwrapped(QString name)
{
    if (name.startsWith(u'.')) {
        const qsizetype at = name.indexOf(QLatin1String("-wrapped"));
        if (at > 1)
            name = name.mid(1, at - 1);
    }
    return name;
}

const QSet<QString> &shells()
{
    static const QSet<QString> names{QStringLiteral("bash"), QStringLiteral("zsh"), QStringLiteral("fish"),
                                     QStringLiteral("sh"), QStringLiteral("dash"), QStringLiteral("ksh"),
                                     QStringLiteral("mksh"), QStringLiteral("tcsh"), QStringLiteral("nu")};
    return names;
}

// ended, these take the desktop or its services along
bool isVital(const QString &name)
{
    static const QSet<QString> names{QStringLiteral("systemd"), QStringLiteral("(sd-pam)"), QStringLiteral("Hyprland"),
                                     QStringLiteral("Xwayland"), QStringLiteral("uwsm"), QStringLiteral("dbus-daemon"),
                                     QStringLiteral("dbus-broker"), QStringLiteral("dbus-broker-launch"),
                                     QStringLiteral("pipewire"), QStringLiteral("wireplumber")};
    return names.contains(name) || name.startsWith(QLatin1String("sddm")) || name.startsWith(QLatin1String("xdg-desktop-portal"));
}

QVariantList look(const QList<QByteArray> &folders)
{
    const uid_t me = ::getuid();
    const int self = int(::getpid());
    const QByteArray selfExe = link("/proc/self/exe");

    QHash<int, Proc> all;
    const QList<QByteArray> names = numbersIn("/proc");
    for (const QByteArray &n : names) {
        const int pid = n.toInt();
        const Proc p = readProc(pid);
        if (p.ok)
            all.insert(pid, p);
    }
    QSet<int> parents;
    for (const Proc &p : std::as_const(all)) {
        // (a prompt's git helper lives as long as its shell, and says
        // nothing of whether that is in use)
        if (!p.comm.startsWith("gitstatusd"))
            parents.insert(p.ppid);
    }

    QVariantList out;
    for (auto it = all.cbegin(); it != all.cend(); ++it) {
        const int pid = it.key();
        const Proc &p = it.value();
        const QByteArray base = "/proc/" + QByteArray::number(pid);
        struct stat st {};
        if (p.state == 'Z' || ::stat(base.constData(), &st) != 0 || st.st_uid != me)
            continue;

        // the strongest hold it has: writing, reading, running, sitting
        QString how;
        QByteArray path;
        const QList<QByteArray> open = numbersIn(base + "/fd");
        for (const QByteArray &n : open) {
            const QByteArray to = link(base + "/fd/" + n);
            if (!within(to, folders))
                continue;
            int flags = 0;
            const QList<QByteArray> info = slurp(QString::fromLatin1(base + "/fdinfo/" + n), 1024).split('\n');
            for (const QByteArray &line : info) {
                if (line.startsWith("flags:"))
                    flags = line.mid(6).trimmed().toInt(nullptr, 8);
            }
            if ((flags & O_ACCMODE) != O_RDONLY) {
                how = QStringLiteral("writes");
                path = to;
                break;
            }
            if (how.isEmpty()) {
                how = QStringLiteral("reads");
                path = to;
            }
        }
        const QByteArray exe = link(base + "/exe");
        if (how.isEmpty() && within(exe, folders)) {
            how = QStringLiteral("runs");
            path = exe;
        }
        if (how.isEmpty()) {
            const QList<QByteArray> maps = slurp(QString::fromLatin1(base + "/maps"), 16 << 20).split('\n');
            for (const QByteArray &line : maps) {
                const qsizetype at = line.indexOf('/');
                if (at > 0 && within(line.mid(at), folders)) {
                    how = QStringLiteral("runs");
                    path = line.mid(at);
                    break;
                }
            }
        }
        if (how.isEmpty()) {
            for (const char *what : {"/cwd", "/root"}) {
                const QByteArray to = link(base + what);
                if (within(to, folders)) {
                    how = QStringLiteral("sits");
                    path = to;
                    break;
                }
            }
        }
        if (how.isEmpty())
            continue;

        const QList<QByteArray> argv = slurp(QString::fromLatin1(base + "/cmdline"), 65536).split('\0');
        QString name = unwrapped(QString::fromLocal8Bit(exe.mid(exe.lastIndexOf('/') + 1)));
        if (name.endsWith(QLatin1String(" (deleted)")))
            name.chop(10);
        if (name.isEmpty())
            name = unwrapped(QString::fromLocal8Bit(p.comm));
        const bool shell = shells().contains(name);
        // interactive: nothing but switches that say so (a script, a -c or
        // an option with a value to it is not taken for one)
        bool plain = shell;
        for (qsizetype i = 1; i < argv.size(); ++i) {
            static const QSet<QByteArray> fine{"", "-i", "-l", "-il", "-li", "--login", "--interactive", "--posix"};
            plain = plain && fine.contains(argv[i]);
        }
        const bool idle = plain && how == QLatin1String("sits") && p.tty != 0 && p.tpgid == p.pgrp && p.state == 'S'
            && !parents.contains(pid);
        // a script goes by its own name, not its interpreter's
        if (!plain && argv.size() > 1 && !argv[1].isEmpty() && !argv[1].startsWith('-')
            && (shell || name.startsWith(QLatin1String("python")) || name == QLatin1String("node")
                || name.startsWith(QLatin1String("perl")) || name.startsWith(QLatin1String("ruby"))))
            name = QFileInfo(QString::fromLocal8Bit(argv[1])).fileName();
        // coreutils is one program with many names: Nix's cp is a script of
        // it, "coreutils --coreutils-prog-shebang=cp /run/.../cp ..."
        if (name == QLatin1String("coreutils") || name == QLatin1String("busybox")) {
            const QByteArray first = argv.value(1);
            const bool named = first.startsWith("--coreutils-prog");
            const QByteArray as = named ? first.mid(first.indexOf('=') + 1) : argv.value(0);
            name = QString::fromLocal8Bit(as.mid(as.lastIndexOf('/') + 1));
        }

        bool ours = false;
        for (int up = pid, n = 0; up > 1 && n < 64; ++n) {
            up = all.value(up).ppid;
            ours = ours || up == self;
        }
        out.append(QVariantMap{
            {QStringLiteral("pid"), pid},
            {QStringLiteral("start"), QString::fromLatin1(p.start)},
            {QStringLiteral("name"), name},
            {QStringLiteral("path"), shown(path)},
            {QStringLiteral("how"), how},
            {QStringLiteral("idle"), idle},
            {QStringLiteral("shell"), shell && plain},
            {QStringLiteral("own"), pid == self || (!exe.isEmpty() && exe == selfExe)},
            {QStringLiteral("ours"), ours},
            {QStringLiteral("vital"), isVital(name)},
        });
    }
    return out;
}

} // namespace
} // namespace holding

DriveHolders::DriveHolders(QObject *parent) : QObject(parent) {}

void DriveHolders::scan(const QStringList &folders)
{
    QList<QByteArray> at;
    for (const QString &f : folders) {
        const QByteArray path = QFile::encodeName(QDir::cleanPath(f));
        // ("/" would be everything)
        if (path.size() > 1 && path.startsWith('/'))
            at << path;
    }
    const int seq = ++m_seq;
    QPointer<DriveHolders> self(this);
    QThreadPool::globalInstance()->start([self, seq, at] {
        const QVariantList holders = at.isEmpty() ? QVariantList() : holding::look(at);
        QMetaObject::invokeMethod(qApp, [self, seq, holders] {
            if (self && seq == self->m_seq)
                Q_EMIT self->found(holders);
        });
    });
}

bool DriveHolders::signal(int pid, const QString &start, int sig) const
{
    if (pid <= 1 || pid == int(::getpid()) || (sig != SIGHUP && sig != SIGTERM && sig != SIGKILL))
        return false;
    const holding::Proc p = holding::readProc(pid);
    if (!p.ok || QString::fromLatin1(p.start) != start)
        return false;
    return ::kill(pid, sig) == 0;
}

double DriveHolders::unwritten() const
{
    double kib = 0;
    const QList<QByteArray> lines = holding::slurp(QStringLiteral("/proc/meminfo"), 16384).split('\n');
    for (const QByteArray &line : lines) {
        if (line.startsWith("Dirty:") || line.startsWith("Writeback:"))
            kib += line.mid(line.indexOf(':') + 1).trimmed().split(' ').value(0).toDouble();
    }
    return kib * 1024;
}
