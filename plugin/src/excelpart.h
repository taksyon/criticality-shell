// plugin/src/excelpart.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "excelfile.h"

#include <zip.h>

// What the reading (excelfile.cpp) and the writing (excelwrite.cpp) of an
// Excel file share.
namespace criticality::cells {

constexpr qint64 kMaxPart = 96 * 1024 * 1024; // of one part, unpacked

// why a file was not read or written
struct BookFault
{
    QString why;
};
[[noreturn]] inline void bookFault(const char *why)
{
    throw BookFault{QString::fromUtf8(why)};
}

} // namespace criticality::cells
