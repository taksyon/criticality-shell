// plugin/src/filefacts.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "filefacts.h"

#include <QFile>
#include <QUrl>

#include <sys/stat.h>

FileFacts::FileFacts(QObject *parent)
    : QObject(parent)
{
}

namespace {

bool look(const QString &path, struct stat *st)
{
    const QString local = path.startsWith(QLatin1String("file:")) ? QUrl(path).toLocalFile() : path;
    return !local.isEmpty() && ::stat(QFile::encodeName(local).constData(), st) == 0;
}

} // namespace

qint64 FileFacts::plainSize(const QString &path)
{
    struct stat st;
    if (!look(path, &st) || !S_ISREG(st.st_mode))
        return -1;
    return qint64(st.st_size);
}

bool FileFacts::exists(const QString &path)
{
    struct stat st;
    return look(path, &st);
}
