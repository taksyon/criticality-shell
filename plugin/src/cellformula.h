// plugin/src/cellformula.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QList>
#include <QString>
#include <QStringView>

#include <memory>
#include <vector>

// The spreadsheet's formulas (CellSheet): read once into a list of steps
// for a stack, so that working one out never recurses, and worked out
// against a sheet of values. A sheet may come from anywhere and this runs
// in the shell, which is the whole desktop: a formula's length, the cells
// it reads and the text it makes are all capped, and what is over is
// #LIMIT!. There is no function that reads a file, the clock or the net.
namespace criticality::cells {

constexpr int kMaxRows = 1048576;
constexpr int kMaxColumns = 1024;
constexpr int kMaxFormula = 8192;       // characters
constexpr int kMaxText = 32767;         // characters a formula may make
constexpr qint64 kMaxWork = 4'000'000;  // cells one formula may read

struct Value
{
    enum Kind : quint8 { Blank, Number, Text, Boolean, Error };
    Kind kind = Blank;
    double n = 0;
    QString s; // the text, or which error

    static Value number(double n);
    static Value text(const QString &s);
    static Value boolean(bool b);
    static Value error(const char *which);
    bool isError() const { return kind == Error; }
};

// a block of cells, both ends in it
struct Area
{
    int r0 = 0, c0 = 0, r1 = 0, c1 = 0;
    bool one() const { return r0 == r1 && c0 == c1; }
    bool has(int r, int c) const { return r >= r0 && r <= r1 && c >= c0 && c <= c1; }
};

// where a formula's cells are read from
class Source
{
public:
    virtual ~Source() = default;
    virtual Value at(int row, int column) const = 0;
    // past these every cell is blank
    virtual int rows() const = 0;
    virtual int columns() const = 0;
};

struct Step
{
    enum Do : quint8 { Num, Str, Bool, Ref, Err, Missing, Neg, Pos, Pct, Add, Sub, Mul, Div, Pow, Cat, Eq, Ne, Lt, Le, Gt, Ge, Call };
    Do what = Num;
    quint8 args = 0;
    quint16 fn = 0;
    int index = 0; // of the text or the area
    double n = 0;
};

struct Formula
{
    std::vector<Step> steps;
    QList<QString> texts;
    QList<Area> areas; // every cell it reads is in one of them
};

// one cell: what was typed, and what it is
struct FormulaCell
{
    enum State : quint8 { Stale, Open, Done };
    Formula formula;
    Value value;
    State state = Stale;
    bool wanted = false; // asked for, and not begun
    // an Excel file's, which would come to something else here than it did
    // there: `value` is the one the file has, and stays
    bool fixed = false;
};
struct Cell
{
    QString raw;
    double n = 0;
    Value::Kind kind = Value::Blank;
    std::unique_ptr<FormulaCell> formula;

    Cell() = default;
    explicit Cell(const QString &typed);
    // a literal's value (not a formula's)
    Value literal() const;
};
using Row = std::vector<Cell>;
using Rows = std::vector<Row>;

// `text` with its = off
Formula compile(QStringView text);
Value run(const Formula &formula, const Source &source);

// A number as it is typed in a cell: 12, -1.5e3, 1,234.50, $12, 8%.
bool readNumber(QStringView text, double *n);
// a value as it is shown
QString written(const Value &v);

QString columnName(int column);
// "B12" or "$B$12"; false when it is no cell
bool readCell(QStringView text, int *row, int *column);

// A formula (with its =) moved to another cell: its references go along,
// but for those held with a $.
QString moved(const QString &formula, int rows, int columns);
// A formula after `n` rows (or columns) were put in at `at`, or, with n
// below 0, taken out from there: its references follow their cells, and
// one whose cells are gone is #REF!.
QString shifted(const QString &formula, bool rows, int at, int n);

// What to type in a cell for it to hold this value: a text that reads as a
// number, a formula or TRUE gets a ' before it.
QString typed(const Value &v);

// A formula as an Excel file has it, without the =; null when Excel would
// not take it (and call the whole file damaged). And the other way round:
// the prefixes such a file puts before newer functions' names taken off.
QString toExcel(const QString &formula);
QString fromExcel(const QString &text);

} // namespace criticality::cells
