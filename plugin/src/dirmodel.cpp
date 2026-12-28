// plugin/src/dirmodel.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "dirmodel.h"

#include "fileutil.h"

#include <QCollator>
#include <QMimeDatabase>
#include <QPointer>
#include <QRegularExpression>
#include <QSet>
#include <QThreadPool>

#include <algorithm>
#include <cerrno>
#include <climits>
#include <dirent.h>
#include <fcntl.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>
#include <vector>

using namespace fileutil;

struct DirModel::Result
{
    quint64 gen = 0;
    bool reread = false;
    QString path;
    QString status;
    QString error;
    QString nearest;
    QList<DirEntry> all;
    QList<DirEntry> rows;
    double free = -1;
    double total = -1;
};

namespace {

struct Request
{
    quint64 gen;
    bool reread;
    QString path;
    QList<DirEntry> all;
    bool hidden;
    QString sortBy;
    bool reversed;
    bool foldersFirst;
    QString filter;
    QStringList kinds;
    bool foldersOnly;
    std::shared_ptr<DirModel::Shared> shared;
};

QString suffixOf(const QString &name)
{
    const qsizetype dot = name.lastIndexOf(u'.');
    return dot > 0 ? name.mid(dot + 1).toLower() : QString();
}

void fill(DirEntry &e, int dirfd, const char *name)
{
    struct stat st;
    if (fstatat(dirfd, name, &st, AT_SYMLINK_NOFOLLOW) != 0) {
        e.broken = true;
        return;
    }
    if (S_ISLNK(st.st_mode)) {
        e.link = true;
        char buf[PATH_MAX];
        const ssize_t n = readlinkat(dirfd, name, buf, sizeof buf);
        if (n > 0)
            e.linkTarget = fromBytes(QByteArray(buf, n));
        struct stat tst;
        if (fstatat(dirfd, name, &tst, 0) == 0)
            st = tst;
        else
            e.broken = true;
    }
    e.mode = st.st_mode & 07777;
    e.dir = S_ISDIR(st.st_mode);
    e.special = !e.broken && !e.dir && !S_ISREG(st.st_mode);
    e.exec = S_ISREG(st.st_mode) && (st.st_mode & 0111);
    e.size = e.dir ? 0 : st.st_size;
    e.mtime = st.st_mtime;
}

// What `kinds` lets through: a file whose name one of the patterns matches,
// or whose MIME type is (or is a kind of) one of the types.
class KindMatch
{
public:
    explicit KindMatch(const QStringList &kinds)
    {
        for (const QString &k : kinds) {
            if (k == QLatin1String("*") || k == QLatin1String("*/*") || k == QLatin1String("application/octet-stream")) {
                m_any = true;
            } else if (k.contains(u'/')) {
                m_types.append(k.toLower());
            } else if (!k.isEmpty()) {
                m_names.append(QRegularExpression(QRegularExpression::wildcardToRegularExpression(k, QRegularExpression::NonPathWildcardConversion),
                    QRegularExpression::CaseInsensitiveOption));
            }
        }
        m_any = m_any || (m_types.isEmpty() && m_names.isEmpty());
    }

