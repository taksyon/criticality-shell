// plugin/src/cellsheet.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "excelfile.h"

#include <QFileSystemWatcher>
#include <QHash>
#include <QList>
#include <QObject>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// A spreadsheet: its cells, their formulas worked out, undo, and the CSV
// file it is of (services/Spreadsheet.qml; CellGrid draws it).
//
// A cell holds what was typed (`raw`), which is what the file has; what it
// `shown`s is that, or a formula's value. Rows and columns count from 0.
// Every change goes through one step that can be undone, and `dirty` is
// whether the sheet is another than was read or saved, so undoing back to
// there is clean again.
//
// Formulas are worked out when somebody asks for their value, the cells
// they read first, on a stack kept here: never by recursion, and never for
// longer than a slice at a time. What is not done by then is shown as "…"
// and goes on from a timer; `revision` goes up when there is something new
// to show. A change makes stale only what reads the cell, however far on.
//
// A file is read on a worker thread and saved whole, through a file beside
// it. One that could not be read is `locked`: nothing is typed in or
// written over it. One changed by another program is read again, unless
// there are changes here: then `outside` says so, and the first save()
// only `warned`s.
//
// An Excel file (`excel`) is only looked at: a sheet of it is shown as
// Excel saved it, nothing in it can be changed, and neither save() nor
// saveAs() nor exportTo() ever writes to one. detach() makes a new sheet of
// what is shown, of no file; exportTo() puts the sheet in a new Excel file.
class CellSheet : public QObject, private criticality::cells::Source
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString path READ path NOTIFY fileChanged)
    // being read
    Q_PROPERTY(bool loading READ loading NOTIFY fileChanged)
    Q_PROPERTY(bool missing READ missing NOTIFY fileChanged)
    Q_PROPERTY(bool locked READ locked NOTIFY fileChanged)
    // why it could not be read or written
    Q_PROPERTY(QString fault READ fault NOTIFY fileChanged)
    Q_PROPERTY(bool outside READ outside NOTIFY fileChanged)
    Q_PROPERTY(bool warned READ warned NOTIFY fileChanged)
    Q_PROPERTY(QString separator READ separator NOTIFY fileChanged)
    // an Excel file, read only here
    Q_PROPERTY(bool excel READ excel NOTIFY fileChanged)
    // the names of its sheets, and which of them this is
    Q_PROPERTY(QStringList sheets READ sheets NOTIFY fileChanged)
    Q_PROPERTY(int sheetAt READ sheetAt NOTIFY fileChanged)
    // its formulas, and how many can't be worked out here as Excel did
    Q_PROPERTY(int formulas READ formulas NOTIFY fileChanged)
    Q_PROPERTY(int fixed READ fixed NOTIFY fileChanged)
    // a new Excel file is being written
    Q_PROPERTY(bool exporting READ exporting NOTIFY fileChanged)
    Q_PROPERTY(bool dirty READ dirty NOTIFY revisionChanged)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY revisionChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY revisionChanged)
    // formulas are still being worked out
    Q_PROPERTY(bool working READ working NOTIFY revisionChanged)
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    // what there is to show: what is used, and room round it
    Q_PROPERTY(int rowCount READ rowCount NOTIFY shapeChanged)
    Q_PROPERTY(int columnCount READ columnCount NOTIFY shapeChanged)
    Q_PROPERTY(int usedRows READ usedRows NOTIFY shapeChanged)
    Q_PROPERTY(int usedColumns READ usedColumns NOTIFY shapeChanged)

