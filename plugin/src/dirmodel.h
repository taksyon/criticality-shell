// plugin/src/dirmodel.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QHash>
#include <QList>
#include <QSocketNotifier>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <memory>

// One directory, for the file manager's panes (modules/files/FilePane.qml).
//
// `path` is a plain path, never a URL: a folder called "a#b" or "100%20"
// is read as it is named. The reading (readdir and an lstat per entry),
// the sorting and the filtering all happen on a worker thread, so a folder
// of tens of thousands of entries, or one on a mount that has stopped
// answering, never holds up the shell; `status` says where it has got to:
//   "reading"  the first listing of this path is still coming
//   "ready"
//   "denied"   no permission to read it
//   "missing"  nothing at this path (`nearest` is the closest folder above
//              that is there)
//   "notdir"   a file, not a folder
//   "error"    anything else; `error` has the kernel's words
//
// Every entry is listed: a broken link (`broken`), a link (`link`, with
// `linkTarget`; `dir` and `size` are the target's), fifos, sockets and
// devices (`special`), and names that are not UTF-8 (fileutil.h; `odd`).
// Names sort in natural order, without regard to case ("file2" before
// "file10").
//
// The directory is watched (inotify); a change is read again 150 ms later
// and applied as rows put in, taken out and changed, so a view keeps its
// place. A change of sort, filter or path resets the rows.
//
// The path "trash:" lists what is in the trash (the home trash and those
// of mounted volumes): `name` is the name it had, `origin` where it was,
// `deleted` when it went, and `path` the file in the trash.
struct DirEntry
{
    QString name;
    QString path;
    QString suffix;
    QString linkTarget;
    QString origin;
    qint64 size = 0;
    qint64 mtime = 0;
    qint64 deleted = 0;
    quint32 mode = 0;
    bool dir = false;
    bool link = false;
    bool broken = false;
    bool hidden = false;
    bool special = false;
    bool exec = false;
    bool odd = false;

    bool same(const DirEntry &o) const
    {
        return size == o.size && mtime == o.mtime && mode == o.mode && dir == o.dir && link == o.link && broken == o.broken
            && linkTarget == o.linkTarget && origin == o.origin && deleted == o.deleted;
    }
};

class DirModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY optionsChanged)
    // "name" | "size" | "time" | "type"
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY optionsChanged)
    Q_PROPERTY(bool reversed READ reversed WRITE setReversed NOTIFY optionsChanged)
    Q_PROPERTY(bool foldersFirst READ foldersFirst WRITE setFoldersFirst NOTIFY optionsChanged)
    // only names holding this, whatever the case
    Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY optionsChanged)
    // only files of these kinds (folders always): name patterns ("*.png",
    // whatever the case) and MIME types ("text/plain", "image/*"); empty for
    // every file. The file picker's (modules/picker)
    Q_PROPERTY(QStringList kinds READ kinds WRITE setKinds NOTIFY optionsChanged)
    // folders alone, no files
    Q_PROPERTY(bool foldersOnly READ foldersOnly WRITE setFoldersOnly NOTIFY optionsChanged)
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    Q_PROPERTY(QString error READ error NOTIFY statusChanged)
    Q_PROPERTY(QString nearest READ nearest NOTIFY statusChanged)
    // a listing, a sort or a filter is on its way
    Q_PROPERTY(bool working READ working NOTIFY workingChanged)
    // entries read so far, while reading
    Q_PROPERTY(int seen READ seen NOTIFY seenChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    // everything in the directory, hidden and filtered out included
    Q_PROPERTY(int total READ total NOTIFY countChanged)
    // bytes on the volume, -1 until known
    Q_PROPERTY(double spaceFree READ spaceFree NOTIFY spaceChanged)
    Q_PROPERTY(double spaceTotal READ spaceTotal NOTIFY spaceChanged)
    // bumped each time the rows have changed, however they did
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    enum Roles {
        NameRole = Qt::UserRole + 1,
        RawRole,
        PathRole,
        DirRole,
        SizeRole,
        TimeRole,
        SuffixRole,
        LinkRole,
        LinkTargetRole,
        BrokenRole,
        HiddenRole,
        SpecialRole,
        ExecRole,
        OriginRole,
        DeletedRole,
        OddRole,
    };

    explicit DirModel(QObject *parent = nullptr);
    ~DirModel() override;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString path() const { return m_path; }
    void setPath(const QString &p);
    bool showHidden() const { return m_hidden; }
    void setShowHidden(bool v);
    QString sortBy() const { return m_sortBy; }
    void setSortBy(const QString &v);
    bool reversed() const { return m_reversed; }
    void setReversed(bool v);
    bool foldersFirst() const { return m_foldersFirst; }
    void setFoldersFirst(bool v);
    QString filter() const { return m_filter; }
    void setFilter(const QString &v);
    QStringList kinds() const { return m_kinds; }
    void setKinds(const QStringList &v);
    bool foldersOnly() const { return m_foldersOnly; }
    void setFoldersOnly(bool v);
    QString status() const { return m_status; }
    QString error() const { return m_error; }
    QString nearest() const { return m_nearest; }
    bool working() const { return m_working; }
    int seen() const;
    int count() const { return int(m_rows.size()); }
    int total() const { return int(m_all.size()); }
    double spaceFree() const { return m_free; }
    double spaceTotal() const { return m_total; }
    int revision() const { return m_revision; }

    // a row as a map (the roles by name), {} past the end
    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE int indexOfPath(const QString &path) const;
    Q_INVOKABLE int indexOfName(const QString &name) const;
    // is the name taken, hidden or filtered out or not
    Q_INVOKABLE bool has(const QString &name) const;
    Q_INVOKABLE QStringList paths() const;
    // would `kinds` and `foldersOnly` list this name (by the name alone):
    // for what a search of the folders under this one found
    Q_INVOKABLE bool takes(const QString &name, bool dir) const;
    // { files, folders, bytes } of the rows with these paths
    Q_INVOKABLE QVariantMap tally(const QStringList &paths) const;
    // names beginning with prefix, whatever the case: for completing a
    // typed path
    Q_INVOKABLE QStringList completions(const QString &prefix, bool dirsOnly) const;
    // the next row from `from` (going by `step`, wrapping) whose name holds
    // `text`; -1 if none
    Q_INVOKABLE int findNext(const QString &text, int from, int step) const;
    Q_INVOKABLE void refresh();

    struct Shared
    {
        std::atomic<bool> cancel{false};
        std::atomic<int> seen{0};
    };
    struct Result;

Q_SIGNALS:
    void pathChanged();
    void optionsChanged();
    void statusChanged();
    void workingChanged();
    void seenChanged();
    void countChanged();
    void spaceChanged();
    void revisionChanged();
    // the rows were reset (a new path, sort or filter), not patched
    void rowsReset();

private:
    void request(bool reread);
    void apply(const Result &r);
    void patch(const QList<DirEntry> &rows);
    void reindex();
    void watch();
    void unwatch();
    void drain();
    QVariant value(const DirEntry &e, int role) const;

    QString m_path;
    bool m_hidden = false;
    QString m_sortBy = QStringLiteral("name");
    bool m_reversed = false;
    bool m_foldersFirst = true;
    QString m_filter;
    QStringList m_kinds;
    bool m_foldersOnly = false;
    QString m_status = QStringLiteral("ready");
    QString m_error;
    QString m_nearest;
    bool m_working = false;
    double m_free = -1;
    double m_total = -1;
    int m_revision = 0;

    QList<DirEntry> m_all;
    QList<DirEntry> m_rows;
    QHash<QString, int> m_index;
    // the path the rows are of: a patch only applies to the same one
    QString m_shownPath;
    bool m_resetNext = true;

    quint64 m_gen = 0;
    std::shared_ptr<Shared> m_shared;
    bool m_again = false;
    QTimer m_settle;
    QTimer m_progress;
    int m_inotify = -1;
    int m_wd = -1;
    QSocketNotifier *m_notifier = nullptr;
};
