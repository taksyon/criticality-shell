// plugin/src/fileops.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "fileops.h"

#include "fileutil.h"
#include "codefiles.h"

#include <QDateTime>
#include <QElapsedTimer>
#include <QMimeDatabase>
#include <QPointer>
#include <QProcess>
#include <QRandomGenerator>
#include <QStandardPaths>
#include <QThreadPool>

#include <atomic>
#include <cerrno>
#include <climits>
#include <condition_variable>
#include <cstdlib>
#include <deque>
#include <dirent.h>
#include <fcntl.h>
#include <grp.h>
#include <mutex>
#include <pwd.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <thread>
#include <unistd.h>

#ifndef RENAME_NOREPLACE
#define RENAME_NOREPLACE (1 << 0)
#endif
#ifndef RENAME_EXCHANGE
#define RENAME_EXCHANGE (1 << 1)
#endif

using namespace fileutil;

struct FileOps::Job
{
    int id = 0;
    // copy | move | trash | restore | purge | empty | remove | mkdir | touch
    // | rename | chmod | extract | compress | unmove | unmake
    QString kind;
    QString words;
    QList<QByteArray> paths;
    // where to; for rename the new path; for unmove one per path
    QByteArray dest;
    QList<QByteArray> dests;
    int mode = 0;
};

// What the worker thread and the FileOps object share. The thread holds
// its own reference and is never joined: FileOps going (a shell reload)
// sets `stop`, cancels what runs and lets the thread put its part files
// away and end by itself, however long a dying disk takes over it.
struct FileOps::Core
{
    std::mutex m;
    std::condition_variable cv;
    std::deque<Job> queue;
    bool stop = false;
    // the job running (0: none), guarded by m
    int running = 0;
    QString runningKind, runningWords;
    QByteArray current;
    bool waiting = false;
    bool answered = false;
    QString choice;
    bool all = false;
    std::atomic<bool> cancel{false};
    std::atomic<qint64> itemsDone{0}, itemsTotal{0}, bytesDone{0}, bytesTotal{0};
    // only read on the GUI thread
    QPointer<FileOps> owner;
};

namespace {

int renameNoReplace(const QByteArray &from, const QByteArray &to)
{
    if (syscall(SYS_renameat2, AT_FDCWD, from.constData(), AT_FDCWD, to.constData(), RENAME_NOREPLACE) == 0)
        return 0;
    if (errno != EINVAL && errno != ENOSYS)
        return -1;
    // a filesystem without the flag (FAT, some FUSE): look, then rename
    struct stat st;
    if (lstat(to.constData(), &st) == 0) {
        errno = EEXIST;
        return -1;
    }
    return ::rename(from.constData(), to.constData());
}

QByteArray real(const QByteArray &p)
{
    char buf[PATH_MAX];
    return realpath(p.constData(), buf) ? QByteArray(buf) : trimmed(p);
}

// "name.tar.gz" -> ("name", ".tar.gz"); ".bashrc" -> (".bashrc", "")
void splitName(const QByteArray &name, QByteArray &stem, QByteArray &ext)
{
    qsizetype dot = name.lastIndexOf('.');
    if (dot <= 0) {
        stem = name;
        ext.clear();
        return;
    }
    const qsizetype before = name.lastIndexOf('.', dot - 1);
    if (before > 0 && name.mid(before, dot - before) == ".tar")
        dot = before;
    stem = name.left(dot);
    ext = name.mid(dot);
}

// a name not taken in dir: "name (2).ext", "name (3).ext"...
QByteArray freeName(const QByteArray &dir, const QByteArray &name)
{
    struct stat st;
    if (lstat((dir + "/" + name).constData(), &st) != 0)
        return name;
    QByteArray stem, ext;
    splitName(name, stem, ext);
    for (int k = 2; k < 100000; k++) {
        const QByteArray next = stem + " (" + QByteArray::number(k) + ")" + ext;
        if (lstat((dir + "/" + next).constData(), &st) != 0)
            return next;
    }
    return name;
}

// the hidden name an item is written under until it is whole: this shell's
// pid and a random token make it one no file of the user's has, and it is
// checked free, so whatever is under it later is ours to throw away.
// `ending` is kept on the end (an archive tool wants its own).
QByteArray partName(const QByteArray &target, const QByteArray &ending = {})
{
    const QByteArray base = baseOf(target);
    const QByteArray dir = parentOf(target);
    struct stat st;
    for (;;) {
        const QByteArray tag = ".crit-part-" + QByteArray::number(qulonglong(getpid())) + "-" + QByteArray::number(QRandomGenerator::global()->generate(), 16);
        const QByteArray name = (base.size() <= 200 ? "." + base + tag : tag) + ending;
        if (lstat((dir + "/" + name).constData(), &st) != 0)
            return dir + "/" + name;
    }
}

struct Runner
{
    FileOps::Core &c;
    FileOps::Job &job;
    QVariantList fails;
    QVariantMap result;
    // answers given "for the rest": files over files, folders over folders
    QString policyFile, policyDir, policyMixed;
    // top-level items that went: where from, where to
    QList<QPair<QByteArray, QByteArray>> went;
    bool replaced = false;

    // the part being written and the name it is for: a failure inside the
    // part is reported under the name, the one the user knows
    QByteArray curPart, curTarget;

    bool cancelled() const { return c.cancel.load(); }
    void fail(QByteArray path, const QString &error)
    {
        if (!curPart.isEmpty() && (path == curPart || path.startsWith(curPart + "/")))
            path = curTarget + path.mid(curPart.size());
        if (fails.size() < 500)
            fails.append(QVariantMap{{QStringLiteral("path"), fromBytes(path)}, {QStringLiteral("error"), error}});
        else
            result[QStringLiteral("moreFailures")] = result.value(QStringLiteral("moreFailures")).toInt() + 1;
    }
    void fail(const QByteArray &path, int err) { fail(path, why(err)); }
    void at(const QByteArray &path)
    {
        std::lock_guard<std::mutex> lock(c.m);
        c.current = path;
    }

