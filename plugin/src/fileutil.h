// plugin/src/fileutil.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QByteArray>
#include <QList>
#include <QString>

#include <functional>
#include <sys/types.h>

class QThreadPool;

// What the file manager's two halves (DirModel, FileOps) share: file names
// as bytes, and where the trash is.
//
// A file name is bytes, not text. One that is not UTF-8 would not survive
// a round trip through a QString, so the bad bytes are carried as lone low
// surrogates U+DC80..U+DCFF (Python's "surrogateescape"): fromBytes() makes
// them, toBytes() turns them back, and the path QML holds names the same
// file the kernel listed. shown() is the name for the screen, with U+FFFD
// in their place.
//
// The trash follows the freedesktop.org Trash specification 1.0: the home
// trash ($XDG_DATA_HOME/Trash) for what is on its filesystem, and
// $topdir/.Trash/$uid or $topdir/.Trash-$uid on other mounts.
namespace fileutil {

QString fromBytes(const QByteArray &bytes);
QByteArray toBytes(const QString &text);
QString shown(const QString &text);
bool isEscaped(const QString &text);
// Whether a search for a name finds this one: what was typed stands
// anywhere in the name as shown, in either case. `folded` is what was typed
// in lower case (once, for a whole folder of names). Every search for a
// name goes by it: a folder's, the folders' under it, the trimmers' lists.
bool nameHolds(const QString &name, const QString &folded);

// "/a/b/" -> "/a/b"; "" -> ""; "/" stays
QByteArray trimmed(QByteArray path);
QByteArray parentOf(const QByteArray &path);
QByteArray baseOf(const QByteArray &path);
// the path with every link in it followed; for a file that is not there
// (yet), its folder's with the name on it
QByteArray realOf(const QByteArray &path);
// strerror, lower case as the kernel words it
QString why(int err);

struct TrashDir
{
    // the directory holding files/ and info/
    QByteArray dir;
    // what a relative Path= in its info files is relative to; empty for
    // the home trash (absolute paths)
    QByteArray top;
};
QByteArray homeTrash();
// every trash that exists: home first, then the mounted volumes'
QList<TrashDir> trashDirs();
// the trash a path would go to, made if need be; err is set (and dir left
// empty) when the volume has none and none can be made
TrashDir trashFor(const QByteArray &path, int *err);
// the mount point a path is on
QByteArray mountOf(const QByteArray &path);

// percent-encoding of a trashinfo Path= value
QByteArray infoEncode(const QByteArray &path);
QByteArray infoDecode(const QByteArray &text);

struct TrashInfo
{
    bool ok = false;
    // absolute
    QByteArray original;
    // seconds since the epoch, 0 if not given
    qint64 deleted = 0;
};
// reads <trash>/info/<name>.trashinfo for <trash>/files/<name>
TrashInfo readInfo(const QByteArray &trashFile);
QByteArray infoFileFor(const QByteArray &trashFile);

// The worker threads listings, sizes and searches run on: their own pool,
// so a mount that has stopped answering holds up one of these and nothing
// else in the shell.
QThreadPool *pool();
// run fn on the GUI thread (not at all once the application is quitting)
void post(std::function<void()> fn);

} // namespace fileutil