    // path: read for its first bytes where the name says no type (a script
    // or a README with no ending); "" to go by the name alone
    bool operator()(const QString &name, const QString &path) const
    {
        if (m_any)
            return true;
        for (const QRegularExpression &re : m_names)
            if (re.match(name).hasMatch())
                return true;
        if (m_types.isEmpty())
            return false;
        QMimeType t = m_db.mimeTypeForFile(name, QMimeDatabase::MatchExtension);
        if (t.isDefault() && !path.isEmpty())
            t = m_db.mimeTypeForFile(path, QMimeDatabase::MatchContent);
        for (const QString &want : m_types) {
            if (!want.endsWith(QLatin1String("/*"))) {
                if (t.inherits(want))
                    return true;
                continue;
            }
            const QString group = want.chopped(1);
            if (t.name().startsWith(group))
                return true;
            // (an SVG is a kind of XML, and so of text)
            const QStringList above = t.allAncestors();
            if (std::any_of(above.begin(), above.end(), [&](const QString &a) { return a.startsWith(group); }))
                return true;
        }
        return false;
    }

private:
    bool m_any = false;
    QStringList m_types;
    QList<QRegularExpression> m_names;
    QMimeDatabase m_db;
};

// the status for an errno from opendir
QString statusOf(int err)
{
    return err == ENOENT ? QStringLiteral("missing") : err == EACCES || err == EPERM ? QStringLiteral("denied")
        : err == ENOTDIR ? QStringLiteral("notdir") : QStringLiteral("error");
}

void listDir(const Request &rq, DirModel::Result &out)
{
    const QByteArray path = toBytes(rq.path);
    DIR *d = opendir(path.constData());
    if (!d) {
        const int err = errno;
        out.status = statusOf(err);
        out.error = why(err);
        if (err == ENOENT || err == ENOTDIR) {
            // the nearest folder above that is there
            QByteArray up = parentOf(path);
            struct stat st;
            while (up != "/" && !(stat(up.constData(), &st) == 0 && S_ISDIR(st.st_mode)))
                up = parentOf(up);
            out.nearest = fromBytes(up);
        }
        return;
    }
    const int fd = dirfd(d);
    const QString base = rq.path == QLatin1String("/") ? QString() : rq.path;
    int n = 0;
    errno = 0;
    while (struct dirent *de = readdir(d)) {
        const char *nm = de->d_name;
        if (nm[0] == '.' && (nm[1] == 0 || (nm[1] == '.' && nm[2] == 0)))
            continue;
        if ((++n & 0xff) == 0) {
            rq.shared->seen = n;
            if (rq.shared->cancel)
                break;
        }
        DirEntry e;
        const QByteArray raw(nm);
        e.name = fromBytes(raw);
        e.odd = isEscaped(e.name);
        e.path = base + u'/' + e.name;
        e.hidden = nm[0] == '.';
        e.suffix = suffixOf(e.name);
        fill(e, fd, nm);
        out.all.append(e);
        errno = 0;
    }
    if (errno != 0 && out.all.isEmpty()) {
        out.status = QStringLiteral("error");
        out.error = why(errno);
    } else
        out.status = QStringLiteral("ready");
    closedir(d);
    struct statvfs vfs;
    if (statvfs(path.constData(), &vfs) == 0) {
        out.free = double(vfs.f_bavail) * double(vfs.f_frsize);
        out.total = double(vfs.f_blocks) * double(vfs.f_frsize);
    }
}

void listTrash(const Request &rq, DirModel::Result &out)
{
    for (const TrashDir &t : trashDirs()) {
        const QByteArray files = t.dir + "/files";
        DIR *d = opendir(files.constData());
        if (!d)
            continue;
        const int fd = dirfd(d);
        while (struct dirent *de = readdir(d)) {
            const char *nm = de->d_name;
            if (nm[0] == '.' && (nm[1] == 0 || (nm[1] == '.' && nm[2] == 0)))
                continue;
            if (rq.shared->cancel)
                break;
            DirEntry e;
            const QByteArray file = files + "/" + nm;
            e.path = fromBytes(file);
            const TrashInfo info = readInfo(file);
            e.name = fromBytes(info.ok ? baseOf(info.original) : QByteArray(nm));
            e.origin = info.ok ? fromBytes(parentOf(info.original)) : QString();
            e.deleted = info.deleted;
            e.odd = isEscaped(e.name);
            e.suffix = suffixOf(e.name);
            fill(e, fd, nm);
            out.all.append(e);
        }
        closedir(d);
    }
    out.status = QStringLiteral("ready");
}

void arrange(const Request &rq, DirModel::Result &out)
{
    const QList<DirEntry> &all = out.all;
    const QString needle = rq.filter.toLower();
    const KindMatch wanted(rq.kinds);
    std::vector<int> idx;
    idx.reserve(all.size());
    for (int i = 0; i < all.size(); i++) {
        const DirEntry &e = all[i];
        if (e.hidden && !rq.hidden)
            continue;
        if (!needle.isEmpty() && !nameHolds(e.name, needle))
            continue;
        if (!e.dir) {
            if (rq.foldersOnly)
                continue;
            // (only a plain file is opened to see what it holds, and none
            // once this answer is no longer wanted)
            if (!wanted(shown(e.name), e.special || e.broken || rq.shared->cancel ? QString() : e.path))
                continue;
        }
        idx.push_back(i);
    }
    QCollator coll;
    coll.setNumericMode(true);
    coll.setCaseSensitivity(Qt::CaseInsensitive);
    std::vector<QCollatorSortKey> keys;
    keys.reserve(all.size());
    for (const DirEntry &e : all)
        keys.push_back(coll.sortKey(e.name));
    const int by = rq.sortBy == QLatin1String("size") ? 1 : rq.sortBy == QLatin1String("time") ? 2
        : rq.sortBy == QLatin1String("type") ? 3 : rq.sortBy == QLatin1String("deleted") ? 4 : 0;
    const bool rev = rq.reversed;
    const bool first = rq.foldersFirst;
    std::sort(idx.begin(), idx.end(), [&](int ia, int ib) {
        const DirEntry &a = all[ia], &b = all[ib];
        if (first && a.dir != b.dir)
            return a.dir;
        int c = 0;
        if (by == 1)
            c = a.size < b.size ? -1 : a.size > b.size ? 1 : 0;
        else if (by == 2)
            c = a.mtime < b.mtime ? -1 : a.mtime > b.mtime ? 1 : 0;
        else if (by == 3)
            c = a.suffix.compare(b.suffix);
        else if (by == 4)
            c = a.deleted < b.deleted ? -1 : a.deleted > b.deleted ? 1 : 0;
        if (c == 0) {
            // the name settles a tie, always upwards
            const int nc = keys[ia].compare(keys[ib]);
            if (by != 0)
                return nc != 0 ? nc < 0 : a.path < b.path;
            c = nc != 0 ? nc : a.path.compare(b.path);
        }
        return rev ? c > 0 : c < 0;
    });
    out.rows.reserve(idx.size());
    for (int i : idx)
        out.rows.append(all[i]);
}

} // namespace

