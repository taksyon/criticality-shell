// plugin/src/cellfile.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "cellformula.h"

#include <QByteArray>
#include <QHash>
#include <QStringConverter>
#include <QStringList>

// The spreadsheet's files (CellSheet): comma, semicolon, tab or bar
// separated text. How a file was written (its separator, line ends,
// encoding, byte order mark, how many fields a line has) is found as it is
// read and kept as it is saved, so that a cell changed is all that changes
// in it. Only a regular file is read, up to a size, and no more cells are
// held than kMaxSlots. An Excel file is read by excelfile.h's readBook().
namespace criticality::cells {

constexpr qint64 kMaxBytes = 8 * 1024 * 1024;
// the most places for cells the rows may hold together, blank ones before
// the last of a row too (48 bytes each)
constexpr qint64 kMaxSlots = 2'000'000;
constexpr qint64 kMaxFormulas = 200'000;

// how a file is written
struct Manner
{
    QChar separator = u',';
    QString newline = QStringLiteral("\n");
    bool endsLine = true; // the last line too
    bool mark = false;    // a byte order mark
    QStringConverter::Encoding encoding = QStringConverter::Utf8;
    int columns = 0;     // the most fields a line had
    bool even = true;    // every line had as many
};

struct Stamp
{
    qint64 size = -1;
    qint64 time = 0;
    bool operator==(const Stamp &) const = default;
};
Stamp stampOf(const QString &path);

struct FileRead
{
    Rows rows;
    Manner manner;
    Stamp stamp;
    bool missing = false; // no such file
    QString fault;        // why it was not read

    // an Excel file, or another packed one: read, but never written to
    bool excel = false;
    QStringList sheets; // their names, and which of them this is
    int sheet = 0;
    QHash<int, qreal> widths;
    // its formulas, and how many of them are `fixed`
    int formulas = 0, fixed = 0;
};
FileRead readFile(const QString &path, int sheet = 0);

// The rows in a text; false when it holds more than is kept. `separator`
// null: found from the text.
bool readRows(QStringView text, QChar separator, Rows *rows, Manner *manner);
// The text of the rows; stops, and is null, past `most` characters (0: any).
QString writeRows(const Rows &rows, const Manner &manner, qsizetype most);
QByteArray encoded(const QString &text, Manner *manner);
// One field as it stands in a file.
QString field(const QString &text, QChar separator);

} // namespace criticality::cells
