// plugin/src/lockkeys.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "lockkeys.h"

#include <QDir>
#include <QFile>

#include <fcntl.h>
#include <unistd.h>
#include <utility>

namespace {
// sysfs can't be watched for changes, so poll. Each file is opened once and
// read again from its start (sysfs makes the value afresh for every read
// at 0), so a poll is two system calls a keyboard and nothing is opened,
// listed or allocated: this runs for as long as the shell does.
constexpr int PollMs = 250;
// look for newly plugged-in keyboards every this many polls (5 s)
constexpr int RescanEvery = 20;

QStringList brightnessFiles(const QString &path, const QString &suffix)
{
    QStringList files;
    const auto leds = QDir(path).entryList({QStringLiteral("*::") + suffix}, QDir::Dirs | QDir::System);
    for (const auto &led : leds)
        files << path + QLatin1Char('/') + led + QStringLiteral("/brightness");
    return files;
}

QList<int> opened(const QStringList &files)
{
    QList<int> fds;
    for (const auto &name : files) {
        const int fd = ::open(QFile::encodeName(name).constData(), O_RDONLY | O_CLOEXEC);
        if (fd >= 0)
            fds << fd;
    }
    return fds;
}

void closed(QList<int> &fds)
{
    for (const int fd : std::as_const(fds))
        ::close(fd);
    fds.clear();
}

// (a keyboard that has gone fails the read: not lit)
bool anyLit(const QList<int> &fds)
{
    for (const int fd : fds) {
        char value[8];
        const ssize_t n = ::pread(fd, value, sizeof value, 0);
        if (n > 0 && value[0] != '0')
            return true;
    }
    return false;
}
} // namespace

LockKeys::LockKeys(QObject *parent)
    : QObject(parent)
{
    rescan();
    poll();
    connect(&m_timer, &QTimer::timeout, this, &LockKeys::poll);
    m_timer.start(PollMs);
}

void LockKeys::setRunning(bool running)
{
    if (running == m_timer.isActive())
        return;
    if (running) {
        rescan();
        poll();
        m_timer.start(PollMs);
    } else {
        m_timer.stop();
    }
    Q_EMIT runningChanged();
}

LockKeys::~LockKeys()
{
    closed(m_capsFds);
    closed(m_numFds);
}

void LockKeys::setLedsPath(const QString &path)
{
    if (path == m_path)
        return;
    m_path = path;
    Q_EMIT ledsPathChanged();
    rescan();
    poll();
}

void LockKeys::rescan()
{
    const bool wasAvailable = available();
    const QStringList caps = brightnessFiles(m_path, QStringLiteral("capslock"));
    const QStringList num = brightnessFiles(m_path, QStringLiteral("numlock"));
    m_sinceScan = 0;
    // the same keyboards as before: the files stay open
    if (caps == m_caps && num == m_num)
        return;
    m_caps = caps;
    m_num = num;
    closed(m_capsFds);
    closed(m_numFds);
    m_capsFds = opened(m_caps);
    m_numFds = opened(m_num);
    if (available() != wasAvailable)
        Q_EMIT changed();
}

void LockKeys::poll()
{
    if (++m_sinceScan >= RescanEvery)
        rescan();
    const bool caps = anyLit(m_capsFds);
    const bool num = anyLit(m_numFds);
    if (caps == m_capsOn && num == m_numOn)
        return;
    m_capsOn = caps;
    m_numOn = num;
    Q_EMIT changed();
}
