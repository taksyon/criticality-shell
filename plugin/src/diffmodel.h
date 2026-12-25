// plugin/src/diffmodel.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QAbstractListModel>
#include <QList>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <memory>
#include <vector>

// Two files compared, or one file against a git revision, as rows for the
// channel check (modules/diff, services/ChannelCheck.qml).
//
// git does the comparing (`git diff --no-index` for two paths, `git diff
// <revision> -- <file>` for one file in a work tree, both with the whole
// file as context); the run, the parsing, the pairing of removed lines
// with added ones and the word marks inside each pair all happen on a
// worker thread, so a file of a million lines costs the GUI thread one
// model reset. Neither file is ever written.
//
// Inputs: `left`, `right` (paths; `right` empty means `left` against
// `revision` in its repository, HEAD when that is empty too), `unified`
// (one column, removed lines over added ones, instead of two side by
// side), `active` (nothing runs, and the rows are dropped, while false).
//
// Rows (roles): `kind` "same" | "change" (a removed line paired with an
// added one) | "del" | "add" | "file" (a file's title, when the paths
// were folders) | "note" (binary files, a mode change), `leftNo` and
// `rightNo` (1-based, 0 for none), `leftText`, `rightText` (tabs
// expanded to four-column stops, so a column is a character), and
// `leftMarks`, `rightMarks`: the changed words of a pair, flat as
// [start, length, start, length, ...] in characters of the text.
//
// `status` "idle" | "working" | "ready" | "same" (no difference) |
// "error" (`error` says what). `changeCount` is the number of change
// blocks; nextChange(row, +1/-1) gives the first row of the next or the
// one before, changeAt(row) the block a row is in or after (0-based, -1
// before the first). `overview` is at most 400 { at, len, kind } spans,
// as fractions of the rows, for a strip beside the view.
class DiffModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString left READ left WRITE setLeft NOTIFY inputChanged)
    Q_PROPERTY(QString right READ right WRITE setRight NOTIFY inputChanged)
    Q_PROPERTY(QString revision READ revision WRITE setRevision NOTIFY inputChanged)
    Q_PROPERTY(bool unified READ unified WRITE setUnified NOTIFY unifiedChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QString status READ status NOTIFY resultChanged)
    Q_PROPERTY(QString error READ error NOTIFY resultChanged)
    Q_PROPERTY(QString leftTitle READ leftTitle NOTIFY resultChanged)
    Q_PROPERTY(QString rightTitle READ rightTitle NOTIFY resultChanged)
    Q_PROPERTY(int added READ added NOTIFY resultChanged)
    Q_PROPERTY(int removed READ removed NOTIFY resultChanged)
    Q_PROPERTY(int changeCount READ changeCount NOTIFY rowsChanged)
    Q_PROPERTY(int rows READ rowCountProp NOTIFY rowsChanged)
    Q_PROPERTY(QVariantList overview READ overview NOTIFY rowsChanged)
    // how many results have landed (the rig waits on it)
    Q_PROPERTY(int reads READ reads NOTIFY resultChanged)

public:
    enum Kind : quint8 { Same, Change, Del, Add, File, Note };
    enum Role { KindRole = Qt::UserRole + 1, LeftNoRole, RightNoRole, LeftTextRole, RightTextRole, LeftMarksRole, RightMarksRole };

    struct Row
    {
        Kind kind = Same;
        int lno = 0;
        int rno = 0;
        QString l;
        QString r;
        QList<int> lm;
        QList<int> rm;
    };

    explicit DiffModel(QObject *parent = nullptr);
    ~DiffModel() override;

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString left() const { return m_left; }
    QString right() const { return m_right; }
    QString revision() const { return m_revision; }
    bool unified() const { return m_unified; }
    bool active() const { return m_active; }
    void setLeft(const QString &v);
    void setRight(const QString &v);
    void setRevision(const QString &v);
    void setUnified(bool v);
    void setActive(bool v);

    QString status() const { return m_status; }
    QString error() const { return m_error; }
    QString leftTitle() const { return m_leftTitle; }
    QString rightTitle() const { return m_rightTitle; }
    int added() const { return m_added; }
    int removed() const { return m_removed; }
    int changeCount() const { return int(shownStarts().size()); }
    int rowCountProp() const { return int(shown().size()); }
    QVariantList overview() const;
    int reads() const { return m_reads; }

    // compare again (the files may have changed)
    Q_INVOKABLE void reload();
    Q_INVOKABLE int nextChange(int row, int direction) const;
    Q_INVOKABLE int changeAt(int row) const;
    // one row's roles by name, for a script or the rig
    Q_INVOKABLE QVariantMap rowAt(int row) const;

    struct Result
    {
        quint64 gen = 0;
        QString status;
        QString error;
        QString leftTitle;
        QString rightTitle;
        int added = 0;
        int removed = 0;
        std::vector<Row> split;
        std::vector<Row> one;
        std::vector<int> splitStarts;
        std::vector<int> oneStarts;
    };

Q_SIGNALS:
    void inputChanged();
    void unifiedChanged();
    void activeChanged();
    void resultChanged();
    void rowsChanged();

private:
    void schedule();
    void request();
    void apply(Result &&r);
    void clear();
    const std::vector<Row> &shown() const { return m_unified ? m_one : m_split; }
    const std::vector<int> &shownStarts() const { return m_unified ? m_oneStarts : m_splitStarts; }

    QString m_left;
    QString m_right;
    QString m_revision;
    bool m_unified = false;
    bool m_active = false;

    QString m_status = QStringLiteral("idle");
    QString m_error;
    QString m_leftTitle;
    QString m_rightTitle;
    int m_added = 0;
    int m_removed = 0;
    int m_reads = 0;
    std::vector<Row> m_split;
    std::vector<Row> m_one;
    std::vector<int> m_splitStarts;
    std::vector<int> m_oneStarts;

    quint64 m_gen = 0;
    std::shared_ptr<std::atomic_bool> m_cancel;
    QTimer m_soon;
};
