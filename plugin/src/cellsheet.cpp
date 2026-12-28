// plugin/src/cellsheet.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "cellsheet.h"

#include "fileutil.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QPointer>
#include <QSaveFile>
#include <QThreadPool>

#include <algorithm>
#include <memory>
#include <optional>

using namespace criticality;

namespace {

constexpr int kSlice = 8;           // ms of working out at a time
constexpr int kAtOnce = 12;         // ms of it for somebody who asks
constexpr int kUndoSteps = 200;
constexpr qint64 kUndoCells = 2'000'000;
constexpr qint64 kFollowed = 5'000'000; // looks for a change's readers
constexpr qint64 kHeldText = 32 * 1024 * 1024;

const QString kLooked = QStringLiteral("an Excel file is only looked at here: EDIT A COPY makes a sheet of it to change");

bool tabbed(const QString &path)
{
    return path.endsWith(QLatin1StringView(".tsv"), Qt::CaseInsensitive) || path.endsWith(QLatin1StringView(".tab"), Qt::CaseInsensitive);
}

} // namespace

CellSheet::CellSheet(QObject *parent)
    : QObject(parent)
{
    m_go.setSingleShot(true);
    m_go.setInterval(4);
    connect(&m_go, &QTimer::timeout, this, &CellSheet::workOn);
    // (a program that writes a file anew takes a moment over it)
    m_look.setSingleShot(true);
    m_look.setInterval(200);
    connect(&m_look, &QTimer::timeout, this, &CellSheet::looked);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, &m_look, qOverload<>(&QTimer::start));
    emptied();
}

CellSheet::~CellSheet() = default;

void CellSheet::bump()
{
    ++m_revision;
    Q_EMIT revisionChanged();
}

bool CellSheet::refuse(const QString &why)
{
    Q_EMIT refused(why);
    return false;
}

// ---- the file ---------------------------------------------------------------

void CellSheet::emptied()
{
    unwind();
    m_wanted.clear();
    m_rows.clear();
    m_undo.clear();
    m_redo.clear();
    m_kept = 0;
    m_base = m_undoneTo = m_savedAt = ++m_steps;
    m_indexed = false;
    m_manner = {};
    m_manner.separator = tabbed(m_path) ? QChar(u'\t') : QChar(u',');
    m_reachRow = m_reachColumn = 0;
    m_fault.clear();
    m_missing = m_locked = m_outside = m_warned = m_excel = false;
    m_sheets.clear();
    m_formulaCount = m_fixed = 0;
    settleShape();
}

void CellSheet::open(const QString &path, int sheet)
{
    m_sheetAt = std::max(0, sheet);
    m_draft.clear();
    m_hasDraft = false;
    m_widths.clear();
    begin(path);
}

void CellSheet::resume(const QString &path, const QString &draft)
{
    m_sheetAt = 0;
    m_draft = draft;
    m_hasDraft = true;
    m_widths.clear();
    begin(path);
}