DirModel::DirModel(QObject *parent)
    : QAbstractListModel(parent)
{
    pool();
    m_settle.setSingleShot(true);
    m_settle.setInterval(150);
    connect(&m_settle, &QTimer::timeout, this, [this] { request(true); });
    m_progress.setInterval(120);
    connect(&m_progress, &QTimer::timeout, this, &DirModel::seenChanged);
}

DirModel::~DirModel()
{
    if (m_shared)
        m_shared->cancel = true;
    unwatch();
}

int DirModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QHash<int, QByteArray> DirModel::roleNames() const
{
    return {
        {NameRole, "name"}, {RawRole, "raw"}, {PathRole, "path"}, {DirRole, "dir"}, {SizeRole, "size"},
        {TimeRole, "time"}, {SuffixRole, "suffix"}, {LinkRole, "link"}, {LinkTargetRole, "linkTarget"},
        {BrokenRole, "broken"}, {HiddenRole, "hidden"}, {SpecialRole, "special"}, {ExecRole, "exec"},
        {OriginRole, "origin"}, {DeletedRole, "deleted"}, {OddRole, "odd"},
    };
}

QVariant DirModel::value(const DirEntry &e, int role) const
{
    switch (role) {
    case NameRole:
        return shown(e.name);
    case RawRole:
        return e.name;
    case PathRole:
        return e.path;
    case DirRole:
        return e.dir;
    case SizeRole:
        return double(e.size);
    case TimeRole:
        return QDateTime::fromSecsSinceEpoch(e.mtime);
    case SuffixRole:
        return e.suffix;
    case LinkRole:
        return e.link;
    case LinkTargetRole:
        return shown(e.linkTarget);
    case BrokenRole:
        return e.broken;
    case HiddenRole:
        return e.hidden;
    case SpecialRole:
        return e.special;
    case ExecRole:
        return e.exec;
    case OriginRole:
        return shown(e.origin);
    case DeletedRole:
        return e.deleted > 0 ? QVariant(QDateTime::fromSecsSinceEpoch(e.deleted)) : QVariant();
    case OddRole:
        return e.odd;
    }
    return {};
}

