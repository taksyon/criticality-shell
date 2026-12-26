// plugin/src/appline.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "appline.h"

#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSocketNotifier>

#include <cerrno>
#include <chrono>
#include <csignal>
#include <fcntl.h>
#include <poll.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace {

// ---- in an app (kept for the process: the QML may be loaded again) ---------

constexpr int LineMs = 10000;
QVariantMap s_given;
bool s_begun = false;
// the core's pipe, and one SIGTERM writes to
int s_core = -1;
int s_term[2] = {-1, -1};
pid_t s_self = 0;

void onTerm(int)
{
    // a child between fork and exec still has this handler: its SIGTERM is
    // its own
    if (getpid() != s_self) {
        signal(SIGTERM, SIG_DFL);
        raise(SIGTERM);
        return;
    }
    const int was = errno;
    const char c = 't';
    [[maybe_unused]] const ssize_t n = write(s_term[1], &c, 1);
    errno = was;
}

// the program a process runs, by name (an update may have put a new build
// in place of the file since)
QString program(const QString &pid)
{
    QString exe = QFile::symLinkTarget(QStringLiteral("/proc/%1/exe").arg(pid));
    if (exe.endsWith(QLatin1String(" (deleted)")))
        exe.chop(10);
    return QFileInfo(exe).fileName();
}

// the first line on stdin, or nothing if it ends or takes too long
QByteArray firstLine()
{
    QByteArray line;
    QElapsedTimer since;
    since.start();
    for (;;) {
        const int left = LineMs - int(since.elapsed());
        pollfd p{STDIN_FILENO, POLLIN, 0};
        if (left <= 0)
            return {};
        const int r = poll(&p, 1, left);
        if (r < 0 && errno == EINTR)
            continue;
        char c;
        if (r <= 0 || read(STDIN_FILENO, &c, 1) != 1)
            return {};
        if (c == '\n')
            return line;
        line.append(c);
    }
}

// ---- in the core ------------------------------------------------------------

// a process's parent, 0 if it has gone or is only waiting to be reaped
pid_t parentOf(pid_t pid)
{
    QFile f(QStringLiteral("/proc/%1/stat").arg(pid));
    if (!f.open(QIODevice::ReadOnly))
        return 0;
    const QByteArray all = f.readAll();
    // (after the name, which may hold anything: state, then the parent)
    const QList<QByteArray> rest = all.mid(all.lastIndexOf(')') + 2).split(' ');
    return rest.size() < 2 || rest[0] == "Z" || rest[0] == "X" ? 0 : pid_t(rest[1].toInt());
}

// `... app NAME`, as the core starts one, or Quickshell on a root under
// apps/, as that ends up
bool isApp(pid_t pid)
{
    QFile f(QStringLiteral("/proc/%1/cmdline").arg(pid));
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QList<QByteArray> args = f.readAll().split('\0');
    for (qsizetype i = 0; i + 1 < args.size(); ++i) {
        const QByteArray &next = args[i + 1];
        if (args[i] == "app" && i > 0 && args[i - 1].contains("crit-shell") && !next.isEmpty())
            return true;
        if (args[i] == "-p" && next.left(next.lastIndexOf('/')).endsWith("/apps"))
            return true;
    }
    return false;
}

std::vector<pid_t> ownApps()
{
    std::vector<pid_t> out;
    const pid_t me = getpid();
    const QStringList all = QDir(QStringLiteral("/proc")).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &name : all) {
        const pid_t pid = pid_t(name.toInt());
        if (pid > 0 && parentOf(pid) == me && isApp(pid))
            out.push_back(pid);
    }
    return out;
}

bool s_looked = false;
std::vector<pid_t> s_left;
QElapsedTimer s_since;

void letAppsEnd()
{
    const std::vector<pid_t> apps = ownApps();
    for (const pid_t pid : apps)
        kill(pid, SIGTERM);
    QElapsedTimer since;
    since.start();
    for (const pid_t pid : apps)
        while (parentOf(pid) == getpid() && since.elapsed() < AppLine::GraceMs + 100)
            usleep(5000);
}

} // namespace

AppLine::AppLine(QObject *parent)
    : QObject(parent)
{
}

QVariantMap AppLine::begin()
{
    if (!s_begun) {
        s_begun = true;
        const pid_t parent = getppid();
        struct stat st;
        // the core is this same program, and its pipe is stdin: anything
        // else (a terminal's shell, a script) started this by hand
        if (fstat(STDIN_FILENO, &st) != 0 || !(S_ISFIFO(st.st_mode) || S_ISSOCK(st.st_mode))
            || program(QString::number(parent)) != program(QStringLiteral("self")))
            return s_given;
        const QVariantMap given = QJsonDocument::fromJson(firstLine()).object().toVariantMap();
        if (given.value(QStringLiteral("core")).toInt() != parent || pipe2(s_term, O_CLOEXEC | O_NONBLOCK) != 0) {
            // it went before it could say a word
            qCritical("the shell that started this has gone");
            _exit(1);
        }
        s_given = given;
        // off stdin, so that nothing started here has the pipe
        s_core = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 3);
        const int null = open("/dev/null", O_RDONLY | O_CLOEXEC);
        if (null >= 0) {
            dup2(null, STDIN_FILENO);
            ::close(null);
        }
        for (const int sig : {SIGSEGV, SIGABRT, SIGFPE, SIGILL, SIGBUS, SIGTRAP})
            signal(sig, SIG_DFL);
        s_self = getpid();
        struct sigaction sa {};
        sa.sa_handler = onTerm;
        sa.sa_flags = SA_RESTART;
        sigemptyset(&sa.sa_mask);
        sigaction(SIGTERM, &sa, nullptr);
        // its GUI thread may be held, or its end hang: it goes all the same
        std::thread([core = s_core, term = s_term[0]] {
            pollfd p[2] = {{core, POLLIN, 0}, {term, POLLIN, 0}};
            while (poll(p, 2, -1) < 0 && errno == EINTR) { }
            std::this_thread::sleep_for(std::chrono::milliseconds(GraceMs));
            _exit(1);
        }).detach();
    }
    if (s_core >= 0)
        for (const int fd : {s_core, s_term[0]}) {
            auto *n = new QSocketNotifier(fd, QSocketNotifier::Read, this);
            connect(n, &QSocketNotifier::activated, this, &AppLine::end);
        }
    return s_given;
}

void AppLine::end()
{
    // (both stay readable: nothing is read from them)
    const auto all = findChildren<QSocketNotifier *>();
    for (QSocketNotifier *n : all)
        n->setEnabled(false);
    if (m_ended)
        return;
    m_ended = true;
    Q_EMIT ended();
}

void AppLine::endAppsWith(QObject *root)
{
    if (root)
        connect(root, &QObject::destroyed, this, letAppsEnd);
}

bool AppLine::clear()
{
    if (!s_looked) {
        s_looked = true;
        s_left = ownApps();
        s_since.start();
        // (they know by the pipe, but for as long as the crashed one's core
        // dump holds it)
        for (const pid_t pid : s_left)
            kill(pid, SIGTERM);
    }
    // They are this process's children, and nobody else here knows of them
    std::erase_if(s_left, [](pid_t pid) { return waitpid(pid, nullptr, WNOHANG) != 0; });
    if (s_since.elapsed() > GraceMs + 1000)
        for (const pid_t pid : s_left)
            kill(pid, SIGKILL);
    return s_left.empty();
}
