// plugin/src/fileops.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <memory>

// The file manager's jobs (services/Files.qml makes the one FileOps): copy,
// move, trash, restore, delete, make, rename, chmod, extract and compress,
// run one after another on a thread of their own, and never by a shell.
//
// A job
//   - is counted first, so `active` can say items and bytes done of how
//     many, and the name being worked on;
//   - can be cancelled (cancel(id)): the flag is looked at between files
//     and between 1 MiB pieces of one;
//   - writes each top-level item under a hidden ".<name>.crit-part-<pid>-
//     <tag>" beside where it is going (a name no file of the user's has)
//     and renames it into place when whole, so a cancel, a failure or the
//     shell dying never leaves half a file under a real name (a part left
//     by a dead shell is hidden and named for what it was); a folder that
//     did not all come across never replaces one: it is kept beside it;
//   - never follows a symlink: a link is copied, moved and deleted as the
//     link;
//   - refuses to put a folder inside itself;
//   - asks before it touches a name that is taken: `question` holds the two
//     sides and the job waits (the GUI does not) until answer(id, choice,
//     all) says "replace", "skip", "both" (kept as "name (2).ext"), "merge"
//     (folder into folder) or "cancel". A replace copies first and swaps
//     after, so a copy that fails leaves the old file as it was;
//   - reports what it could not do item by item: finished() carries
//     failures as [{ path, error }], and `log` keeps the last jobs.
// A copy into the folder the item is already in keeps both without asking.
//
// The trash is the freedesktop.org one (fileutil.h), written here and not
// by `gio trash`, so it works on any volume that can hold a .Trash-$uid; a
// job that could not trash for want of one says which paths in
// result.noTrash.
//
// undo() takes back the last job where that is cheap and safe: a rename, a
// move that replaced nothing, a trash, a new folder or file still empty.
// `undoWords` is "" when there is nothing to take back.
//
// Beside the jobs, four questions answered off the GUI thread: measure()
// (a tree's size, links not followed), search() (names under a folder),
// describe() (one path's type, owner, mode and times) and missing() (which
// of many paths are not there, in one answer).
class FileOps : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // the job running: { id, kind, words, state ("running" | "waiting" |
    // "cancelling"), itemsDone, itemsTotal, bytesDone, bytesTotal, current },
    // or {} when idle
    Q_PROPERTY(QVariantMap active READ active NOTIFY activeChanged)
    // jobs waiting their turn
    Q_PROPERTY(int pending READ pending NOTIFY activeChanged)
    // the last jobs that ended, newest first: { id, kind, words, code,
    // cancelled, failures: [{ path, error }], done, at }
    Q_PROPERTY(QVariantList log READ log NOTIFY logChanged)
    Q_PROPERTY(QString undoWords READ undoWords NOTIFY undoChanged)
    // a name clash waiting for answer(): { id, name, src, dst, srcSize,
    // srcTime, srcDir, dstSize, dstTime, dstDir, canReplace, canMerge }, or {}
    Q_PROPERTY(QVariantMap question READ question NOTIFY questionChanged)

public:
    explicit FileOps(QObject *parent = nullptr);
    ~FileOps() override;

    QVariantMap active() const { return m_active; }
    int pending() const;
    QVariantList log() const { return m_log; }
    QString undoWords() const { return m_undoWords; }
    QVariantMap question() const { return m_question; }

    Q_INVOKABLE int copy(const QStringList &paths, const QString &dest);
    Q_INVOKABLE int move(const QStringList &paths, const QString &dest);
    Q_INVOKABLE int trash(const QStringList &paths);
    // paths of files in a trash's files/ directory
    Q_INVOKABLE int restore(const QStringList &trashFiles);
    Q_INVOKABLE int purge(const QStringList &trashFiles);
    // every trash (the home one and each mounted volume's), or with `only`
    // given, just that trash directory
    Q_INVOKABLE int emptyTrash(const QString &only = QString());
    Q_INVOKABLE int remove(const QStringList &paths);
    Q_INVOKABLE int mkdir(const QString &path);
    Q_INVOKABLE int touch(const QString &path);
    Q_INVOKABLE int rename(const QString &from, const QString &to);
    Q_INVOKABLE int chmod(const QStringList &paths, int mode);
    // into a new folder in dest named after the archive (or, when the
    // archive holds one thing, that thing)
    Q_INVOKABLE int extract(const QString &archive, const QString &dest);
    // out ends in .zip or .tar.zst
    Q_INVOKABLE int compress(const QStringList &paths, const QString &out);
    Q_INVOKABLE int undo();

    Q_INVOKABLE void cancel(int id);
    Q_INVOKABLE void answer(int id, const QString &choice, bool all);
    Q_INVOKABLE void clearLog();
    // { extract: bool, compress: bool }: are the tools on PATH
    Q_INVOKABLE QVariantMap archiveTools() const;

    // each returns a ticket its signals carry; stop(ticket) ends one early
    Q_INVOKABLE int measure(const QStringList &paths);
    Q_INVOKABLE int search(const QString &root, const QString &pattern, bool hidden);
    Q_INVOKABLE int describe(const QString &path);
    // (a link that leads nowhere counts as not there)
    Q_INVOKABLE int missing(const QStringList &paths);
    Q_INVOKABLE void stop(int ticket);
    // which of `names` a search for `query` finds, by their places in the
    // list: as search() and DirModel's filter do, for a list read elsewhere
    Q_INVOKABLE static QList<int> named(const QStringList &names, const QString &query);
    // two paths of one file: the same, or the same once the links in them
    // are followed (false for "")
    Q_INVOKABLE static bool sameFile(const QString &a, const QString &b);

    struct Core;
    struct Job;

Q_SIGNALS:
    void activeChanged();
    void logChanged();
    void undoChanged();
    void questionChanged();
    // code: 0 all done, 1 some of it failed, 130 cancelled. cmd is the job
    // as the coreutils would have been called (["mv", "-T", "--", from,
    // to], ["mv", "-t", dest, "--", ...]), for what follows files about.
    void finished(int id, const QString &kind, const QString &words, const QStringList &cmd, int code,
        const QVariantList &failures, const QVariantMap &result);
    // { items, bytes, done }: sent as it grows and once more with done
    void measured(int ticket, const QVariantMap &sum);
    // rows: [{ name, path, folder, dir, size }]
    void found(int ticket, const QVariantList &rows);
    void searched(int ticket, int count, bool stopped);
    void described(int ticket, const QVariantMap &facts);
    // those of missing()'s paths that are not there, in their order
    void missed(int ticket, const QStringList &gone);

private Q_SLOTS:
    // from the worker thread, on the GUI thread
    void questionArrived(const QVariantMap &q);
    void jobEnded(const QVariantMap &entry, const QStringList &cmd, const QVariantMap &result, const QVariantMap &undo);

private:
    int queue(Job job);
    void poll();
    void ended(const QVariantMap &entry, const QStringList &cmd, const QVariantMap &result, const QVariantMap &undo);

    std::shared_ptr<Core> m_core;
    QTimer m_tick;
    QVariantMap m_active;
    QVariantList m_log;
    QVariantMap m_question;
    QVariantMap m_undo;
    QString m_undoWords;
    int m_nextId = 1;
    int m_nextTicket = 1;
    QHash<int, std::shared_ptr<std::atomic<bool>>> m_tickets;
};