public:
    // what a cell's text is, for how it is drawn
    enum Look { Nothing, Text, Number, Boolean, Error, Waiting };
    Q_ENUM(Look)

    explicit CellSheet(QObject *parent = nullptr);
    ~CellSheet() override;

    QString path() const { return m_path; }
    bool loading() const { return m_loading; }
    bool missing() const { return m_missing; }
    bool locked() const { return m_locked; }
    QString fault() const { return m_fault; }
    bool outside() const { return m_outside; }
    bool warned() const { return m_warned; }
    QString separator() const { return QString(m_manner.separator); }
    bool excel() const { return m_excel; }
    QStringList sheets() const { return m_sheets; }
    int sheetAt() const { return m_sheetAt; }
    int formulas() const { return m_formulaCount; }
    int fixed() const { return m_fixed; }
    bool exporting() const { return m_exporting; }
    bool dirty() const { return m_undoneTo != m_savedAt; }
    bool canUndo() const { return !m_undo.isEmpty(); }
    bool canRedo() const { return !m_redo.isEmpty(); }
    bool working() const { return !m_stack.empty() || !m_wanted.isEmpty(); }
    int revision() const { return m_revision; }
    int rowCount() const { return m_rowCount; }
    int columnCount() const { return m_columnCount; }
    int usedRows() const { return int(m_rows.size()); }
    int usedColumns() const { return m_usedColumns; }

    // ---- the file ----
    // read a file in place of what is here ("": an empty sheet of no
    // file); of an Excel file, one of its sheets
    Q_INVOKABLE void open(const QString &path, int sheet = 0);
    // the same, and then what was typed in it and not saved (draft())
    Q_INVOKABLE void resume(const QString &path, const QString &draft);
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool saveAs(const QString &path);
    // the file's own again, what was done here gone
    Q_INVOKABLE void revert();
    // an Excel file's sheet made a new one, to be changed and saved
    // elsewhere: `fixed` formulas become the values they show
    Q_INVOKABLE bool detach();
    // The sheet into a new Excel file, on a worker thread: `exported` says
    // when. Not over a file that is there.
    Q_INVOKABLE bool exportTo(const QString &path);
    // the sheet as text, for keeping; null when over `most` characters
    Q_INVOKABLE QVariant draft(int most) const;

    // ---- cells ----
    Q_INVOKABLE QString raw(int row, int column) const;
    Q_INVOKABLE QString shown(int row, int column);
    Q_INVOKABLE Look look(int row, int column);
    Q_INVOKABLE bool isFormula(int row, int column) const;
    // a formula that shows what Excel saved, not worked out here
    Q_INVOKABLE bool isFixed(int row, int column) const;
    Q_INVOKABLE bool put(int row, int column, const QString &text);
    Q_INVOKABLE bool clear(int r0, int c0, int r1, int c1);
    // the first row's (or column's) cells through the rest of the block
    Q_INVOKABLE bool fill(int r0, int c0, int r1, int c1, bool down);
    Q_INVOKABLE bool insertRows(int at, int n);
    Q_INVOKABLE bool insertColumns(int at, int n);
    Q_INVOKABLE bool removeRows(int at, int n);
    Q_INVOKABLE bool removeColumns(int at, int n);
    // The block for the clipboard: what it shows, tabs between. paste() of
    // that same text puts the formulas themselves, their references moved
    // along (as they were, after a cut).
    Q_INVOKABLE QString copy(int r0, int c0, int r1, int c1, bool cut);
    // into a block, over and over where it is a multiple of what is
    // pasted; the block it took ([r0, c0, r1, c1]), or empty
    Q_INVOKABLE QList<int> paste(const QString &text, int r0, int c0, int r1, int c1);
    Q_INVOKABLE void undo();
    Q_INVOKABLE void redo();

    // ---- about them ----
    // { cells, numbers, sum, average, least, most, working }
    Q_INVOKABLE QVariantMap summary(int r0, int c0, int r1, int c1);
    // where Ctrl and an arrow goes from a cell: [row, column]
    Q_INVOKABLE QList<int> edge(int row, int column, int down, int right) const;
    // room for a cell to stand on
    Q_INVOKABLE void reach(int row, int column);
    Q_INVOKABLE static QString cellName(int row, int column);
    Q_INVOKABLE static QString columnName(int column);
    // "B12": [row, column], or empty
    Q_INVOKABLE static QList<int> cellOf(const QString &name);

    // ---- widths, in characters ----
    Q_INVOKABLE qreal widthOf(int column) const { return m_widths.value(column, kWidth); }
    Q_INVOKABLE void setWidth(int column, qreal characters);
    // as wide as what the column shows
    Q_INVOKABLE void fit(int column);
    // those set by hand: { "2": 20 }
    Q_INVOKABLE QVariantMap widths() const;
    Q_INVOKABLE void setWidths(const QVariantMap &widths);

