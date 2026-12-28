// plugin/src/fileutil.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "fileutil.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QFile>
#include <QSet>
#include <QThreadPool>

#include <algorithm>
#include <atomic>
#include <cerrno>
#include <climits>
#include <cstdlib>
#include <cstring>
#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

namespace fileutil {

QString fromBytes(const QByteArray &bytes)
{
    if (bytes.isValidUtf8())
        return QString::fromUtf8(bytes);
    // by hand: each well-formed sequence as it is, each other byte as a
    // lone low surrogate
    QString out;
    out.reserve(bytes.size());
    const auto *p = reinterpret_cast<const uchar *>(bytes.constData());
    const qsizetype n = bytes.size();
    qsizetype i = 0;
    while (i < n) {
        const uchar c = p[i];
        int len = c < 0x80 ? 1 : (c >> 5) == 0x6 ? 2 : (c >> 4) == 0xe ? 3 : (c >> 3) == 0x1e ? 4 : 0;
        if (len > 0 && i + len <= n && QByteArrayView(bytes.constData() + i, len).isValidUtf8()) {
            out += QString::fromUtf8(bytes.constData() + i, len);
            i += len;
        } else {
            out += QChar(char16_t(c < 0x80 ? c : 0xdc00 + c));
            i++;
        }
    }
    return out;
}

bool isEscaped(const QString &text)
{
    for (qsizetype i = 0; i < text.size(); i++) {
        const char16_t u = text[i].unicode();
        if (QChar::isHighSurrogate(u) && i + 1 < text.size() && text[i + 1].isLowSurrogate())
            i++;
        else if (u >= 0xdc80 && u <= 0xdcff)
            return true;
    }
    return false;
}

QByteArray toBytes(const QString &text)
{
    if (!isEscaped(text))
        return text.toUtf8();
    QByteArray out;
    out.reserve(text.size());
    for (qsizetype i = 0; i < text.size(); i++) {
        const char16_t u = text[i].unicode();
        if (QChar::isHighSurrogate(u) && i + 1 < text.size() && text[i + 1].isLowSurrogate()) {
            out += QStringView(text).mid(i, 2).toUtf8();
            i++;
        } else if (u >= 0xdc80 && u <= 0xdcff)
            out += char(u - 0xdc00);
        else
            out += QStringView(text).mid(i, 1).toUtf8();
    }
    return out;
}

QString shown(const QString &text)
{
    if (!isEscaped(text))
        return text;
    QString out = text;
    for (qsizetype i = 0; i < out.size(); i++) {
        const char16_t u = out[i].unicode();
        if (QChar::isHighSurrogate(u) && i + 1 < out.size() && out[i + 1].isLowSurrogate())
            i++;
        else if (u >= 0xdc80 && u <= 0xdcff)
            out[i] = QChar(char16_t(0xfffd));
    }
    return out;
}

bool nameHolds(const QString &name, const QString &folded)
{
    return shown(name).toLower().contains(folded);
}

QByteArray trimmed(QByteArray path)
{
    while (path.size() > 1 && path.endsWith('/'))
        path.chop(1);
    return path;
}

QByteArray parentOf(const QByteArray &path)
{
    const QByteArray p = trimmed(path);
    const qsizetype at = p.lastIndexOf('/');
    if (at < 0)
        return QByteArrayLiteral(".");
    return at == 0 ? QByteArrayLiteral("/") : p.left(at);
}

QByteArray baseOf(const QByteArray &path)
{
    const QByteArray p = trimmed(path);
    return p.mid(p.lastIndexOf('/') + 1);
}

QByteArray realOf(const QByteArray &path)
{
    char buf[PATH_MAX];
    if (::realpath(path.constData(), buf))
        return QByteArray(buf);
    if (!::realpath(parentOf(path).constData(), buf))
        return trimmed(path);
    const QByteArray dir(buf);
    return (dir == "/" ? dir : dir + '/') + baseOf(path);
}

QString why(int err)
{
    switch (err) {
    case EACCES:
    case EPERM:
        return QStringLiteral("permission denied");
    case ENOSPC:
        return QStringLiteral("no space left on the disk");
    case EDQUOT:
        return QStringLiteral("disk quota exceeded");
    case ENAMETOOLONG:
        return QStringLiteral("name too long");
    case ENOENT:
        return QStringLiteral("no longer there");
    case EEXIST:
        return QStringLiteral("the name is taken");
    case EROFS:
        return QStringLiteral("read-only file system");
    case ENOTEMPTY:
        return QStringLiteral("folder not empty");
    case EXDEV:
        return QStringLiteral("on another file system");
    case EIO:
        return QStringLiteral("input/output error");
    case ECANCELED:
        return QStringLiteral("cancelled");
    default:
        return QString::fromLocal8Bit(strerror(err)).toLower();
    }
}

QByteArray homeTrash()
{
    QByteArray data = qgetenv("XDG_DATA_HOME");
    if (data.isEmpty() || !data.startsWith('/'))
        data = qgetenv("HOME") + "/.local/share";
    return trimmed(data) + "/Trash";
}

// the mount points, longest first, from /proc/self/mountinfo (field 5,
// with \040-style escapes); pseudo filesystems left out
static QList<QByteArray> mounts()
{
    static const QSet<QByteArray> pseudo = {
        "proc", "sysfs", "devtmpfs", "devpts", "cgroup", "cgroup2", "securityfs", "debugfs", "tracefs",
        "bpf", "pstore", "efivarfs", "configfs", "fusectl", "mqueue", "hugetlbfs", "autofs",
        "binfmt_misc", "ramfs", "nsfs", "rpc_pipefs", "selinuxfs", "fuse.portal", "squashfs",
    };
    QList<QByteArray> out;
    QFile f(QStringLiteral("/proc/self/mountinfo"));
    if (!f.open(QIODevice::ReadOnly))
        return out;
    for (const QByteArray &line : f.readAll().split('\n')) {
        const QList<QByteArray> parts = line.split(' ');
        const qsizetype dash = parts.indexOf("-");
        if (parts.size() < 7 || dash < 0 || dash + 1 >= parts.size())
            continue;
        if (pseudo.contains(parts[dash + 1]))
            continue;
        QByteArray raw = parts[4], mp;
        for (qsizetype i = 0; i < raw.size(); i++) {
            if (raw[i] == '\\' && i + 3 < raw.size()) {
                bool ok = false;
                const int v = raw.mid(i + 1, 3).toInt(&ok, 8);
                if (ok) {
                    mp += char(v);
                    i += 3;
                    continue;
                }
            }
            mp += raw[i];
        }
        if (!out.contains(mp))
            out.append(mp);
    }
    std::sort(out.begin(), out.end(), [](const QByteArray &a, const QByteArray &b) { return a.size() > b.size(); });
    return out;
}

QByteArray mountOf(const QByteArray &path)
{
    // by device: up from the path while the parent is on the same one. The
    // mount table would be quicker but names bind mounts and subvolumes a
    // rename cannot cross.
    char real[PATH_MAX];
    QByteArray at = parentOf(path);
    if (realpath(at.constData(), real))
        at = real;
    struct stat st;
    if (stat(at.constData(), &st) != 0)
        return {};
    while (at != "/") {
        const QByteArray up = parentOf(at);
        struct stat pst;
        if (stat(up.constData(), &pst) != 0 || pst.st_dev != st.st_dev)
            break;
        at = up;
    }
    return at;
}

static bool isDir(const QByteArray &p)
{
    struct stat st;
    return lstat(p.constData(), &st) == 0 && S_ISDIR(st.st_mode);
}

QList<TrashDir> trashDirs()
{
    QList<TrashDir> out;
    const QByteArray home = homeTrash();
    if (isDir(home))
        out.append({home, {}});
    const QByteArray uid = QByteArray::number(qulonglong(getuid()));
    for (const QByteArray &mp : mounts()) {
        const QByteArray base = mp == "/" ? QByteArray() : mp;
        for (const QByteArray &dir : {base + "/.Trash/" + uid, base + "/.Trash-" + uid})
            if (dir != home && isDir(dir + "/files"))
                out.append({dir, mp});
    }
    return out;
}

static bool makeDirs(const QByteArray &dir)
{
    if (isDir(dir))
        return true;
    const QByteArray up = parentOf(dir);
    if (up != dir && !isDir(up) && !makeDirs(up))
        return false;
    return mkdir(dir.constData(), 0700) == 0 || errno == EEXIST;
}

TrashDir trashFor(const QByteArray &path, int *err)
{
    *err = 0;
    struct stat st, hst;
    if (lstat(path.constData(), &st) != 0) {
        *err = errno;
        return {};
    }
    const QByteArray home = homeTrash();
    // the home trash, when the file is on its filesystem
    QByteArray probe = home;
    while (stat(probe.constData(), &hst) != 0 && probe != "/")
        probe = parentOf(probe);
    struct stat pst;
    const bool parentOk = stat(parentOf(path).constData(), &pst) == 0;
    if (parentOk && pst.st_dev == hst.st_dev) {
        if (makeDirs(home + "/files") && makeDirs(home + "/info"))
            return {home, {}};
        *err = errno ? errno : EACCES;
        return {};
    }
    const QByteArray top = mountOf(path);
    if (top.isEmpty()) {
        *err = ENOENT;
        return {};
    }
    const QByteArray base = top == "/" ? QByteArray() : top;
    const QByteArray uid = QByteArray::number(qulonglong(getuid()));
    // $topdir/.Trash, if the administrator made one: a real directory with
    // the sticky bit
    struct stat ts;
    const QByteArray shared = base + "/.Trash";
    if (lstat(shared.constData(), &ts) == 0 && S_ISDIR(ts.st_mode) && (ts.st_mode & S_ISVTX)) {
        const QByteArray dir = shared + "/" + uid;
        if (makeDirs(dir + "/files") && makeDirs(dir + "/info"))
            return {dir, top};
    }
    const QByteArray own = base + "/.Trash-" + uid;
    if (makeDirs(own + "/files") && makeDirs(own + "/info"))
        return {own, top};
    *err = errno ? errno : EACCES;
    return {};
}

QByteArray infoEncode(const QByteArray &path)
{
    return path.toPercentEncoding("/");
}

QByteArray infoDecode(const QByteArray &text)
{
    return QByteArray::fromPercentEncoding(text);
}

QByteArray infoFileFor(const QByteArray &trashFile)
{
    // <trash>/files/<name> -> <trash>/info/<name>.trashinfo
    return parentOf(parentOf(trashFile)) + "/info/" + baseOf(trashFile) + ".trashinfo";
}

TrashInfo readInfo(const QByteArray &trashFile)
{
    TrashInfo out;
    const QByteArray trash = parentOf(parentOf(trashFile));
    const int fd = open(infoFileFor(trashFile).constData(), O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return out;
    QByteArray text;
    char buf[4096];
    ssize_t n;
    while ((n = read(fd, buf, sizeof buf)) > 0 && text.size() < 65536)
        text.append(buf, n);
    close(fd);
    for (const QByteArray &line : text.split('\n')) {
        if (line.startsWith("Path=")) {
            QByteArray p = infoDecode(line.mid(5).trimmed());
            if (!p.startsWith('/')) {
                // relative to the volume the trash is on: .Trash-uid's
                // parent, or .Trash/uid's grandparent
                QByteArray top = parentOf(trash);
                if (baseOf(top) == ".Trash")
                    top = parentOf(top);
                p = (top == "/" ? QByteArray() : top) + "/" + p;
            }
            out.original = p;
            out.ok = !p.isEmpty();
        } else if (line.startsWith("DeletionDate="))
            out.deleted = QDateTime::fromString(QString::fromLatin1(line.mid(13).trimmed()), Qt::ISODate).toSecsSinceEpoch();
    }
    return out;
}

static std::atomic<bool> s_quitting{false};

QThreadPool *pool()
{
    static QThreadPool *p = [] {
        auto *made = new QThreadPool(qApp);
        made->setMaxThreadCount(6);
        made->setExpiryTimeout(30000);
        // at exit: give the workers a moment, then let whatever is stuck
        // in a system call go with the process (it posts nothing after)
        QObject::connect(qApp, &QCoreApplication::aboutToQuit, qApp, [made] {
            s_quitting = true;
            made->clear();
            made->waitForDone(1500);
        });
        return made;
    }();
    return p;
}

void post(std::function<void()> fn)
{
    if (s_quitting || !qApp)
        return;
    QMetaObject::invokeMethod(qApp, std::move(fn), Qt::QueuedConnection);
}

} // namespace fileutil