    // ---- counting ----------------------------------------------------------
    void count(const QByteArray &path)
    {
        struct stat st;
        if (cancelled() || lstat(path.constData(), &st) != 0)
            return;
        c.itemsTotal++;
        if (S_ISREG(st.st_mode))
            c.bytesTotal += st.st_size;
        if (!S_ISDIR(st.st_mode))
            return;
        DIR *d = opendir(path.constData());
        if (!d)
            return;
        QList<QByteArray> kids;
        while (struct dirent *de = readdir(d)) {
            const char *n = de->d_name;
            if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0)))
                continue;
            kids.append(n);
        }
        closedir(d);
        for (const QByteArray &k : std::as_const(kids))
            count(path + "/" + k);
    }

    // ---- removing ------------------------------------------------------------
    // true when nothing is left of it
    bool removeTree(const QByteArray &path, bool counted = false)
    {
        struct stat st;
        if (lstat(path.constData(), &st) != 0) {
            if (errno == ENOENT)
                return true;
            fail(path, errno);
            return false;
        }
        if (!S_ISDIR(st.st_mode)) {
            if (unlink(path.constData()) != 0) {
                fail(path, errno);
                return false;
            }
            if (counted)
                c.itemsDone++;
            return true;
        }
        DIR *d = opendir(path.constData());
        if (!d) {
            // an empty folder that cannot be read can still be removed
            if (rmdir(path.constData()) == 0)
                return true;
            fail(path, EACCES);
            return false;
        }
        QList<QByteArray> kids;
        while (struct dirent *de = readdir(d)) {
            const char *n = de->d_name;
            if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0)))
                continue;
            kids.append(n);
        }
        closedir(d);
        bool ok = true;
        for (const QByteArray &k : std::as_const(kids)) {
            if (cancelled())
                return false;
            if (counted)
                at(path + "/" + k);
            ok = removeTree(path + "/" + k, counted) && ok;
        }
        if (!ok)
            return false;
        if (rmdir(path.constData()) != 0) {
            fail(path, errno);
            return false;
        }
        if (counted)
            c.itemsDone++;
        return true;
    }
    // a part put away without a word: it is ours
    void drop(const QByteArray &part)
    {
        const QVariantList keep = fails;
        const bool was = c.cancel.exchange(false);
        removeTree(part);
        c.cancel = was;
        fails = keep;
    }

    // ---- copying ---------------------------------------------------------
    void stamp(int fd, const struct stat &st)
    {
        const struct timespec times[2] = {st.st_atim, st.st_mtim};
        futimens(fd, times);
        // the owner, where we may (root, or our own group): not an error
        if (fchown(fd, st.st_uid, st.st_gid) != 0)
            if (fchown(fd, uid_t(-1), st.st_gid) != 0) {
            }
        fchmod(fd, st.st_mode & 07777);
    }
    bool copyFile(const QByteArray &src, const struct stat &st, const QByteArray &out)
    {
        const int in = open(src.constData(), O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
        if (in < 0) {
            fail(src, errno);
            return false;
        }
        const int to = open(out.constData(), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
        if (to < 0) {
            fail(out, errno);
            close(in);
            return false;
        }
        bool ok = true;
        int err = 0;
        static const size_t piece = 1 << 20;
        QByteArray buf;
        bool plain = false;
        for (;;) {
            if (cancelled()) {
                ok = false;
                break;
            }
            ssize_t n = plain ? -1 : copy_file_range(in, nullptr, to, nullptr, piece, 0);
            if (n < 0) {
                // not on this pair of filesystems: read and write
                if (!plain && errno != EXDEV && errno != EINVAL && errno != ENOSYS && errno != EOPNOTSUPP && errno != EBADF) {
                    err = errno;
                    ok = false;
                    break;
                }
                plain = true;
                if (buf.isEmpty())
                    buf.resize(piece);
                n = read(in, buf.data(), piece);
                if (n < 0) {
                    if (errno == EINTR)
                        continue;
                    err = errno;
                    ok = false;
                    break;
                }
                ssize_t off = 0;
                while (off < n) {
                    const ssize_t w = write(to, buf.constData() + off, n - off);
                    if (w < 0) {
                        if (errno == EINTR)
                            continue;
                        err = errno;
                        ok = false;
                        break;
                    }
                    off += w;
                }
                if (!ok)
                    break;
            }
            if (n == 0)
                break;
            c.bytesDone += n;
        }
        if (ok)
            stamp(to, st);
        close(in);
        // a full disk can show only as the file is closed
        if (close(to) != 0 && ok) {
            err = errno;
            ok = false;
        }
        if (!ok) {
            unlink(out.constData());
            if (err != 0)
                fail(src, err);
            return false;
        }
        return true;
    }
    // makes `out` (which must not be there) a copy of src, links as links;
    // false when anything in it did not come across
    bool copyInto(const QByteArray &src, const QByteArray &out)
    {
        struct stat st;
        if (lstat(src.constData(), &st) != 0) {
            fail(src, errno);
            return false;
        }
        at(src);
        if (S_ISREG(st.st_mode)) {
            const bool ok = copyFile(src, st, out);
            if (ok)
                c.itemsDone++;
            return ok;
        }
        if (S_ISLNK(st.st_mode)) {
            char buf[PATH_MAX];
            const ssize_t n = readlink(src.constData(), buf, sizeof buf - 1);
            if (n < 0) {
                fail(src, errno);
                return false;
            }
            buf[n] = 0;
            if (symlink(buf, out.constData()) != 0) {
                fail(out, errno);
                return false;
            }
            c.itemsDone++;
            return true;
        }
        if (S_ISFIFO(st.st_mode)) {
            if (mkfifo(out.constData(), st.st_mode & 07777) != 0) {
                fail(out, errno);
                return false;
            }
            c.itemsDone++;
            return true;
        }
        if (!S_ISDIR(st.st_mode)) {
            fail(src, QStringLiteral("a socket or device: not copied"));
            return false;
        }
        if (::mkdir(out.constData(), 0700) != 0) {
            fail(out, errno);
            return false;
        }
        DIR *d = opendir(src.constData());
        if (!d) {
            fail(src, errno);
            return false;
        }
        QList<QByteArray> kids;
        while (struct dirent *de = readdir(d)) {
            const char *n = de->d_name;
            if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0)))
                continue;
            kids.append(n);
        }
        closedir(d);
        bool ok = true;
        for (const QByteArray &k : std::as_const(kids)) {
            if (cancelled())
                return false;
            ok = copyInto(src + "/" + k, out + "/" + k) && ok;
        }
        const int fd = open(out.constData(), O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (fd >= 0) {
            stamp(fd, st);
            close(fd);
        }
        c.itemsDone++;
        return ok;
    }
    // src to target by way of a part beside it. `over`: target is there and
    // is to be replaced. True when all of src is at target.
    bool copyWhole(const QByteArray &src, const QByteArray &target, bool over)
    {
        const QByteArray part = partName(target);
        struct stat st;
        const bool isDir = lstat(src.constData(), &st) == 0 && S_ISDIR(st.st_mode);
        curPart = part;
        curTarget = target;
        const bool ok = copyInto(src, part);
        curPart.clear();
        curTarget.clear();
        // a file that failed, or anything cancelled: nothing is kept. A
        // folder with something missing inside is kept and said so.
        if (cancelled() || (!ok && !isDir)) {
            drop(part);
            return false;
        }
        struct stat pst;
        if (lstat(part.constData(), &pst) != 0)
            return false;
        if (!over) {
            if (renameNoReplace(part, target) != 0) {
                fail(target, errno);
                drop(part);
                return false;
            }
            return ok;
        }
        // a folder that did not all come across never replaces the one there:
        // that could hold the only good copy of what is missing. It is kept
        // beside it under a free name and the old one stays as it was.
        if (!ok) {
            const QByteArray dir = parentOf(target);
            const QByteArray kept = dir + "/" + freeName(dir, baseOf(target));
            if (renameNoReplace(part, kept) != 0) {
                fail(target, errno);
                drop(part);
            } else
                fail(target, QStringLiteral("not replaced: what came across is in \"%1\"").arg(fromBytes(baseOf(kept))));
            return false;
        }
        // over a file: one rename. Over a folder: swap, then the old one goes.
        struct stat tst;
        if (lstat(target.constData(), &tst) == 0 && S_ISDIR(tst.st_mode)) {
            if (syscall(SYS_renameat2, AT_FDCWD, part.constData(), AT_FDCWD, target.constData(), RENAME_EXCHANGE) != 0) {
                fail(target, errno);
                drop(part);
                return false;
            }
            drop(part);
        } else if (::rename(part.constData(), target.constData()) != 0) {
            fail(target, errno);
            drop(part);
            return false;
        }
        replaced = true;
        return ok;
    }

    // ---- asking ----------------------------------------------------------
    QString ask(const QByteArray &src, const QByteArray &dst, const struct stat &sst, const struct stat &dstst)
    {
        const bool sd = S_ISDIR(sst.st_mode), dd = S_ISDIR(dstst.st_mode);
        QString &policy = sd && dd ? policyDir : !sd && !dd ? policyFile : policyMixed;
        if (!policy.isEmpty())
            return policy;
        QVariantMap q{
            {QStringLiteral("id"), job.id},
            {QStringLiteral("kind"), job.kind},
            {QStringLiteral("name"), shown(fromBytes(baseOf(dst)))},
            {QStringLiteral("src"), shown(fromBytes(src))},
            {QStringLiteral("dst"), shown(fromBytes(dst))},
            {QStringLiteral("srcSize"), double(sst.st_size)},
            {QStringLiteral("dstSize"), double(dstst.st_size)},
            {QStringLiteral("srcTime"), QDateTime::fromSecsSinceEpoch(sst.st_mtime)},
            {QStringLiteral("dstTime"), QDateTime::fromSecsSinceEpoch(dstst.st_mtime)},
            {QStringLiteral("srcDir"), sd},
            {QStringLiteral("dstDir"), dd},
            {QStringLiteral("canReplace"), sd == dd},
            {QStringLiteral("canMerge"), sd && dd},
        };
        std::unique_lock<std::mutex> lock(c.m);
        c.waiting = true;
        c.answered = false;
        QPointer<FileOps> owner = c.owner;
        lock.unlock();
        // (the FileOps object sets `question` and says so)
        struct Asker
        {
            static void send(QPointer<FileOps> o, QVariantMap q)
            {
                post([o, q] {
                    if (o)
                        QMetaObject::invokeMethod(o, "questionArrived", Qt::DirectConnection, Q_ARG(QVariantMap, q));
                });
            }
        };
        Asker::send(owner, q);
        lock.lock();
        c.cv.wait(lock, [&] { return c.answered || c.stop || c.cancel.load(); });
        c.waiting = false;
        if (!c.answered)
            return QStringLiteral("cancel");
        QString choice = c.choice;
        if ((choice == QLatin1String("merge") && !(sd && dd)) || (choice == QLatin1String("replace") && sd != dd))
            choice = QStringLiteral("skip");
        if (c.all && choice != QLatin1String("cancel"))
            policy = choice;
        return choice;
    }

    // ---- placing: one item into a folder, by copy or by move --------------
    bool place(const QByteArray &src, const QByteArray &destDir, const QByteArray &name, bool move, bool top)
    {
        if (cancelled())
            return false;
        struct stat sst;
        if (lstat(src.constData(), &sst) != 0) {
            fail(src, errno);
            return false;
        }
        at(src);
        const QByteArray rdest = real(destDir);
        const QByteArray rsrc = real(parentOf(src)) + "/" + baseOf(src);
        if (S_ISDIR(sst.st_mode) && (rdest == rsrc || rdest.startsWith(rsrc + "/"))) {
            fail(src, QStringLiteral("a folder cannot go inside itself"));
            return false;
        }
        QByteArray target = destDir + "/" + name;
        bool over = false;
        if (real(parentOf(src)) == rdest && baseOf(src) == name) {
            // where it already is: a move has nothing to do, a copy is kept
            // beside it
            if (move)
                return true;
            target = destDir + "/" + freeName(destDir, name);
        } else {
            struct stat dstst;
            if (lstat(target.constData(), &dstst) == 0) {
                const QString choice = ask(src, target, sst, dstst);
                if (choice == QLatin1String("cancel")) {
                    c.cancel = true;
                    return false;
                }
                if (choice == QLatin1String("skip")) {
                    result[QStringLiteral("skipped")] = result.value(QStringLiteral("skipped")).toInt() + 1;
                    return false;
                }
                if (choice == QLatin1String("both"))
                    target = destDir + "/" + freeName(destDir, name);
                else if (choice == QLatin1String("merge")) {
                    const bool ok = merge(src, target, move);
                    if (ok && top)
                        went.append({src, target});
                    replaced = true;
                    return ok;
                } else
                    over = true;
            }
        }
        bool ok = false;
        if (move) {
            int r = over ? -1 : renameNoReplace(src, target);
            int err = errno;
            if (over) {
                struct stat tst;
                if (lstat(target.constData(), &tst) == 0 && S_ISDIR(tst.st_mode)) {
                    // folder over folder: swap them, then the old one goes
                    r = int(syscall(SYS_renameat2, AT_FDCWD, src.constData(), AT_FDCWD, target.constData(), RENAME_EXCHANGE));
                    err = errno;
                    if (r == 0)
                        removeTree(src);
                } else {
                    r = ::rename(src.constData(), target.constData());
                    err = errno;
                }
                if (r == 0)
                    replaced = true;
            }
            if (r == 0) {
                ok = true;
                c.itemsDone++;
            } else if (err == EXDEV) {
                // another filesystem: copy, then take the original away,
                // and only if all of it came across
                count(src);
                c.itemsTotal--;
                ok = copyWhole(src, target, over) && removeTree(src);
            } else
                fail(src, err);
        } else
            ok = copyWhole(src, target, over);
        if (ok && top)
            went.append({src, target});
        return ok;
    }
    bool merge(const QByteArray &srcDir, const QByteArray &dstDir, bool move)
    {
        DIR *d = opendir(srcDir.constData());
        if (!d) {
            fail(srcDir, errno);
            return false;
        }
        QList<QByteArray> kids;
        while (struct dirent *de = readdir(d)) {
            const char *n = de->d_name;
            if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0)))
                continue;
            kids.append(n);
        }
        closedir(d);
        bool ok = true;
        for (const QByteArray &k : std::as_const(kids)) {
            if (cancelled())
                return false;
            ok = place(srcDir + "/" + k, dstDir, k, move, false) && ok;
        }
        c.itemsDone++;
        // moved: the folder itself goes once it is empty
        if (move && ok)
            rmdir(srcDir.constData());
        return ok;
    }

    // ---- the trash ---------------------------------------------------------
    bool toTrash(const QByteArray &path)
    {
        at(path);
        int err = 0;
        const TrashDir t = trashFor(path, &err);
        if (t.dir.isEmpty()) {
            if (err == ENOENT)
                fail(path, err);
            else {
                fail(path, QStringLiteral("this volume has no trash"));
                QStringList none = result.value(QStringLiteral("noTrash")).toStringList();
                none.append(fromBytes(path));
                result[QStringLiteral("noTrash")] = none;
            }
            return false;
        }
        QByteArray name = baseOf(path);
        if (name.size() > 220)
            name.truncate(220);
        QByteArray stem, ext;
        splitName(name, stem, ext);
        QByteArray nm, info;
        int fd = -1;
        for (int k = 1; k < 100000; k++) {
            nm = k == 1 ? name : stem + "." + QByteArray::number(k) + ext;
            info = t.dir + "/info/" + nm + ".trashinfo";
            struct stat st;
            if (lstat((t.dir + "/files/" + nm).constData(), &st) == 0)
                continue;
            fd = open(info.constData(), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
            if (fd >= 0 || errno != EEXIST)
                break;
        }
        if (fd < 0) {
            fail(path, errno);
            return false;
        }
        const QByteArray abs = real(parentOf(path)) + "/" + baseOf(path);
        QByteArray rel = abs;
        if (!t.top.isEmpty()) {
            const QByteArray top = t.top == "/" ? QByteArray("/") : t.top + "/";
            if (abs.startsWith(top))
                rel = abs.mid(top.size());
        }
        const QByteArray text = "[Trash Info]\nPath=" + infoEncode(rel) + "\nDeletionDate="
            + QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss")).toLatin1() + "\n";
        const bool wrote = write(fd, text.constData(), text.size()) == text.size();
        close(fd);
        const QByteArray file = t.dir + "/files/" + nm;
        bool ok = wrote;
        if (ok && ::rename(path.constData(), file.constData()) != 0) {
            if (errno == EXDEV) {
                // a subvolume or bind mount the rename cannot cross
                ok = copyInto(path, file);
                if (ok)
                    ok = removeTree(path);
                else
                    drop(file);
            } else {
                fail(path, errno);
                ok = false;
            }
        } else if (!wrote)
            fail(path, errno ? errno : EIO);
        if (!ok) {
            unlink(info.constData());
            return false;
        }
        c.itemsDone++;
        went.append({path, file});
        return true;
    }
    bool fromTrash(const QByteArray &file)
    {
        at(file);
        const TrashInfo info = readInfo(file);
        if (!info.ok) {
            fail(file, QStringLiteral("the trash has no record of where it was"));
            return false;
        }
        const QByteArray dir = parentOf(info.original);
        // the folder it was in may be gone too
        QList<QByteArray> make;
        QByteArray up = dir;
        struct stat st;
        while (up != "/" && lstat(up.constData(), &st) != 0) {
            make.prepend(up);
            up = parentOf(up);
        }
        for (const QByteArray &m : std::as_const(make))
            if (::mkdir(m.constData(), 0777) != 0 && errno != EEXIST) {
                fail(m, errno);
                return false;
            }
        const bool ok = place(file, dir, baseOf(info.original), true, false);
        if (ok && lstat(file.constData(), &st) != 0) {
            unlink(infoFileFor(file).constData());
            went.append({file, info.original});
        }
        return ok;
    }

    // ---- archives ---------------------------------------------------------
    bool tool(const QString &program, const QStringList &args, const QByteArray &cwd)
    {
        QProcess p;
        p.setProgram(program);
        p.setArguments(args);
        if (!cwd.isEmpty())
            p.setWorkingDirectory(QString::fromLocal8Bit(cwd));
        p.setProcessChannelMode(QProcess::MergedChannels);
        p.start();
        if (!p.waitForStarted(5000)) {
            fail(job.paths.value(0), program + QStringLiteral(": could not be started"));
            return false;
        }
        QByteArray said;
        while (!p.waitForFinished(150)) {
            said += p.readAll();
            if (said.size() > 8192)
                said = said.right(4096);
            if (cancelled()) {
                p.kill();
                p.waitForFinished(2000);
                return false;
            }
            if (p.state() == QProcess::NotRunning)
                break;
        }
        said += p.readAll();
        if (p.exitStatus() != QProcess::NormalExit || p.exitCode() != 0) {
            const QList<QByteArray> lines = said.trimmed().split('\n');
            fail(job.paths.value(0), lines.isEmpty() || lines.last().isEmpty() ? program + QStringLiteral(" failed") : QString::fromLocal8Bit(lines.last()));
            return false;
        }
        return true;
    }
    static QString have(const char *name) { return QStandardPaths::findExecutable(QString::fromLatin1(name)); }
    void extract()
    {
        const QByteArray archive = job.paths.value(0);
        at(archive);
        QByteArray stem, ext;
        splitName(baseOf(archive), stem, ext);
        const QByteArray part = partName(job.dest + "/" + stem);
        if (::mkdir(part.constData(), 0700) != 0) {
            fail(job.dest, errno);
            return;
        }
        const QString file = QString::fromLocal8Bit(archive), into = QString::fromLocal8Bit(part);
        const QByteArray low = baseOf(archive).toLower();
        bool ok = false;
        if (!have("bsdtar").isEmpty())
            ok = tool(have("bsdtar"), {QStringLiteral("-xf"), file, QStringLiteral("-C"), into}, {});
        else if ((low.endsWith(".zip") || low.endsWith(".jar")) && !have("unzip").isEmpty())
            ok = tool(have("unzip"), {QStringLiteral("-q"), QStringLiteral("-o"), file, QStringLiteral("-d"), into}, {});
        else if ((low.endsWith(".7z") || low.endsWith(".rar")) && !have("7z").isEmpty())
            ok = tool(have("7z"), {QStringLiteral("x"), QStringLiteral("-y"), QStringLiteral("-o") + into, file}, {});
        else if (!have("tar").isEmpty())
            ok = tool(have("tar"), {QStringLiteral("-xf"), file, QStringLiteral("-C"), into}, {});
        else
            fail(archive, QStringLiteral("no tool on PATH can open it"));
        if (!ok) {
            drop(part);
            return;
        }
        // one thing inside: that thing; more: a folder named after the
        // archive
        QList<QByteArray> kids;
        if (DIR *d = opendir(part.constData())) {
            while (struct dirent *de = readdir(d)) {
                const char *n = de->d_name;
                if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0)))
                    continue;
                kids.append(n);
            }
            closedir(d);
        }
        chmod(part.constData(), 0755);
        if (kids.size() == 1) {
            const QByteArray to = job.dest + "/" + freeName(job.dest, kids[0]);
            if (renameNoReplace(part + "/" + kids[0], to) != 0)
                fail(to, errno);
            else
                went.append({archive, to});
            drop(part);
        } else {
            const QByteArray to = job.dest + "/" + freeName(job.dest, stem);
            if (renameNoReplace(part, to) != 0) {
                fail(to, errno);
                drop(part);
            } else
                went.append({archive, to});
        }
        c.itemsDone++;
    }
    void compress()
    {
        const QByteArray out = job.dest;
        const QByteArray dir = parentOf(job.paths.value(0));
        const bool zip = out.toLower().endsWith(".zip");
        // the part keeps the ending: zip wants its own
        const QByteArray part = partName(out, zip ? ".zip" : ".tar.zst");
        // bsdtar reads a name starting with "@" as an archive to copy in,
        // even after "--": such a name goes as "./@name"
        QStringList names;
        for (const QByteArray &p : std::as_const(job.paths))
            names.append(QString::fromLocal8Bit(baseOf(p).startsWith('@') ? "./" + baseOf(p) : baseOf(p)));
        const QString file = QString::fromLocal8Bit(part);
        bool ok = false;
        if (!have("bsdtar").isEmpty()) {
            QStringList args{QStringLiteral("-cf"), file};
            if (zip)
                args << QStringLiteral("--format") << QStringLiteral("zip");
            else
                args << QStringLiteral("--zstd");
            args << QStringLiteral("-C") << QString::fromLocal8Bit(dir) << QStringLiteral("--");
            ok = tool(have("bsdtar"), args + names, {});
        } else if (zip && !have("zip").isEmpty())
            ok = tool(have("zip"), QStringList{QStringLiteral("-r"), QStringLiteral("-q"), file, QStringLiteral("--")} + names, dir);
        else if (!zip && !have("tar").isEmpty())
            ok = tool(have("tar"), QStringList{QStringLiteral("--zstd"), QStringLiteral("-cf"), file, QStringLiteral("-C"), QString::fromLocal8Bit(dir), QStringLiteral("--")} + names, {});
        else
            fail(out, QStringLiteral("no tool on PATH can make it"));
        if (ok && renameNoReplace(part, out) != 0) {
            fail(out, errno);
            ok = false;
        }
        if (!ok)
            unlink(part.constData());
        else {
            went.append({dir, out});
            c.itemsDone++;
        }
    }

    // ---- a job ---------------------------------------------------------------
    void run()
    {
        const QString &k = job.kind;
        const QList<QByteArray> &ps = job.paths;
        if (k == QLatin1String("copy")) {
            for (const QByteArray &p : ps)
                count(p);
            for (const QByteArray &p : ps)
                place(p, job.dest, baseOf(p), false, true);
        } else if (k == QLatin1String("move")) {
            c.itemsTotal = ps.size();
            for (const QByteArray &p : ps)
                place(p, job.dest, baseOf(p), true, true);
        } else if (k == QLatin1String("unmove")) {
            c.itemsTotal = ps.size();
            for (int i = 0; i < ps.size() && i < job.dests.size(); i++)
                place(ps[i], parentOf(job.dests[i]), baseOf(job.dests[i]), true, true);
        } else if (k == QLatin1String("trash")) {
            c.itemsTotal = ps.size();
            for (const QByteArray &p : ps) {
                if (cancelled())
                    break;
                toTrash(p);
            }
        } else if (k == QLatin1String("restore")) {
            c.itemsTotal = ps.size();
            for (const QByteArray &p : ps) {
                if (cancelled())
                    break;
                fromTrash(p);
            }
        } else if (k == QLatin1String("remove") || k == QLatin1String("purge")) {
            for (const QByteArray &p : ps)
                count(p);
            for (const QByteArray &p : ps) {
                if (cancelled())
                    break;
                at(p);
                if (removeTree(p, true) && k == QLatin1String("purge"))
                    unlink(infoFileFor(p).constData());
            }
        } else if (k == QLatin1String("empty")) {
            for (const TrashDir &t : trashDirs()) {
                if (!job.dest.isEmpty() && t.dir != job.dest)
                    continue;
                for (const char *sub : {"/files", "/info"}) {
                    const QByteArray dir = t.dir + sub;
                    QList<QByteArray> kids;
                    if (DIR *d = opendir(dir.constData())) {
                        while (struct dirent *de = readdir(d)) {
                            const char *n = de->d_name;
                            if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0)))
                                continue;
                            kids.append(n);
                        }
                        closedir(d);
                    }
                    c.itemsTotal += kids.size();
                    for (const QByteArray &kid : std::as_const(kids)) {
                        if (cancelled())
                            return;
                        at(dir + "/" + kid);
                        removeTree(dir + "/" + kid);
                        c.itemsDone++;
                    }
                }
            }
        } else if (k == QLatin1String("mkdir")) {
            c.itemsTotal = 1;
            if (::mkdir(job.dest.constData(), 0777) != 0)
                fail(job.dest, errno);
            else {
                c.itemsDone++;
                went.append({QByteArray(), job.dest});
            }
        } else if (k == QLatin1String("touch")) {
            c.itemsTotal = 1;
            const int fd = open(job.dest.constData(), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0666);
            if (fd < 0)
                fail(job.dest, errno);
            else {
                close(fd);
                c.itemsDone++;
                went.append({QByteArray(), job.dest});
            }
        } else if (k == QLatin1String("unmake")) {
            // a new folder or file taken back, if nothing has been put in it
            struct stat st;
            for (const QByteArray &p : ps) {
                if (lstat(p.constData(), &st) != 0)
                    continue;
                if (S_ISDIR(st.st_mode) ? rmdir(p.constData()) != 0 : (st.st_size != 0 || unlink(p.constData()) != 0))
                    fail(p, S_ISDIR(st.st_mode) ? QStringLiteral("no longer empty: left alone") : QStringLiteral("written to since: left alone"));
            }
        } else if (k == QLatin1String("rename")) {
            c.itemsTotal = 1;
            const QByteArray from = ps.value(0);
            struct stat a, b;
            // the same file under a name that differs only by case (a
            // case-blind filesystem): a plain rename. Two hard links to one
            // file are not that: rename() between them does nothing and
            // says it worked, so they go the careful way and are refused.
            const bool same = lstat(from.constData(), &a) == 0 && lstat(job.dest.constData(), &b) == 0 && a.st_ino == b.st_ino && a.st_dev == b.st_dev
                && (S_ISDIR(a.st_mode) || a.st_nlink == 1) && parentOf(from) == parentOf(job.dest) && fromBytes(baseOf(from)).toCaseFolded() == fromBytes(baseOf(job.dest)).toCaseFolded();
            if ((same ? ::rename(from.constData(), job.dest.constData()) : renameNoReplace(from, job.dest)) != 0)
                fail(from, errno);
            else {
                c.itemsDone++;
                went.append({from, job.dest});
            }
        } else if (k == QLatin1String("chmod")) {
            c.itemsTotal = ps.size();
            for (const QByteArray &p : ps) {
                if (fchmodat(AT_FDCWD, p.constData(), mode_t(job.mode) & 07777, 0) != 0)
                    fail(p, errno);
                else
                    c.itemsDone++;
            }
        } else if (k == QLatin1String("extract")) {
            c.itemsTotal = 1;
            extract();
        } else if (k == QLatin1String("compress")) {
            c.itemsTotal = 1;
            compress();
        }
    }
};