void CellSheet::begin(const QString &path)
{
    if (!m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    m_look.stop();
    m_path = path;
    m_loading = true;
    const int turn = ++m_turn;
    if (path.isEmpty()) {
        cells::FileRead none;
        take(none);
        return;
    }
    Q_EMIT fileChanged();
    const QPointer<CellSheet> self(this);
    fileutil::pool()->start([self, turn, path, sheet = m_sheetAt] {
        auto got = std::make_shared<cells::FileRead>(cells::readFile(path, sheet));
        QMetaObject::invokeMethod(qApp, [self, turn, got] {
            if (self && self->m_turn == turn)
                self->take(*got);
        });
    });
}

void CellSheet::take(cells::FileRead &got)
{
    emptied();
    m_loading = false;
    m_missing = got.missing;
    m_fault = got.fault;
    m_locked = !got.fault.isEmpty();
    m_stamp = got.stamp;
    m_excel = got.excel;
    m_sheets = got.sheets;
    m_sheetAt = got.sheet;
    m_formulaCount = got.formulas;
    m_fixed = got.fixed;
    m_rows = std::move(got.rows);
    // (one with nothing in it is written as a new one is)
    if (!m_rows.empty() && !m_excel)
        m_manner = got.manner;
    if (m_hasDraft && !m_locked && !m_excel) {
        cells::Rows rows;
        cells::Manner manner;
        if (cells::readRows(m_draft, m_manner.separator, &rows, &manner)) {
            m_rows = std::move(rows);
            m_savedAt = 0;
        }
    }
    m_draft.clear();
    m_hasDraft = false;
    settleShape();
    if (m_widths.isEmpty()) {
        m_widths = got.widths;
        for (int c = 0; c < m_usedColumns; ++c) {
            if (m_widths.contains(c))
                continue;
            qsizetype most = 0;
            for (size_t r = 0; r < std::min<size_t>(m_rows.size(), 200); ++r) {
                if (const Cell *it = cell(int(r), c); it && !it->formula)
                    most = std::max(most, it->raw.size());
            }
            if (most + 2 > kWidth)
                m_widths.insert(c, std::min<qreal>(qreal(most) + 2, 40));
        }
    }
    watch();
    Q_EMIT fileChanged();
    Q_EMIT widthsChanged();
    bump();
    Q_EMIT opened();
}

void CellSheet::watch()
{
    if (!m_path.isEmpty() && !m_missing && !m_watcher.files().contains(m_path))
        m_watcher.addPath(m_path);
}

// The file was touched: by this sheet's own save, or by somebody.
void CellSheet::looked()
{
    if (m_path.isEmpty() || m_loading)
        return;
    const cells::Stamp now = cells::stampOf(m_path);
    if (now == m_stamp) {
        watch();
        return;
    }
    if (now.size < 0) {
        // gone: what is here is on no file, and SAVE makes it again
        m_missing = true;
        m_stamp = now;
        if (!m_rows.empty())
            m_savedAt = 0;
        Q_EMIT fileChanged();
        bump();
        return;
    }
    if (dirty()) {
        m_outside = true;
        m_warned = false;
        m_missing = false;
        m_stamp = now;
        watch();
        Q_EMIT fileChanged();
        return;
    }
    begin(m_path);
}

void CellSheet::revert()
{
    m_hasDraft = false;
    begin(m_path);
}

bool CellSheet::save()
{
    if (m_excel)
        return refuse(kLooked);
    if (m_path.isEmpty() || m_locked || m_loading)
        return false;
    if (m_outside && !m_warned) {
        m_warned = true;
        Q_EMIT fileChanged();
        return false;
    }
    return write(m_path);
}

bool CellSheet::saveAs(const QString &path)
{
    if (m_excel)
        return refuse(kLooked);
    if (path.isEmpty() || m_locked || m_loading)
        return false;
    // (text under an Excel file's name is no Excel file)
    if (cells::endsAsBook(path))
        return refuse(QStringLiteral("that is an Excel file's name: give it one that ends in .csv"));
    const cells::Manner before = m_manner;
    if (tabbed(path))
        m_manner.separator = u'\t';
    else if (m_manner.separator == u'\t')
        m_manner.separator = u',';
    if (!write(path)) {
        m_manner = before;
        return false;
    }
    return true;
}

bool CellSheet::write(const QString &path)
{
    const auto failed = [this](const QString &why) {
        m_fault = QStringLiteral("can't write: ") + why;
        Q_EMIT fileChanged();
        return false;
    };
    const QFileInfo info(path);
    // (asked once: after the write there is a file whatever there was)
    const bool existed = info.exists();
    if (existed && !info.isFile())
        return failed(QStringLiteral("not a file"));
    if (existed && !info.isWritable())
        return failed(QStringLiteral("it is read only"));
    // (a link stays one: what it is to is written)
    const QString target = existed ? info.canonicalFilePath() : path;
    const QFile::Permissions mode = existed ? QFile::permissions(target) : QFile::Permissions();
    const QString text = cells::writeRows(m_rows, m_manner, cells::kMaxBytes);
    const QByteArray bytes = text.isNull() ? QByteArray() : cells::encoded(text, &m_manner);
    if (text.isNull() || bytes.size() > cells::kMaxBytes)
        return failed(QStringLiteral("over %1 MiB, more than could be read again").arg(cells::kMaxBytes / 1048576));
    QSaveFile out(target);
    if (!out.open(QIODevice::WriteOnly) || out.write(bytes) != bytes.size() || !out.commit())
        return failed(out.errorString());
    if (existed && QFile::permissions(target) != mode)
        QFile::setPermissions(target, mode);
    if (path != m_path && !m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    m_path = path;
    m_stamp = cells::stampOf(path);
    m_fault.clear();
    m_missing = m_outside = m_warned = false;
    m_savedAt = m_undoneTo;
    watch();
    Q_EMIT fileChanged();
    bump();
    return true;
}

bool CellSheet::detach()
{
    if (!m_excel || m_locked || m_loading)
        return false;
    unwind();
    m_wanted.clear();
    for (cells::Row &row : m_rows) {
        for (Cell &c : row) {
            if (c.formula && c.formula->fixed)
                c = Cell(cells::typed(c.formula->value));
        }
    }
    m_indexed = false;
    staleAll();
    if (!m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    m_look.stop();
    ++m_turn;
    m_path.clear();
    m_stamp = {};
    m_manner = {};
    m_excel = false;
    m_sheets.clear();
    m_sheetAt = m_formulaCount = m_fixed = 0;
    m_undo.clear();
    m_redo.clear();
    m_kept = 0;
    m_base = m_undoneTo = ++m_steps;
    m_savedAt = 0; // (on no file)
    settleShape();
    Q_EMIT fileChanged();
    bump();
    return true;
}

bool CellSheet::exportTo(const QString &path)
{
    if (m_excel)
        return refuse(kLooked);
    if (path.isEmpty() || m_locked || m_loading || m_exporting)
        return false;
    const QString there = QStringLiteral("there is a file of that name, and an Excel file is never written over");
    if (QFileInfo::exists(path) || QFileInfo(path).isSymLink())
        return refuse(there);
    // (what is not worked out by then, Excel works out as it opens it)
    index();
    for (const Place &p : m_formulas)
        ready(p.row, p.column);
    finish(300);
    QList<cells::BookCell> all;
    all.reserve(m_slots);
    for (size_t r = 0; r < m_rows.size(); ++r) {
        for (size_t c = 0; c < m_rows[r].size(); ++c) {
            const Cell &it = m_rows[r][c];
            if (it.raw.isEmpty())
                continue;
            const bool known = it.formula && it.formula->state == FormulaCell::Done;
            all << cells::BookCell{int(r), int(c), it.raw, known ? it.formula->value : Value(), known};
        }
    }
    m_exporting = true;
    Q_EMIT fileChanged();
    const QPointer<CellSheet> self(this);
    fileutil::pool()->start([self, path, there, all = std::move(all), widths = m_widths] {
        QString why;
        const QByteArray bytes = cells::writeBook(all, QFileInfo(path).completeBaseName(), widths, &why);
        if (why.isEmpty()) {
            // (made by this or not at all: never one that was there)
            QFile out(path);
            if (!out.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
                why = QFileInfo::exists(path) ? there : out.errorString();
            } else if (out.write(bytes) != bytes.size() || !out.flush()) {
                why = out.errorString();
                out.remove();
            }
        }
        QMetaObject::invokeMethod(qApp, [self, path, why] {
            if (!self)
                return;
            self->m_exporting = false;
            Q_EMIT self->fileChanged();
            Q_EMIT self->exported(path, why);
        });
    });
    return true;
}

QVariant CellSheet::draft(int most) const
{
    const QString text = cells::writeRows(m_rows, m_manner, most);
    return text.isNull() ? QVariant() : QVariant(text);
}

// ---- cells ------------------------------------------------------------------

const CellSheet::Cell *CellSheet::cell(int row, int column) const
{
    if (row < 0 || column < 0 || size_t(row) >= m_rows.size() || size_t(column) >= m_rows[size_t(row)].size())
        return nullptr;
    return &m_rows[size_t(row)][size_t(column)];
}

CellSheet::Value CellSheet::at(int row, int column) const
{
    const Cell *c = cell(row, column);
    return !c ? Value() : c->formula ? c->formula->value : c->literal();
}

QString CellSheet::raw(int row, int column) const
{
    const Cell *c = cell(row, column);
    return c ? c->raw : QString();
}

bool CellSheet::isFormula(int row, int column) const
{
    const Cell *c = cell(row, column);
    return c && c->formula;
}

bool CellSheet::isFixed(int row, int column) const
{
    const Cell *c = cell(row, column);
    return c && c->formula && c->formula->fixed;
}

QString CellSheet::shown(int row, int column)
{
    const Cell *c = cell(row, column);
    if (!c)
        return QString();
    if (!c->formula)
        return c->kind == Value::Text ? c->literal().s : c->raw;
    return ready(row, column) ? cells::written(c->formula->value) : QStringLiteral("…");
}

CellSheet::Look CellSheet::look(int row, int column)
{
    const Cell *c = cell(row, column);
    if (!c)
        return Nothing;
    if (c->formula && !ready(row, column))
        return Waiting;
    switch (c->formula ? c->formula->value.kind : c->kind) {
    case Value::Number:
        return Number;
    case Value::Text:
        return Text;
    case Value::Boolean:
        return Boolean;
    case Value::Error:
        return Error;
    default:
        return Nothing;
    }
}

// Every change comes through here: held to the room there is, made, and
// kept to be undone.
bool CellSheet::commit(Step step)
{
    if (m_loading)
        return refuse(QStringLiteral("the file is still being read"));
    if (m_locked)
        return refuse(QStringLiteral("the file was not read"));
    if (m_excel)
        return refuse(kLooked);
    const auto same = [](const Change &c) { return c.before == c.after; };
    step.first.removeIf(same);
    if (step.n == 0)
        step.then.clear();
    if (step.first.isEmpty() && step.n == 0)
        return true;

    // room: the places the rows would grow by, and the formulas put in
    QHash<int, int> ends;
    qint64 more = 0, formulas = 0;
    for (const Change &c : std::as_const(step.first)) {
        if (c.row < 0 || c.column < 0 || c.row >= cells::kMaxRows || c.column >= cells::kMaxColumns)
            return refuse(QStringLiteral("past the end of the sheet"));
        if (c.after.isEmpty())
            continue;
        int &end = ends[c.row];
        end = std::max(end, c.column + 1);
        formulas += c.after.startsWith(u'=') ? 1 : 0;
    }
    for (auto it = ends.cbegin(); it != ends.cend(); ++it)
        more += std::max<qint64>(0, it.value() - (size_t(it.key()) < m_rows.size() ? qint64(m_rows[size_t(it.key())].size()) : 0));
    if (step.n > 0 && !step.rows) {
        for (const auto &row : m_rows)
            more += row.size() > size_t(step.at) ? step.n : 0;
    }
    if (more > 0 && m_slots + more > cells::kMaxSlots)
        return refuse(QStringLiteral("more cells than a sheet holds here"));
    if (formulas > 0) {
        index();
        if (qint64(m_formulas.size()) + formulas > cells::kMaxFormulas)
            return refuse(QStringLiteral("more formulas than a sheet holds here"));
    }

    step.id = ++m_steps;
    apply(step, true);
    m_undoneTo = step.id;
    m_redo.clear();
    m_kept += step.first.size() + step.then.size();
    m_undo << std::move(step);
    while (m_undo.size() > 1 && (m_undo.size() > kUndoSteps || m_kept > kUndoCells)) {
        m_kept -= m_undo.first().first.size() + m_undo.first().then.size();
        m_base = m_undo.first().id;
        m_undo.removeFirst();
    }
    bump();
    return true;
}

void CellSheet::apply(const Step &step, bool forward)
{
    // (the cells being worked out may be about to go)
    unwind();
    const auto formula = [](const Change &c) { return c.before.startsWith(u'=') || c.after.startsWith(u'='); };
    const bool other = step.n != 0 || std::any_of(step.first.cbegin(), step.first.cend(), formula);
    if (other)
        m_indexed = false;
    set(forward ? step.first : step.then, forward);
    if (step.n != 0)
        shift(step.rows, step.at, forward ? step.n : -step.n);
    set(forward ? step.then : step.first, forward);
    settleShape();
    if (step.n != 0)
        staleAll();
    else
        stale(step.first);
}

void CellSheet::set(const QList<Change> &changes, bool forward)
{
    for (const Change &c : changes) {
        const QString &text = forward ? c.after : c.before;
        if (text.isEmpty() && !cell(c.row, c.column))
            continue;
        if (size_t(c.row) >= m_rows.size())
            m_rows.resize(size_t(c.row) + 1);
        cells::Row &row = m_rows[size_t(c.row)];
        if (size_t(c.column) >= row.size())
            row.resize(size_t(c.column) + 1);
        row[size_t(c.column)] = Cell(text);
    }
}

void CellSheet::shift(bool rows, int at, int n)
{
    const auto in = [at, n](auto &list) {
        const size_t from = size_t(at);
        if (from >= list.size())
            return;
        if (n < 0) {
            list.erase(list.begin() + at, list.begin() + std::min(at - n, int(list.size())));
            return;
        }
        // (made at the end and turned into place: a cell can't be copied)
        list.resize(list.size() + size_t(n));
        std::rotate(list.begin() + at, list.end() - n, list.end());
    };
    if (rows) {
        in(m_rows);
        return;
    }
    for (cells::Row &row : m_rows)
        in(row);
    // the widths go with their columns, and so does how wide the file is
    QHash<int, qreal> widths;
    for (auto it = m_widths.cbegin(); it != m_widths.cend(); ++it) {
        if (it.key() < at)
            widths.insert(it.key(), it.value());
        else if (n > 0 || it.key() >= at - n)
            widths.insert(it.key() + n, it.value());
    }
    m_widths = widths;
    if (m_manner.columns > at)
        m_manner.columns = std::max(at, m_manner.columns + n);
    Q_EMIT widthsChanged();
}

void CellSheet::settleShape()
{
    m_slots = 0;
    m_usedColumns = 0;
    for (cells::Row &row : m_rows) {
        while (!row.empty() && row.back().raw.isEmpty())
            row.pop_back();
        m_slots += qint64(row.size());
        m_usedColumns = std::max(m_usedColumns, int(row.size()));
    }
    while (!m_rows.empty() && m_rows.back().empty())
        m_rows.pop_back();
    m_rowCount = std::min(cells::kMaxRows, std::max({200, usedRows() + 50, m_reachRow + 20}));
    m_columnCount = std::min(cells::kMaxColumns, std::max({26, m_usedColumns + 4, m_reachColumn + 2}));
    Q_EMIT shapeChanged();
}

void CellSheet::reach(int row, int column)
{
    m_reachRow = std::clamp(row, m_reachRow, cells::kMaxRows - 1);
    m_reachColumn = std::clamp(column, m_reachColumn, cells::kMaxColumns - 1);
    if (m_reachRow + 1 <= m_rowCount && m_reachColumn + 1 <= m_columnCount)
        return;
    settleShape();
}

bool CellSheet::put(int row, int column, const QString &text)
{
    Step s;
    s.first << Change{row, column, raw(row, column), text};
    s.where = {row, column, row, column};
    return commit(std::move(s));
}

bool CellSheet::clear(int r0, int c0, int r1, int c1)
{
    Step s;
    s.where = {r0, c0, r1, c1};
    for (int r = std::max(0, r0); r <= std::min(r1, usedRows() - 1); ++r) {
        const int end = std::min(c1, int(m_rows[size_t(r)].size()) - 1);
        for (int c = std::max(0, c0); c <= end; ++c) {
            if (const QString was = raw(r, c); !was.isEmpty())
                s.first << Change{r, c, was, QString()};
        }
    }
    return commit(std::move(s));
}

bool CellSheet::fill(int r0, int c0, int r1, int c1, bool down)
{
    if (r0 < 0 || c0 < 0 || r1 < r0 || c1 < c0)
        return false;
    // (a whole column is filled as far as the sheet goes)
    r1 = std::min(r1, std::max(r0, m_rowCount - 1));
    c1 = std::min(c1, std::max(c0, m_columnCount - 1));
    if (qint64(r1 - r0 + 1) * (c1 - c0 + 1) > cells::kMaxSlots)
        return refuse(QStringLiteral("more cells than a sheet holds here"));
    Step s;
    s.where = {r0, c0, r1, c1};
    for (int r = down ? r0 + 1 : r0; r <= r1; ++r) {
        for (int c = down ? c0 : c0 + 1; c <= c1; ++c) {
            const QString from = down ? raw(r0, c) : raw(r, c0);
            s.first << Change{r, c, raw(r, c), cells::moved(from, down ? r - r0 : 0, down ? 0 : c - c0)};
        }
    }
    return commit(std::move(s));
}

bool CellSheet::alter(bool rows, int at, int n)
{
    const int most = rows ? cells::kMaxRows : cells::kMaxColumns, used = rows ? usedRows() : m_usedColumns;
    if (at < 0 || at >= most || n == 0)
        return false;
    if (n > 0 && (n > most || used + n > most))
        return refuse(QStringLiteral("past the end of the sheet"));
    // (past what is used there is nothing to take out)
    n = std::max(n, at - most);
    index();
    Step s;
    s.rows = rows;
    s.at = at;
    s.n = n;
    s.where = rows ? QList<int>{at, 0, at + std::abs(n) - 1, m_columnCount - 1} : QList<int>{0, at, m_rowCount - 1, at + std::abs(n) - 1};
    if (n < 0) {
        const int r0 = rows ? at : 0, c0 = rows ? 0 : at;
        const int r1 = std::min(rows ? at - n : usedRows(), usedRows()), c1 = std::min(rows ? m_usedColumns : at - n, m_usedColumns);
        for (int r = r0; r < r1; ++r) {
            for (int c = c0; c < c1; ++c) {
                if (const QString was = raw(r, c); !was.isEmpty())
                    s.first << Change{r, c, was, QString()};
            }
        }
    }
    for (const Place &f : m_formulas) {
        int row = f.row, column = f.column;
        int &i = rows ? row : column;
        if (n < 0 && i >= at && i < at - n)
            continue;
        i += i >= at ? n : 0;
        const QString before = raw(f.row, f.column), after = cells::shifted(before, rows, at, n);
        if (after != before)
            s.then << Change{row, column, before, after};
    }
    return commit(std::move(s));
}

bool CellSheet::insertRows(int at, int n)
{
    return n > 0 && alter(true, at, n);
}
bool CellSheet::insertColumns(int at, int n)
{
    return n > 0 && alter(false, at, n);
}
bool CellSheet::removeRows(int at, int n)
{
    return n > 0 && alter(true, at, -n);
}
bool CellSheet::removeColumns(int at, int n)
{
    return n > 0 && alter(false, at, -n);
}

QString CellSheet::copy(int r0, int c0, int r1, int c1, bool cut)
{
    r0 = std::max(0, r0);
    c0 = std::max(0, c0);
    r1 = std::max(r0, std::min(r1, usedRows() - 1));
    c1 = std::max(c0, std::min(c1, m_usedColumns - 1));
    // what is copied is what the formulas come to: wait for them
    for (int r = r0; r <= r1; ++r) {
        for (int c = c0; c <= c1; ++c)
            ready(r, c);
    }
    if (!finish(1500)) {
        refuse(QStringLiteral("the formulas are still being worked out"));
        return QString();
    }
    QString text;
    QList<QStringList> cellsOf;
    for (int r = r0; r <= r1; ++r) {
        QStringList row;
        for (int c = c0; c <= c1; ++c) {
            // (what is not worked out here goes as what it shows)
            row << (isFixed(r, c) ? cells::typed(at(r, c)) : raw(r, c));
            text += (c > c0 ? QStringLiteral("\t") : QString()) + cells::field(shown(r, c), u'\t');
        }
        cellsOf << row;
        if (r < r1)
            text += u'\n';
    }
    m_clip = text;
    m_clipCells = cellsOf;
    m_clipRow = r0;
    m_clipColumn = c0;
    m_clipCut = cut;
    return text;
}

QList<int> CellSheet::paste(const QString &text, int r0, int c0, int r1, int c1)
{
    if (text.isEmpty() || r0 < 0 || c0 < 0)
        return {};
    const bool own = !m_clipCells.isEmpty() && text == m_clip;
    QList<QStringList> from;
    if (own) {
        from = m_clipCells;
    } else {
        cells::Rows rows;
        cells::Manner manner;
        if (text.size() > cells::kMaxBytes || !cells::readRows(text, u'\t', &rows, &manner)) {
            refuse(QStringLiteral("more cells than a sheet holds here"));
            return {};
        }
        for (const cells::Row &r : rows) {
            QStringList row;
            for (const Cell &c : r)
                row << c.raw;
            from << row;
        }
    }
    qsizetype wide = 1;
    for (const QStringList &row : std::as_const(from))
        wide = std::max(wide, row.size());
    const qint64 h = from.size(), w = wide;
    if (h == 0)
        return {};
    const qint64 rows = r1 - r0 + 1, columns = c1 - c0 + 1;
    const bool over = rows > 0 && columns > 0 && rows % h == 0 && columns % w == 0;
    const qint64 down = over ? rows / h : 1, across = over ? columns / w : 1;
    if (h * w * down * across > cells::kMaxSlots) {
        refuse(QStringLiteral("more cells than a sheet holds here"));
        return {};
    }
    Step s;
    s.where = {r0, c0, int(r0 + h * down - 1), int(c0 + w * across - 1)};
    for (qint64 r = 0; r < h * down; ++r) {
        const QStringList &row = from.at(r % h);
        for (qint64 c = 0; c < w * across; ++c) {
            const int toRow = int(r0 + r), toColumn = int(c0 + c);
            QString cellText = row.value(c % w);
            if (own && !m_clipCut)
                cellText = cells::moved(cellText, toRow - m_clipRow - int(r % h), toColumn - m_clipColumn - int(c % w));
            s.first << Change{toRow, toColumn, raw(toRow, toColumn), cellText};
        }
    }
    const QList<int> where = s.where;
    return commit(std::move(s)) ? where : QList<int>();
}

void CellSheet::undo()
{
    if (m_undo.isEmpty() || m_loading)
        return;
    const Step s = m_undo.takeLast();
    m_kept -= s.first.size() + s.then.size();
    apply(s, false);
    m_undoneTo = m_undo.isEmpty() ? m_base : m_undo.last().id;
    m_redo << s;
    bump();
    if (s.where.size() == 4)
        Q_EMIT went(s.where[0], s.where[1], s.where[2], s.where[3]);
}

void CellSheet::redo()
{
    if (m_redo.isEmpty() || m_loading)
        return;
    const Step s = m_redo.takeLast();
    apply(s, true);
    m_kept += s.first.size() + s.then.size();
    m_undoneTo = s.id;
    m_undo << s;
    bump();
    if (s.where.size() == 4)
        Q_EMIT went(s.where[0], s.where[1], s.where[2], s.where[3]);
}

// ---- about them -------------------------------------------------------------

QVariantMap CellSheet::summary(int r0, int c0, int r1, int c1)
{
    qint64 full = 0, numbers = 0;
    double sum = 0, least = 0, most = 0;
    bool waits = false;
    for (int r = std::max(0, r0); r <= std::min(r1, usedRows() - 1); ++r) {
        const cells::Row &row = m_rows[size_t(r)];
        for (int c = std::max(0, c0); c <= std::min(c1, int(row.size()) - 1); ++c) {
            const Cell &it = row[size_t(c)];
            if (it.raw.isEmpty())
                continue;
            ++full;
            if (it.formula && !ready(r, c)) {
                waits = true;
                continue;
            }
            const Value::Kind kind = it.formula ? it.formula->value.kind : it.kind;
            if (kind != Value::Number)
                continue;
            const double n = it.formula ? it.formula->value.n : it.n;
            least = numbers == 0 ? n : std::min(least, n);
            most = numbers == 0 ? n : std::max(most, n);
            sum += n;
            ++numbers;
        }
    }
    const auto text = [](double n) { return cells::written(Value::number(n)); };
    return {{QStringLiteral("cells"), full},
            {QStringLiteral("numbers"), numbers},
            {QStringLiteral("sum"), text(sum)},
            {QStringLiteral("average"), numbers > 0 ? text(sum / double(numbers)) : QString()},
            {QStringLiteral("least"), text(least)},
            {QStringLiteral("most"), text(most)},
            {QStringLiteral("working"), waits}};
}

QList<int> CellSheet::edge(int row, int column, int down, int right) const
{
    const auto full = [this](int r, int c) {
        const Cell *it = cell(r, c);
        return it && !it->raw.isEmpty();
    };
    const int lastRow = std::max(row, usedRows() - 1), lastColumn = std::max(column, m_usedColumns - 1);
    const auto inside = [&](int r, int c) { return r >= 0 && c >= 0 && r <= lastRow && c <= lastColumn; };
    int r = row + down, c = column + right;
    if ((down == 0 && right == 0) || !inside(r, c))
        return {row, column};
    if (full(row, column) && full(r, c)) {
        // to the end of the run
        while (inside(r + down, c + right) && full(r + down, c + right)) {
            r += down;
            c += right;
        }
    } else {
        // to the next that holds something, or the end
        while (!full(r, c) && inside(r + down, c + right)) {
            r += down;
            c += right;
        }
    }
    return {r, c};
}

QString CellSheet::cellName(int row, int column)
{
    return cells::columnName(column) + QString::number(row + 1);
}

QString CellSheet::columnName(int column)
{
    return cells::columnName(column);
}

QList<int> CellSheet::cellOf(const QString &name)
{
    int row = 0, column = 0;
    return cells::readCell(name, &row, &column) ? QList<int>{row, column} : QList<int>();
}

void CellSheet::setWidth(int column, qreal characters)
{
    const qreal w = std::clamp<qreal>(characters, 2, 200);
    if (column < 0 || column >= cells::kMaxColumns || qFuzzyCompare(w, widthOf(column)))
        return;
    m_widths.insert(column, w);
    Q_EMIT widthsChanged();
}

void CellSheet::fit(int column)
{
    qsizetype most = 2;
    for (int r = 0; r < std::min(usedRows(), 2000); ++r)
        most = std::max(most, shown(r, column).size());
    setWidth(column, qreal(std::min<qsizetype>(most, 78)) + 2);
}

QVariantMap CellSheet::widths() const
{
    QVariantMap out;
    for (auto it = m_widths.cbegin(); it != m_widths.cend(); ++it)
        out.insert(QString::number(it.key()), it.value());
    return out;
}

void CellSheet::setWidths(const QVariantMap &widths)
{
    for (auto it = widths.cbegin(); it != widths.cend(); ++it) {
        bool ok = false;
        const int column = it.key().toInt(&ok);
        if (ok)
            setWidth(column, it.value().toReal());
    }
}

// ---- working the formulas out -----------------------------------------------

void CellSheet::index()
{
    if (m_indexed)
        return;
    m_indexed = true;
    m_formulas.clear();
    m_readers.clear();
    m_blocks.clear();
    m_text = 0;
    for (size_t r = 0; r < m_rows.size(); ++r) {
        const cells::Row &row = m_rows[r];
        for (size_t c = 0; c < row.size(); ++c) {
            FormulaCell *f = row[c].formula.get();
            if (!f)
                continue;
            const int n = int(m_formulas.size());
            m_formulas.push_back({int(r), int(c), f});
            if (f->state == FormulaCell::Done)
                m_text += f->value.s.size();
            for (const cells::Area &a : std::as_const(f->formula.areas)) {
                if (a.one())
                    m_readers.insert(key(a.r0, a.c0), n);
                else
                    m_blocks.push_back({a, n});
            }
        }
    }
}

void CellSheet::stale(const QList<Change> &changes)
{
    index();
    if (m_formulas.empty())
        return;
    QList<quint64> next;
    next.reserve(changes.size());
    for (const Change &c : changes)
        next << key(c.row, c.column);
    qint64 looks = 0;
    const auto reads = [&](int formula) {
        const Place &p = m_formulas[size_t(formula)];
        if (p.cell->state == FormulaCell::Stale)
            return;
        m_text -= p.cell->value.s.size();
        p.cell->value = Value();
        p.cell->state = FormulaCell::Stale;
        next << key(p.row, p.column);
    };
    while (!next.isEmpty()) {
        const quint64 k = next.takeLast();
        const int row = int(k >> 32), column = int(k & 0xffffffff);
        for (auto it = m_readers.constFind(k); it != m_readers.constEnd() && it.key() == k; ++it) {
            ++looks;
            reads(it.value());
        }
        for (const Reader &b : m_blocks) {
            if (b.area.has(row, column))
                reads(b.formula);
        }
        looks += qint64(m_blocks.size()) + 1;
        // (cheaper to work it all out anew than to go on looking)
        if (looks > kFollowed) {
            staleAll();
            return;
        }
    }
}

void CellSheet::staleAll()
{
    index();
    for (const Place &p : m_formulas) {
        p.cell->value = Value();
        p.cell->state = FormulaCell::Stale;
    }
    m_text = 0;
}

// Give up what is half worked out: the cells may change, or go.
void CellSheet::unwind()
{
    for (const Frame &f : m_stack)
        f.place.cell->state = FormulaCell::Stale;
    m_stack.clear();
}

// Whether a cell's value is there; if not, it is asked for, and worked out
// now if there is time.
bool CellSheet::ready(int row, int column)
{
    const Cell *c = cell(row, column);
    if (!c || !c->formula || c->formula->state == FormulaCell::Done)
        return true;
    if (!c->formula->wanted) {
        c->formula->wanted = true;
        m_wanted << key(row, column);
    }
    if (!m_spent && !work(kAtOnce))
        m_spent = true;
    if (working())
        later();
    return c->formula->state == FormulaCell::Done;
}

void CellSheet::later()
{
    if (!m_go.isActive()) {
        m_slices = 0;
        m_go.start();
    }
}

void CellSheet::workOn()
{
    m_spent = false;
    if (work(kSlice)) {
        bump();
        return;
    }
    // (what is done shows as it goes, now and then)
    if (m_slices++ % 40 == 0)
        bump();
    m_go.start();
}

bool CellSheet::finish(int ms)
{
    const bool done = work(ms);
    m_spent = false;
    return done;
}

// Cells that read each other round to `from` again: none has a value.
void CellSheet::cycle(const FormulaCell *from)
{
    while (!m_stack.empty()) {
        FormulaCell *f = m_stack.back().place.cell;
        f->value = Value::error("#CYCLE!");
        f->state = FormulaCell::Done;
        m_stack.pop_back();
        if (f == from)
            return;
    }
}

// Work out what is wanted, for so long; true when all of it is done.
bool CellSheet::work(int ms)
{
    QElapsedTimer clock;
    clock.start();
    for (int turn = 1;; ++turn) {
        if (turn % 64 == 0 && clock.elapsed() >= ms)
            return false;
        if (m_stack.empty()) {
            std::optional<Place> next;
            while (!next && !m_wanted.isEmpty()) {
                const quint64 k = m_wanted.takeLast();
                const int row = int(k >> 32), column = int(k & 0xffffffff);
                const Cell *c = cell(row, column);
                if (!c || !c->formula)
                    continue;
                c->formula->wanted = false;
                if (c->formula->state == FormulaCell::Stale)
                    next = Place{row, column, c->formula.get()};
            }
            if (!next)
                return true;
            next->cell->state = FormulaCell::Open;
            m_stack.push_back({*next});
            continue;
        }

        Frame &top = m_stack.back();
        FormulaCell *const now = top.place.cell;
        if (top.area < now->formula.areas.size()) {
            // the next cell it reads that has no value yet
            const cells::Area &a = now->formula.areas.at(top.area);
            if (top.row < 0) {
                top.row = a.r0;
                top.column = a.c0;
            }
            const int lastRow = std::min(a.r1, usedRows() - 1);
            FormulaCell *found = nullptr;
            int foundColumn = 0;
            for (int looks = 0; top.row <= lastRow && looks < 4096 && !found;) {
                const cells::Row &row = m_rows[size_t(top.row)];
                const int lastColumn = std::min(a.c1, int(row.size()) - 1);
                for (; top.column <= lastColumn && !found; ++top.column, ++looks) {
                    FormulaCell *f = row[size_t(top.column)].formula.get();
                    if (f && f->state != FormulaCell::Done) {
                        found = f;
                        foundColumn = top.column;
                    }
                }
                if (!found) {
                    ++top.row;
                    top.column = a.c0;
                    ++looks;
                }
            }
            if (found && found->state == FormulaCell::Open) {
                cycle(found);
            } else if (found) {
                found->state = FormulaCell::Open;
                const Place place{top.row, foundColumn, found};
                m_stack.push_back({place});
            } else if (top.row > lastRow) {
                ++top.area;
                top.row = -1;
            }
            continue;
        }

        Value v = cells::run(now->formula, *this);
        if (v.kind == Value::Text) {
            if (m_text + v.s.size() > kHeldText)
                v = Value::error("#LIMIT!");
            else
                m_text += v.s.size();
        }
        now->value = v;
        now->state = FormulaCell::Done;
        m_stack.pop_back();
        if (clock.elapsed() >= ms)
            return false;
    }
}