QVariant DirModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_rows.size())
        return {};
    return value(m_rows[index.row()], role);
}

QVariantMap DirModel::get(int row) const
{
    QVariantMap out;
    if (row < 0 || row >= m_rows.size())
        return out;
    const auto names = roleNames();
    for (auto it = names.begin(); it != names.end(); ++it)
        out.insert(QString::fromLatin1(it.value()), value(m_rows[row], it.key()));
    out.insert(QStringLiteral("mode"), int(m_rows[row].mode));
    return out;
}

int DirModel::indexOfPath(const QString &path) const
{
    return m_index.value(path, -1);
}

int DirModel::indexOfName(const QString &name) const
{
    for (int i = 0; i < m_rows.size(); i++)
        if (m_rows[i].name == name)
            return i;
    return -1;
}

bool DirModel::has(const QString &name) const
{
    for (const DirEntry &e : m_all)
        if (e.name == name)
            return true;
    return false;
}

QStringList DirModel::paths() const
{
    QStringList out;
    out.reserve(m_rows.size());
    for (const DirEntry &e : m_rows)
        out.append(e.path);
    return out;
}

QVariantMap DirModel::tally(const QStringList &paths) const
{
    int files = 0, folders = 0;
    double bytes = 0;
    for (const QString &p : paths) {
        const int i = m_index.value(p, -1);
        if (i < 0)
            continue;
        if (m_rows[i].dir)
            folders++;
        else {
            files++;
            bytes += double(m_rows[i].size);
        }
    }
    return {{QStringLiteral("files"), files}, {QStringLiteral("folders"), folders}, {QStringLiteral("bytes"), bytes}};
}

QStringList DirModel::completions(const QString &prefix, bool dirsOnly) const
{
    QStringList out;
    for (const DirEntry &e : m_rows)
        if ((!dirsOnly || e.dir) && e.name.startsWith(prefix, Qt::CaseInsensitive))
            out.append(e.name);
    return out;
}

int DirModel::findNext(const QString &text, int from, int step) const
{
    const int n = int(m_rows.size());
    if (n == 0 || text.isEmpty())
        return -1;
    step = step < 0 ? -1 : 1;
    const QString needle = text.toLower();
    for (int k = 0; k < n; k++) {
        const int i = (((from + step * k) % n) + n) % n;
        if (nameHolds(m_rows[i].name, needle))
            return i;
    }
    return -1;
}

int DirModel::seen() const
{
    return m_shared ? m_shared->seen.load() : 0;
}

void DirModel::setPath(const QString &p)
{
    if (p == m_path)
        return;
    m_path = p;
    unwatch();
    m_resetNext = true;
    if (p.isEmpty()) {
        // no path: no rows
        if (m_shared)
            m_shared->cancel = true;
        ++m_gen;
        beginResetModel();
        m_rows.clear();
        m_all.clear();
        m_index.clear();
        endResetModel();
        m_shownPath.clear();
        m_status = QStringLiteral("ready");
        m_error.clear();
        m_nearest.clear();
        Q_EMIT pathChanged();
        Q_EMIT statusChanged();
        Q_EMIT countChanged();
        m_revision++;
        Q_EMIT rowsReset();
        Q_EMIT revisionChanged();
        return;
    }
    if (m_status != QLatin1String("reading")) {
        m_status = QStringLiteral("reading");
        m_error.clear();
        m_nearest.clear();
        Q_EMIT statusChanged();
    }
    Q_EMIT pathChanged();
    request(true);
}

void DirModel::setShowHidden(bool v)
{
    if (v == m_hidden)
        return;
    m_hidden = v;
    m_resetNext = true;
    Q_EMIT optionsChanged();
    request(false);
}

void DirModel::setSortBy(const QString &v)
{
    if (v == m_sortBy)
        return;
    m_sortBy = v;
    m_resetNext = true;
    Q_EMIT optionsChanged();
    request(false);
}

void DirModel::setReversed(bool v)
{
    if (v == m_reversed)
        return;
    m_reversed = v;
    m_resetNext = true;
    Q_EMIT optionsChanged();
    request(false);
}