QStringList strings(const QList<QByteArray> &l)
{
    QStringList out;
    for (const QByteArray &b : l)
        out.append(fromBytes(b));
    return out;
}
QList<QByteArray> bytes(const QStringList &l)
{
    QList<QByteArray> out;
    for (const QString &s : l)
        out.append(trimmed(toBytes(s)));
    return out;
}

void work(std::shared_ptr<FileOps::Core> core)
{
    FileOps::Core &c = *core;
    for (;;) {
        FileOps::Job job;
        {
            std::unique_lock<std::mutex> lock(c.m);
            c.running = 0;
            c.cv.wait(lock, [&] { return c.stop || !c.queue.empty(); });
            if (c.stop)
                return;
            job = c.queue.front();
            c.queue.pop_front();
            c.running = job.id;
            c.runningKind = job.kind;
            c.runningWords = job.words;
            c.current.clear();
            c.cancel = false;
            c.itemsDone = c.itemsTotal = c.bytesDone = c.bytesTotal = 0;
        }
        Runner r{c, job, {}, {}, {}, {}, {}, {}, false, {}, {}};
        r.run();
        const bool cancelled = c.cancel.load();
        const int code = cancelled ? 130 : r.fails.isEmpty() ? 0 : 1;

        // the job as the coreutils would have had it, for the editor
        QStringList cmd;
        const QString &k = job.kind;
        if (k == QLatin1String("rename"))
            cmd = {QStringLiteral("mv"), QStringLiteral("-T"), QStringLiteral("--"), fromBytes(job.paths.value(0)), fromBytes(job.dest)};
        else if (k == QLatin1String("move"))
            cmd = QStringList{QStringLiteral("mv"), QStringLiteral("-t"), fromBytes(job.dest), QStringLiteral("--")} + strings(job.paths);
        else if (k == QLatin1String("unmove") && job.paths.size() == 1)
            cmd = {QStringLiteral("mv"), QStringLiteral("-T"), QStringLiteral("--"), fromBytes(job.paths[0]), fromBytes(job.dests.value(0))};
        else if (k == QLatin1String("unmove"))
            cmd = QStringList{QStringLiteral("mv"), QStringLiteral("-t"), fromBytes(parentOf(job.dests.value(0))), QStringLiteral("--")} + strings(job.paths);
        else
            cmd = QStringList{k} + strings(job.paths);

        // what would take it back
        QVariantMap undo;
        QStringList from, to;
        for (const auto &w : std::as_const(r.went)) {
            from.append(fromBytes(w.first));
            to.append(fromBytes(w.second));
        }
        const int n = int(r.went.size());
        const QString many = n == 1 ? shown(fromBytes(baseOf(r.went[0].second))) : QString::number(n) + QStringLiteral(" items");
        if (n > 0 && !r.replaced) {
            if (k == QLatin1String("rename"))
                undo = {{QStringLiteral("kind"), QStringLiteral("unmove")}, {QStringLiteral("paths"), to}, {QStringLiteral("dests"), from},
                    {QStringLiteral("words"), QStringLiteral("Undo rename of ") + shown(fromBytes(baseOf(r.went[0].first)))}};
            else if (k == QLatin1String("move"))
                undo = {{QStringLiteral("kind"), QStringLiteral("unmove")}, {QStringLiteral("paths"), to}, {QStringLiteral("dests"), from},
                    {QStringLiteral("words"), QStringLiteral("Undo move of ") + many}};
            else if (k == QLatin1String("trash"))
                undo = {{QStringLiteral("kind"), QStringLiteral("restore")}, {QStringLiteral("paths"), to},
                    {QStringLiteral("words"), QStringLiteral("Undo trash of ") + (n == 1 ? shown(fromBytes(baseOf(r.went[0].first))) : many)}};
            else if (k == QLatin1String("mkdir") || k == QLatin1String("touch"))
                undo = {{QStringLiteral("kind"), QStringLiteral("unmake")}, {QStringLiteral("paths"), to},
                    {QStringLiteral("words"), QStringLiteral("Undo new ") + (k == QLatin1String("mkdir") ? QStringLiteral("folder ") : QStringLiteral("file ")) + many}};
        }
        QVariantMap result = r.result;
        result[QStringLiteral("from")] = from;
        result[QStringLiteral("to")] = to;
        QVariantMap entry{
            {QStringLiteral("id"), job.id},
            {QStringLiteral("kind"), job.kind},
            {QStringLiteral("words"), job.words},
            {QStringLiteral("code"), code},
            {QStringLiteral("cancelled"), cancelled},
            {QStringLiteral("failures"), r.fails},
            {QStringLiteral("done"), n},
            {QStringLiteral("at"), QDateTime::currentDateTime()},
        };
        QPointer<FileOps> owner;
        {
            std::lock_guard<std::mutex> lock(c.m);
            owner = c.owner;
            c.running = 0;
        }
        post([owner, entry, cmd, result, undo] {
            if (owner)
                QMetaObject::invokeMethod(owner, "jobEnded", Qt::DirectConnection, Q_ARG(QVariantMap, entry), Q_ARG(QStringList, cmd),
                    Q_ARG(QVariantMap, result), Q_ARG(QVariantMap, undo));
        });
    }
}

} // namespace

