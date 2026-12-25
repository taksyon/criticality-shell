// plugin/src/plainfile.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QByteArray>
#include <QString>

// Reading a file the editor was pointed at, on the GUI thread, without
// trusting what the file says it is. A device or a pipe reports size 0: a
// link to /dev/zero read with readAll() fills memory until the shell (the
// whole desktop) is killed, and a FIFO blocks the open itself for good. So
// only a regular file (links followed) is read, the open cannot wait on a
// pipe, and no more than the cap is taken whatever the size said (a file can
// grow between the look and the read).
namespace criticality {

enum class PlainRead {
    Ok,
    Missing,    // nothing there (or a dangling link)
    Special,    // a device, a pipe, a socket or a folder: never opened
    Large,      // more than maxBytes
    Unreadable, // no permission, or the read failed
};

// The whole of path, at most maxBytes of it (0 or less: no cap). Large when
// there is more (out then holds maxBytes + 1 bytes).
PlainRead readPlainFile(const QString &path, qint64 maxBytes, QByteArray *out);

// The first `bytes` of path (a sniff, a project file's head): Large never.
PlainRead readPlainHead(const QString &path, qint64 bytes, QByteArray *out);

// path (links followed) is a regular file, by stat alone: nothing is opened
bool isPlainFile(const QString &path);

} // namespace criticality
