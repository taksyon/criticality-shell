// plugin/src/excelfile.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "cellfile.h"

// The spreadsheet's Excel files (.xlsx and its kin: a zip of XML parts).
//
// Reading is of one sheet, its cells and their widths. Each cell gets what
// Excel last worked out and saved, so what is shown is what Excel showed;
// a formula is then tried here on those same values, and one that comes to
// something else (a function, a sheet or a date this spreadsheet has not)
// is `fixed`. Dates, numbers in the file, are made text.
//
// A file may come from anywhere and is not trusted: what is unpacked from
// it, how deep its XML goes, the cells, the text and the time taken over
// its formulas are all held to a limit.
//
// Writing makes a new file, of one sheet. One that is there is never
// written to: colours, charts, macros and other sheets would be lost.
namespace criticality::cells {

constexpr qint64 kMaxBook = 32 * 1024 * 1024; // of a file, packed

void readBook(const QByteArray &bytes, int sheet, FileRead *out);

// one cell to write
struct BookCell
{
    int row, column;
    QString raw;
    Value value;        // a formula's
    bool known = false; // whether it was worked out
};
// The file, or nothing and why. `cells` by row, then column.
QByteArray writeBook(const QList<BookCell> &cells, const QString &name, const QHash<int, qreal> &widths, QString *fault);

// whether a path ends as an office program's sheets do
bool endsAsBook(const QString &path);

} // namespace criticality::cells