FileOps::FileOps(QObject *parent)
    : QObject(parent)
    , m_core(std::make_shared<Core>())
{
    pool();
    m_core->owner = this;
    std::thread(work, m_core).detach();
    m_tick.setInterval(100);
    connect(&m_tick, &QTimer::timeout, this, &FileOps::poll);
}

FileOps::~FileOps()
{
    {
        std::lock_guard<std::mutex> lock(m_core->m);
        m_core->stop = true;
        m_core->cancel = true;
        m_core->queue.clear();
    }
    m_core->cv.notify_all();
    for (const auto &t : std::as_const(m_tickets))
        *t = true;
}

int FileOps::pending() const
{
    std::lock_guard<std::mutex> lock(m_core->m);
    return int(m_core->queue.size());
}

int FileOps::queue(Job job)
{
    job.id = m_nextId++;
    {
        std::lock_guard<std::mutex> lock(m_core->m);
        m_core->queue.push_back(job);
    }
    m_core->cv.notify_all();
    if (!m_tick.isActive())
        m_tick.start();
    // shown at once, not a tick later
    QMetaObject::invokeMethod(this, &FileOps::poll, Qt::QueuedConnection);
    return job.id;
}

void FileOps::poll()
{
    QVariantMap now;
    bool idle = false;
    {
        std::lock_guard<std::mutex> lock(m_core->m);
        Core &c = *m_core;
        if (c.running != 0) {
            now = {
                {QStringLiteral("id"), c.running},
                {QStringLiteral("kind"), c.runningKind},
                {QStringLiteral("words"), c.runningWords},
                {QStringLiteral("state"), c.waiting ? QStringLiteral("waiting") : c.cancel.load() ? QStringLiteral("cancelling") : QStringLiteral("running")},
                {QStringLiteral("itemsDone"), double(c.itemsDone.load())},
                {QStringLiteral("itemsTotal"), double(c.itemsTotal.load())},
                {QStringLiteral("bytesDone"), double(c.bytesDone.load())},
                {QStringLiteral("bytesTotal"), double(c.bytesTotal.load())},
                {QStringLiteral("current"), shown(fromBytes(baseOf(c.current)))},
            };
        } else if (!c.queue.empty()) {
            const Job &j = c.queue.front();
            now = {{QStringLiteral("id"), j.id}, {QStringLiteral("kind"), j.kind}, {QStringLiteral("words"), j.words}, {QStringLiteral("state"), QStringLiteral("running")},
                {QStringLiteral("itemsDone"), 0.0}, {QStringLiteral("itemsTotal"), 0.0}, {QStringLiteral("bytesDone"), 0.0}, {QStringLiteral("bytesTotal"), 0.0},
                {QStringLiteral("current"), QString()}};
        } else
            idle = true;
    }
    if (idle)
        m_tick.stop();
    if (now != m_active) {
        m_active = now;
        Q_EMIT activeChanged();
    }
}

