// SPDX-License-Identifier: GPL-3.0-only
#include "lockkeys.h"

#include <QDir>
#include <QFile>

namespace {
// sysfs can't be watched for changes, so poll; reading a few one-byte
// files this often costs nothing
constexpr int PollMs = 150;
// look for newly plugged-in keyboards every this many polls (~3 s)
constexpr int RescanEvery = 20;

QStringList brightnessFiles(const QString &path, const QString &suffix)
{
    QStringList files;
    const auto leds = QDir(path).entryList({QStringLiteral("*::") + suffix}, QDir::Dirs | QDir::System);
    for (const auto &led : leds)
        files << path + QLatin1Char('/') + led + QStringLiteral("/brightness");
    return files;
}

bool anyLit(const QStringList &files)
{
    for (const auto &name : files) {
        QFile file(name);
        if (file.open(QIODevice::ReadOnly) && file.readAll().trimmed() != "0")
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
    m_caps = brightnessFiles(m_path, QStringLiteral("capslock"));
    m_num = brightnessFiles(m_path, QStringLiteral("numlock"));
    m_sinceScan = 0;
    if (available() != wasAvailable)
        Q_EMIT changed();
}

void LockKeys::poll()
{
    if (++m_sinceScan >= RescanEvery)
        rescan();
    const bool caps = anyLit(m_caps);
    const bool num = anyLit(m_num);
    if (caps == m_capsOn && num == m_numOn)
        return;
    m_capsOn = caps;
    m_numOn = num;
    Q_EMIT changed();
}