Q_SIGNALS:
    void fileChanged();
    void revisionChanged();
    void shapeChanged();
    void widthsChanged();
    // a file was read (or was not there, or could not be)
    void opened();
    // a change was undone or done again: where
    void went(int r0, int c0, int r1, int c1);
    // something asked for was not done, and why
    void refused(const QString &why);
    // a new Excel file was written, or why not
    void exported(const QString &path, const QString &why);

private:
    using Cell = criticality::cells::Cell;
    using FormulaCell = criticality::cells::FormulaCell;
    using Value = criticality::cells::Value;
    static constexpr qreal kWidth = 12;

    struct Change
    {
        int row, column;
        QString before, after;
    };
    // cells changed, then rows or columns put in (n > 0) or taken out,
    // then cells changed as they stand after that
    struct Step
    {
        QList<Change> first;
        bool rows = true;
        int at = 0, n = 0;
        QList<Change> then;
        quint64 id = 0;
        QList<int> where;
    };
    struct Place
    {
        int row, column;
        FormulaCell *cell;
    };
    // a formula being worked out, and how far through its areas
    struct Frame
    {
        Place place;
        qsizetype area = 0;
        int row = -1, column = 0;
    };

    // Source
    Value at(int row, int column) const override;
    int rows() const override { return int(m_rows.size()); }
    int columns() const override { return m_usedColumns; }

    const Cell *cell(int row, int column) const;
    static quint64 key(int row, int column) { return quint64(row) << 32 | quint32(column); }

    void begin(const QString &path);
    void take(criticality::cells::FileRead &got);
    void emptied();
    bool write(const QString &path);
    void watch();
    void looked();

    bool refuse(const QString &why);
    // make a change, unless there is no room for it
    bool commit(Step step);
    void apply(const Step &step, bool forward);
    void set(const QList<Change> &changes, bool forward);
    void shift(bool rows, int at, int n);
    bool alter(bool rows, int at, int n);
    void settleShape();
    void bump();
    void cycle(const FormulaCell *from);
    bool finish(int ms);

    void index();
    void stale(const QList<Change> &cells);
    void staleAll();
    void unwind();
    bool ready(int row, int column);
    void later();
    bool work(int ms);
    void workOn();

    criticality::cells::Rows m_rows;
    qint64 m_slots = 0;
    int m_usedColumns = 0;
    int m_rowCount = 0, m_columnCount = 0;
    int m_reachRow = 0, m_reachColumn = 0;
    QHash<int, qreal> m_widths;

    QString m_path;
    criticality::cells::Manner m_manner;
    criticality::cells::Stamp m_stamp;
    QString m_fault;
    bool m_loading = false, m_missing = false, m_locked = false, m_outside = false, m_warned = false;
    bool m_excel = false, m_exporting = false;
    QStringList m_sheets;
    int m_sheetAt = 0, m_formulaCount = 0, m_fixed = 0;
    int m_turn = 0;
    QString m_draft;
    bool m_hasDraft = false;
    QFileSystemWatcher m_watcher;
    QTimer m_look;

    QList<Step> m_undo, m_redo;
    qint64 m_kept = 0;
    // The step the sheet stands at, the one it was read or saved at (0:
    // none, it is on no file as it is) and the one under the oldest kept.
    quint64 m_steps = 0, m_undoneTo = 0, m_savedAt = 0, m_base = 0;
    int m_revision = 0;

    // what reads what, made again when a formula came or went
    bool m_indexed = false;
    std::vector<Place> m_formulas;
    QMultiHash<quint64, int> m_readers;
    struct Reader
    {
        criticality::cells::Area area;
        int formula;
    };
    std::vector<Reader> m_blocks;
    qint64 m_text = 0;

    std::vector<Frame> m_stack;
    QList<quint64> m_wanted;
    QTimer m_go;
    bool m_spent = false;
    int m_slices = 0;

    // the block last copied, and the text the clipboard has of it
    QString m_clip;
    QList<QStringList> m_clipCells;
    int m_clipRow = 0, m_clipColumn = 0;
    bool m_clipCut = false;
};