// (called by the worker, on the GUI thread)
void FileOps::questionArrived(const QVariantMap &q)
{
    m_question = q;
    Q_EMIT questionChanged();
    poll();
}

void FileOps::jobEnded(const QVariantMap &entry, const QStringList &cmd, const QVariantMap &result, const QVariantMap &undo)
{
    ended(entry, cmd, result, undo);
}

void FileOps::ended(const QVariantMap &entry, const QStringList &cmd, const QVariantMap &result, const QVariantMap &undo)
{
    if (!m_question.isEmpty() && m_question.value(QStringLiteral("id")).toInt() == entry.value(QStringLiteral("id")).toInt()) {
        m_question.clear();
        Q_EMIT questionChanged();
    }
    m_log.prepend(entry);
    while (m_log.size() > 30)
        m_log.removeLast();
    Q_EMIT logChanged();
    // only the last job can be taken back; a size or mode job leaves the
    // one before standing
    const QString kind = entry.value(QStringLiteral("kind")).toString();
    if (kind != QLatin1String("chmod")) {
        m_undo = undo;
        const QString words = undo.value(QStringLiteral("words")).toString();
        if (words != m_undoWords) {
            m_undoWords = words;
            Q_EMIT undoChanged();
        }
    }
    poll();
    Q_EMIT finished(entry.value(QStringLiteral("id")).toInt(), kind, entry.value(QStringLiteral("words")).toString(), cmd,
        entry.value(QStringLiteral("code")).toInt(), entry.value(QStringLiteral("failures")).toList(), result);
}