void DirModel::setFoldersFirst(bool v)
{
    if (v == m_foldersFirst)
        return;
    m_foldersFirst = v;
    m_resetNext = true;
    Q_EMIT optionsChanged();
    request(false);
}

void DirModel::setFilter(const QString &v)
{
    if (v == m_filter)
        return;
    m_filter = v;
    m_resetNext = true;
    Q_EMIT optionsChanged();
    request(false);
}

void DirModel::setKinds(const QStringList &v)
{
    if (v == m_kinds)
        return;
    m_kinds = v;
    m_resetNext = true;
    Q_EMIT optionsChanged();
    request(false);
}

void DirModel::setFoldersOnly(bool v)
{
    if (v == m_foldersOnly)
        return;
    m_foldersOnly = v;
    m_resetNext = true;
    Q_EMIT optionsChanged();
    request(false);
}

bool DirModel::takes(const QString &name, bool dir) const
{
    return dir || (!m_foldersOnly && KindMatch(m_kinds)(name, QString()));
}

void DirModel::refresh()
{
    if (!m_path.isEmpty())
        request(true);
}

void DirModel::request(bool reread)
{
    if (m_path.isEmpty())
        return;
    // one at a time per model: what is running is told to stop, and its
    // answer is dropped (a stale generation)
    if (m_shared)
        m_shared->cancel = true;
    // a re-sort of rows that are not this path's yet waits for the read
    if (!reread && m_shownPath != m_path)
        reread = true;
    m_shared = std::make_shared<Shared>();
    Request rq{++m_gen, reread, m_path, reread ? QList<DirEntry>() : m_all, m_hidden, m_sortBy, m_reversed, m_foldersFirst, m_filter, m_kinds, m_foldersOnly, m_shared};
    if (!m_working) {
        m_working = true;
        Q_EMIT workingChanged();
    }
    m_progress.start();
    QPointer<DirModel> self(this);
    pool()->start([rq, self] {
        Result out;
        out.gen = rq.gen;
        out.reread = rq.reread;
        out.path = rq.path;
        if (rq.reread) {
            if (rq.path == QLatin1String("trash:"))
                listTrash(rq, out);
            else
                listDir(rq, out);
        } else {
            out.all = rq.all;
            out.status = QStringLiteral("ready");
        }
        if (!rq.shared->cancel)
            arrange(rq, out);
        if (rq.shared->cancel)
            return;
        post([self, out] {
            if (self)
                self->apply(out);
        });
    });
}

void DirModel::reindex()
{
    m_index.clear();
    m_index.reserve(m_rows.size());
    for (int i = 0; i < m_rows.size(); i++)
        m_index.insert(m_rows[i].path, i);
}

void DirModel::patch(const QList<DirEntry> &next)
{
    QSet<QString> keep;
    keep.reserve(next.size());
    for (const DirEntry &e : next)
        keep.insert(e.path);
    for (int i = int(m_rows.size()) - 1; i >= 0; i--) {
        if (keep.contains(m_rows[i].path))
            continue;
        int j = i;
        while (j > 0 && !keep.contains(m_rows[j - 1].path))
            j--;
        beginRemoveRows({}, j, i);
        m_rows.remove(j, i - j + 1);
        endRemoveRows();
        i = j;
    }
    QSet<QString> have;
    have.reserve(m_rows.size());
    for (const DirEntry &e : std::as_const(m_rows))
        have.insert(e.path);
    for (int k = 0; k < next.size(); k++) {
        if (have.contains(next[k].path))
            continue;
        int end = k;
        while (end + 1 < next.size() && !have.contains(next[end + 1].path))
            end++;
        const int at = std::min<int>(k, int(m_rows.size()));
        beginInsertRows({}, at, at + (end - k));
        for (int q = k; q <= end; q++)
            m_rows.insert(at + (q - k), next[q]);
        endInsertRows();
        k = end;
    }
    bool ordered = m_rows.size() == next.size();
    for (int i = 0; ordered && i < next.size(); i++)
        ordered = m_rows[i].path == next[i].path;
    if (!ordered) {
        Q_EMIT layoutAboutToBeChanged();
        m_rows = next;
        Q_EMIT layoutChanged();
        if (!m_rows.isEmpty())
            Q_EMIT dataChanged(index(0), index(int(m_rows.size()) - 1));
        return;
    }
    for (int i = 0; i < next.size(); i++)
        if (!m_rows[i].same(next[i])) {
            m_rows[i] = next[i];
            Q_EMIT dataChanged(index(i), index(i));
        }
}

