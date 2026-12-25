// plugin/src/plainfile.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "plainfile.h"

#include <QFile>

#include <algorithm>
#include <cerrno>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

namespace criticality {

namespace {

PlainRead readUpTo(const QString &path, qint64 limit, QByteArray *out)
{
    out->clear();
    const QByteArray name = QFile::encodeName(path);
    if (name.isEmpty())
        return PlainRead::Missing;
    // (stat first: opening a device can do something by itself, a tape
    // rewinds, a tty becomes the controlling one)
    struct stat st {};
    if (::stat(name.constData(), &st) != 0)
        return errno == ENOENT || errno == ENOTDIR ? PlainRead::Missing : PlainRead::Unreadable;
    if (!S_ISREG(st.st_mode))
        return PlainRead::Special;
    // O_NONBLOCK: if it was swapped for a pipe since the stat, the open
    // returns at once and the fstat below turns it away
    const int fd = ::open(name.constData(), O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOCTTY);
    if (fd < 0)
        return errno == ENOENT ? PlainRead::Missing : PlainRead::Unreadable;
    if (::fstat(fd, &st) != 0 || !S_ISREG(st.st_mode)) {
        ::close(fd);
        return PlainRead::Special;
    }
    PlainRead result = PlainRead::Ok;
    char chunk[65536];
    while (limit < 0 || out->size() < limit) {
        qint64 want = sizeof chunk;
        if (limit >= 0)
            want = std::min<qint64>(want, limit - out->size());
        const ssize_t got = ::read(fd, chunk, size_t(want));
        if (got < 0) {
            if (errno == EINTR)
                continue;
            result = PlainRead::Unreadable;
            break;
        }
        if (got == 0)
            break;
        out->append(chunk, qsizetype(got));
    }
    ::close(fd);
    return result;
}

} // namespace

PlainRead readPlainFile(const QString &path, qint64 maxBytes, QByteArray *out)
{
    const PlainRead r = readUpTo(path, maxBytes > 0 ? maxBytes + 1 : -1, out);
    if (r == PlainRead::Ok && maxBytes > 0 && out->size() > maxBytes)
        return PlainRead::Large;
    if (r != PlainRead::Ok)
        out->clear();
    return r;
}

PlainRead readPlainHead(const QString &path, qint64 bytes, QByteArray *out)
{
    const PlainRead r = readUpTo(path, std::max<qint64>(0, bytes), out);
    if (r != PlainRead::Ok)
        out->clear();
    return r;
}

bool isPlainFile(const QString &path)
{
    struct stat st {};
    const QByteArray name = QFile::encodeName(path);
    return !name.isEmpty() && ::stat(name.constData(), &st) == 0 && S_ISREG(st.st_mode);
}

} // namespace criticality