static QString label(const QString &verb, const QStringList &paths)
{
    return verb + QLatin1Char(' ') + (paths.size() == 1 ? shown(fromBytes(baseOf(toBytes(paths[0])))) : QString::number(paths.size()) + QStringLiteral(" items"));
}

int FileOps::copy(const QStringList &paths, const QString &dest)
{
    if (paths.isEmpty())
        return 0;
    Job j;
    j.kind = QStringLiteral("copy");
    j.words = label(QStringLiteral("Copying"), paths);
    j.paths = bytes(paths);
    j.dest = trimmed(toBytes(dest));
    return queue(j);
}

int FileOps::move(const QStringList &paths, const QString &dest)
{
    if (paths.isEmpty())
        return 0;
    Job j;
    j.kind = QStringLiteral("move");
    j.words = label(QStringLiteral("Moving"), paths);
    j.paths = bytes(paths);
    j.dest = trimmed(toBytes(dest));
    return queue(j);
}

int FileOps::trash(const QStringList &paths)
{
    if (paths.isEmpty())
        return 0;
    Job j;
    j.kind = QStringLiteral("trash");
    j.words = label(QStringLiteral("Trashing"), paths);
    j.paths = bytes(paths);
    return queue(j);
}

int FileOps::restore(const QStringList &trashFiles)
{
    if (trashFiles.isEmpty())
        return 0;
    Job j;
    j.kind = QStringLiteral("restore");
    j.words = trashFiles.size() == 1 ? QStringLiteral("Restoring 1 item") : QStringLiteral("Restoring %1 items").arg(trashFiles.size());
    j.paths = bytes(trashFiles);
    return queue(j);
}