void DirModel::apply(const Result &r)
{
    if (r.gen != m_gen)
        return;
    m_progress.stop();
    const int was = int(m_rows.size()), wasAll = int(m_all.size());
    if (r.reread)
        m_all = r.all;

    // how many rows come and go: a patch for a few, a reset for a crowd
    bool reset = m_resetNext || m_shownPath != r.path;
    if (!reset) {
        QSet<QString> old;
        old.reserve(m_rows.size());
        for (const DirEntry &e : std::as_const(m_rows))
            old.insert(e.path);
        int stay = 0;
        for (const DirEntry &e : r.rows)
            if (old.contains(e.path))
                stay++;
        reset = (m_rows.size() - stay) + (r.rows.size() - stay) > 400;
    }
    if (reset) {
        beginResetModel();
        m_rows = r.rows;
        reindex();
        endResetModel();
    } else {
        patch(r.rows);
        reindex();
    }
    m_resetNext = false;
    m_shownPath = r.path;

    if (m_free != r.free || m_total != r.total) {
        if (r.reread) {
            m_free = r.free;
            m_total = r.total;
            Q_EMIT spaceChanged();
        }
    }
    if (was != m_rows.size() || wasAll != m_all.size())
        Q_EMIT countChanged();
    if (m_status != r.status || m_error != r.error || m_nearest != r.nearest) {
        m_status = r.status;
        m_error = r.error;
        m_nearest = r.nearest;
        Q_EMIT statusChanged();
    }
    m_working = false;
    Q_EMIT workingChanged();
    m_revision++;
    if (reset)
        Q_EMIT rowsReset();
    Q_EMIT revisionChanged();
    // watched only once it has answered: adding a watch walks the path,
    // and a mount that hangs would hang the shell with it
    if (r.reread && r.status == QLatin1String("ready") && m_wd < 0)
        watch();
    if (m_again) {
        m_again = false;
        m_settle.start();
    }
}

void DirModel::watch()
{
    unwatch();
    m_inotify = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
    if (m_inotify < 0)
        return;
    const QByteArray dir = m_path == QLatin1String("trash:") ? homeTrash() + "/files" : toBytes(m_path);
    m_wd = inotify_add_watch(m_inotify, dir.constData(),
        IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO | IN_CLOSE_WRITE | IN_ATTRIB | IN_DELETE_SELF | IN_MOVE_SELF | IN_ONLYDIR);
    if (m_wd < 0) {
        ::close(m_inotify);
        m_inotify = -1;
        return;
    }
    m_notifier = new QSocketNotifier(m_inotify, QSocketNotifier::Read, this);
    connect(m_notifier, &QSocketNotifier::activated, this, &DirModel::drain);
}

void DirModel::unwatch()
{
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier = nullptr;
    }
    if (m_inotify >= 0)
        ::close(m_inotify);
    m_inotify = -1;
    m_wd = -1;
}

void DirModel::drain()
{
    alignas(struct inotify_event) char buf[8192];
    bool gone = false;
    for (;;) {
        const ssize_t n = read(m_inotify, buf, sizeof buf);
        if (n <= 0)
            break;
        for (ssize_t at = 0; at < n;) {
            const auto *ev = reinterpret_cast<const struct inotify_event *>(buf + at);
            if (ev->mask & (IN_DELETE_SELF | IN_MOVE_SELF | IN_UNMOUNT | IN_IGNORED))
                gone = true;
            at += ssize_t(sizeof(struct inotify_event)) + ev->len;
        }
    }
    // the directory itself went: the watch is dead, and the next reading
    // says what is there now
    if (gone)
        unwatch();
    if (m_working)
        m_again = true;
    else if (!m_settle.isActive())
        m_settle.start();
}