int FileOps::purge(const QStringList &trashFiles)
{
    if (trashFiles.isEmpty())
        return 0;
    Job j;
    j.kind = QStringLiteral("purge");
    j.words = trashFiles.size() == 1 ? QStringLiteral("Deleting 1 item") : QStringLiteral("Deleting %1 items").arg(trashFiles.size());
    j.paths = bytes(trashFiles);
    return queue(j);
}

int FileOps::emptyTrash(const QString &only)
{
    Job j;
    j.kind = QStringLiteral("empty");
    j.words = QStringLiteral("Emptying the trash");
    j.dest = trimmed(toBytes(only));
    return queue(j);
}

int FileOps::remove(const QStringList &paths)
{
    if (paths.isEmpty())
        return 0;
    Job j;
    j.kind = QStringLiteral("remove");
    j.words = label(QStringLiteral("Deleting"), paths);
    j.paths = bytes(paths);
    return queue(j);
}

int FileOps::mkdir(const QString &path)
{
    Job j;
    j.kind = QStringLiteral("mkdir");
    j.words = label(QStringLiteral("Making"), {path});
    j.dest = trimmed(toBytes(path));
    return queue(j);
}

int FileOps::touch(const QString &path)
{
    Job j;
    j.kind = QStringLiteral("touch");
    j.words = label(QStringLiteral("Making"), {path});
    j.dest = trimmed(toBytes(path));
    return queue(j);
}

int FileOps::rename(const QString &from, const QString &to)
{
    Job j;
    j.kind = QStringLiteral("rename");
    j.words = label(QStringLiteral("Renaming"), {from});
    j.paths = bytes({from});
    j.dest = trimmed(toBytes(to));
    return queue(j);
}

int FileOps::chmod(const QStringList &paths, int mode)
{
    if (paths.isEmpty())
        return 0;
    Job j;
    j.kind = QStringLiteral("chmod");
    j.words = label(QStringLiteral("Changing the mode of"), paths);
    j.paths = bytes(paths);
    j.mode = mode;
    return queue(j);
}

int FileOps::extract(const QString &archive, const QString &dest)
{
    Job j;
    j.kind = QStringLiteral("extract");
    j.words = label(QStringLiteral("Extracting"), {archive});
    j.paths = bytes({archive});
    j.dest = trimmed(toBytes(dest));
    return queue(j);
}

int FileOps::compress(const QStringList &paths, const QString &out)
{
    if (paths.isEmpty())
        return 0;
    Job j;
    j.kind = QStringLiteral("compress");
    j.words = label(QStringLiteral("Compressing"), paths);
    j.paths = bytes(paths);
    j.dest = trimmed(toBytes(out));
    return queue(j);
}

int FileOps::undo()
{
    if (m_undo.isEmpty())
        return 0;
    Job j;
    j.kind = m_undo.value(QStringLiteral("kind")).toString();
    j.words = m_undo.value(QStringLiteral("words")).toString().replace(QStringLiteral("Undo "), QStringLiteral("Undoing "));
    j.paths = bytes(m_undo.value(QStringLiteral("paths")).toStringList());
    j.dests = bytes(m_undo.value(QStringLiteral("dests")).toStringList());
    m_undo.clear();
    m_undoWords.clear();
    Q_EMIT undoChanged();
    return queue(j);
}

void FileOps::cancel(int id)
{
    {
        std::lock_guard<std::mutex> lock(m_core->m);
        Core &c = *m_core;
        if (c.running == id)
            c.cancel = true;
        else
            for (auto it = c.queue.begin(); it != c.queue.end(); ++it)
                if (it->id == id) {
                    c.queue.erase(it);
                    break;
                }
    }
    m_core->cv.notify_all();
    poll();
}

void FileOps::answer(int id, const QString &choice, bool all)
{
    {
        std::lock_guard<std::mutex> lock(m_core->m);
        Core &c = *m_core;
        if (c.running != id || !c.waiting)
            return;
        c.choice = choice;
        c.all = all;
        c.answered = true;
    }
    m_question.clear();
    Q_EMIT questionChanged();
    m_core->cv.notify_all();
    poll();
}

void FileOps::clearLog()
{
    m_log.clear();
    Q_EMIT logChanged();
}

QVariantMap FileOps::archiveTools() const
{
    const bool bsd = !Runner::have("bsdtar").isEmpty();
    const bool tar = !Runner::have("tar").isEmpty();
    return {
        {QStringLiteral("extract"), bsd || tar || !Runner::have("unzip").isEmpty() || !Runner::have("7z").isEmpty()},
        {QStringLiteral("compress"), bsd || tar || !Runner::have("zip").isEmpty()},
        {QStringLiteral("zip"), bsd || !Runner::have("zip").isEmpty()},
        {QStringLiteral("tar"), bsd || tar},
    };
}

// ---- questions -------------------------------------------------------------

void FileOps::stop(int ticket)
{
    if (auto t = m_tickets.take(ticket))
        *t = true;
}

namespace {

struct Sum
{
    double items = 0;
    double bytes = 0;
};

void measureTree(const QByteArray &path, Sum &sum, const std::atomic<bool> &stop, const std::function<void()> &beat)
{
    struct stat st;
    if (stop || lstat(path.constData(), &st) != 0)
        return;
    sum.items++;
    if (S_ISREG(st.st_mode))
        sum.bytes += double(st.st_size);
    if (!S_ISDIR(st.st_mode))
        return;
    DIR *d = opendir(path.constData());
    if (!d)
        return;
    QList<QByteArray> kids;
    while (struct dirent *de = readdir(d)) {
        const char *n = de->d_name;
        if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0)))
            continue;
        kids.append(n);
    }
    closedir(d);
    beat();
    for (const QByteArray &k : std::as_const(kids))
        measureTree(path + "/" + k, sum, stop, beat);
}

} // namespace

int FileOps::measure(const QStringList &paths)
{
    const int ticket = m_nextTicket++;
    auto flag = std::make_shared<std::atomic<bool>>(false);
    m_tickets.insert(ticket, flag);
    const QList<QByteArray> list = bytes(paths);
    QPointer<FileOps> self(this);
    pool()->start([list, flag, self, ticket] {
        Sum sum;
        QElapsedTimer since;
        since.start();
        auto send = [&](bool done) {
            const QVariantMap m{{QStringLiteral("items"), sum.items}, {QStringLiteral("bytes"), sum.bytes}, {QStringLiteral("done"), done}};
            post([self, ticket, m, done] {
                if (!self || !self->m_tickets.contains(ticket))
                    return;
                if (done)
                    self->m_tickets.remove(ticket);
                Q_EMIT self->measured(ticket, m);
            });
        };
        const std::function<void()> beat = [&] {
            if (since.elapsed() > 200) {
                since.restart();
                send(false);
            }
        };
        for (const QByteArray &p : list)
            measureTree(p, sum, *flag, beat);
        if (!*flag)
            send(true);
    });
    return ticket;
}

int FileOps::search(const QString &root, const QString &pattern, bool hidden)
{
    const int ticket = m_nextTicket++;
    auto flag = std::make_shared<std::atomic<bool>>(false);
    m_tickets.insert(ticket, flag);
    const QByteArray top = trimmed(toBytes(root));
    const QString needle = pattern.toLower();
    QPointer<FileOps> self(this);
    pool()->start([top, needle, hidden, flag, self, ticket] {
        int count = 0;
        QVariantList batch;
        QElapsedTimer since;
        since.start();
        auto flush = [&] {
            if (batch.isEmpty())
                return;
            const QVariantList rows = batch;
            batch.clear();
            post([self, ticket, rows] {
                if (self && self->m_tickets.contains(ticket))
                    Q_EMIT self->found(ticket, rows);
            });
        };
        // breadth first, links never followed (a link to "." cannot loop it)
        QList<QByteArray> todo{top};
        bool capped = false;
        while (!todo.isEmpty() && !*flag && !capped) {
            const QByteArray dir = todo.takeFirst();
            DIR *d = opendir(dir.constData());
            if (!d)
                continue;
            const int fd = dirfd(d);
            while (struct dirent *de = readdir(d)) {
                const char *n = de->d_name;
                if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0)))
                    continue;
                if (n[0] == '.' && !hidden)
                    continue;
                if (*flag)
                    break;
                struct stat st;
                if (fstatat(fd, n, &st, AT_SYMLINK_NOFOLLOW) != 0)
                    continue;
                const QByteArray path = (dir == "/" ? QByteArray() : dir) + "/" + n;
                const bool isDir = S_ISDIR(st.st_mode);
                if (isDir)
                    todo.append(path);
                const QString name = fromBytes(QByteArray(n));
                if (nameHolds(name, needle)) {
                    batch.append(QVariantMap{
                        {QStringLiteral("name"), shown(name)},
                        {QStringLiteral("path"), fromBytes(path)},
                        {QStringLiteral("folder"), fromBytes(dir)},
                        {QStringLiteral("dir"), isDir},
                        {QStringLiteral("size"), double(st.st_size)},
                        {QStringLiteral("time"), QDateTime::fromSecsSinceEpoch(st.st_mtime)},
                    });
                    if (++count >= 5000) {
                        capped = true;
                        break;
                    }
                }
                if (batch.size() >= 200 || (since.elapsed() > 150 && !batch.isEmpty())) {
                    since.restart();
                    flush();
                }
            }
            closedir(d);
        }
        flush();
        const bool stopped = *flag;
        post([self, ticket, count, stopped, capped] {
            if (!self || !self->m_tickets.contains(ticket))
                return;
            self->m_tickets.remove(ticket);
            Q_EMIT self->searched(ticket, count, stopped || capped);
        });
    });
    return ticket;
}

QList<int> FileOps::named(const QStringList &names, const QString &query)
{
    QList<int> out;
    const QString needle = query.toLower();
    for (int i = 0; i < names.size(); i++)
        if (nameHolds(names[i], needle))
            out.append(i);
    return out;
}

bool FileOps::sameFile(const QString &a, const QString &b)
{
    if (a.isEmpty() || b.isEmpty())
        return false;
    return a == b || realOf(toBytes(a)) == realOf(toBytes(b));
}

int FileOps::describe(const QString &path)
{
    const int ticket = m_nextTicket++;
    auto flag = std::make_shared<std::atomic<bool>>(false);
    m_tickets.insert(ticket, flag);
    const QByteArray p = trimmed(toBytes(path));
    QPointer<FileOps> self(this);
    pool()->start([p, path, self, ticket] {
        QVariantMap m{{QStringLiteral("path"), path}, {QStringLiteral("name"), shown(fromBytes(baseOf(p)))}};
        struct stat st;
        if (lstat(p.constData(), &st) != 0) {
            m[QStringLiteral("error")] = why(errno);
        } else {
            const bool link = S_ISLNK(st.st_mode);
            if (link) {
                char buf[PATH_MAX];
                const ssize_t n = readlink(p.constData(), buf, sizeof buf);
                if (n > 0)
                    m[QStringLiteral("linkTarget")] = shown(fromBytes(QByteArray(buf, n)));
                struct stat tst;
                if (stat(p.constData(), &tst) == 0)
                    st = tst;
                else
                    m[QStringLiteral("broken")] = true;
            }
            m[QStringLiteral("link")] = link;
            m[QStringLiteral("dir")] = S_ISDIR(st.st_mode);
            m[QStringLiteral("size")] = double(st.st_size);
            m[QStringLiteral("mode")] = int(st.st_mode & 07777);
            m[QStringLiteral("modified")] = QDateTime::fromSecsSinceEpoch(st.st_mtime);
            m[QStringLiteral("changed")] = QDateTime::fromSecsSinceEpoch(st.st_ctime);
            m[QStringLiteral("accessed")] = QDateTime::fromSecsSinceEpoch(st.st_atime);
            m[QStringLiteral("mine")] = st.st_uid == getuid();
            // may this user write to it (in it, for a folder)
            m[QStringLiteral("writable")] = access(p.constData(), W_OK) == 0;
            char buf[4096];
            struct passwd pw, *pwr = nullptr;
            m[QStringLiteral("owner")] = getpwuid_r(st.st_uid, &pw, buf, sizeof buf, &pwr) == 0 && pwr ? QString::fromLocal8Bit(pw.pw_name) : QString::number(st.st_uid);
            struct group gr, *grr = nullptr;
            m[QStringLiteral("group")] = getgrgid_r(st.st_gid, &gr, buf, sizeof buf, &grr) == 0 && grr ? QString::fromLocal8Bit(gr.gr_name) : QString::number(st.st_gid);
            const char *kind = S_ISDIR(st.st_mode) ? "folder" : S_ISREG(st.st_mode) ? "file" : S_ISFIFO(st.st_mode) ? "pipe"
                : S_ISSOCK(st.st_mode) ? "socket" : S_ISCHR(st.st_mode) || S_ISBLK(st.st_mode) ? "device" : "link";
            m[QStringLiteral("kind")] = QString::fromLatin1(kind);
            m[QStringLiteral("exec")] = S_ISREG(st.st_mode) && (st.st_mode & 0111);
            if (S_ISDIR(st.st_mode))
                m[QStringLiteral("mime")] = QStringLiteral("inode/directory");
            else if (S_ISREG(st.st_mode)) {
                // the first 64 KiB: by name and, where that does not settle
                // it, those bytes; and whether the editor would take it as
                // text (CodeFiles' own test, so it agrees with the editor)
                QByteArray head;
                const int fd = open(p.constData(), O_RDONLY | O_CLOEXEC | O_NONBLOCK);
                if (fd >= 0) {
                    head.resize(64 * 1024);
                    qsizetype got = 0;
                    while (got < head.size()) {
                        const ssize_t n = read(fd, head.data() + got, size_t(head.size() - got));
                        if (n < 0 && errno == EINTR)
                            continue;
                        if (n <= 0)
                            break;
                        got += n;
                    }
                    head.resize(got);
                    close(fd);
                }
                const QString name = fromBytes(baseOf(p));
                const QMimeType t = QMimeDatabase().mimeTypeForFileNameAndData(name, head);
                m[QStringLiteral("mime")] = t.name();
                m[QStringLiteral("mimeName")] = t.comment();
                m[QStringLiteral("mimeParents")] = t.allAncestors();
                m[QStringLiteral("text")] = fd >= 0 && CodeFiles::sniff(head, name) != QLatin1String("binary");
            }
        }
        post([self, ticket, m] {
            if (!self || !self->m_tickets.contains(ticket))
                return;
            self->m_tickets.remove(ticket);
            Q_EMIT self->described(ticket, m);
        });
    });
    return ticket;
}

int FileOps::missing(const QStringList &paths)
{
    const int ticket = m_nextTicket++;
    auto flag = std::make_shared<std::atomic<bool>>(false);
    m_tickets.insert(ticket, flag);
    QPointer<FileOps> self(this);
    pool()->start([paths, flag, self, ticket] {
        QStringList gone;
        for (const QString &path : paths) {
            if (*flag)
                return;
            // (stat follows a link, so it fails for one that leads nowhere)
            struct stat st;
            if (stat(trimmed(toBytes(path)).constData(), &st) != 0)
                gone.append(path);
        }
        post([self, ticket, gone] {
            if (!self || !self->m_tickets.contains(ticket))
                return;
            self->m_tickets.remove(ticket);
            Q_EMIT self->missed(ticket, gone);
        });
    });
    return ticket;
}
