// plugin/src/cellfile.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "cellfile.h"

#include "excelfile.h"
#include "plainfile.h"

#include <QDateTime>
#include <QFileInfo>

#include <algorithm>

namespace criticality::cells {

namespace {

bool lineEnd(QChar c)
{
    return c == u'\n' || c == u'\r';
}

// The separator the first lines agree on: the one that cuts the most of
// them into as many fields as the first.
QChar separatorIn(QStringView text)
{
    const QStringView head = text.first(std::min<qsizetype>(text.size(), 65536));
    QChar best = u',';
    int most = 0;
    for (const QChar c : {QChar(u','), QChar(u'\t'), QChar(u';'), QChar(u'|')}) {
        int lines = 0, first = 0, count = 0, agree = 0;
        bool quoted = false;
        for (qsizetype i = 0; i <= head.size() && lines < 20; ++i) {
            const bool end = i == head.size();
            if (!end && head.at(i) == u'"')
                quoted = !quoted;
            if (!end && !quoted && head.at(i) == c)
                ++count;
            if (end || (!quoted && head.at(i) == u'\n')) {
                if (lines == 0)
                    first = count;
                if (count > 0 && count == first)
                    ++agree;
                ++lines;
                count = 0;
            }
        }
        if (agree > most) {
            most = agree;
            best = c;
        }
    }
    return best;
}

} // namespace

Stamp stampOf(const QString &path)
{
    const QFileInfo info(path);
    if (!info.exists())
        return {};
    return {info.size(), info.lastModified().toMSecsSinceEpoch()};
}

bool readRows(QStringView t, QChar separator, Rows *rows, Manner *manner)
{
    manner->separator = separator.isNull() ? separatorIn(t) : separator;
    const QChar sep = manner->separator;
    const qsizetype n = t.size();
    qsizetype i = 0;
    qint64 slots_ = 0, formulas = 0;
    Row row;
    int fields = 0;
    bool first = true, blank = true;
    manner->endsLine = false;

    const auto put = [&](const QString &text) {
        if (fields >= kMaxColumns)
            return false;
        ++fields;
        if (!text.isEmpty()) {
            blank = false;
            row.resize(size_t(fields));
            row.back() = Cell(text);
            formulas += row.back().formula ? 1 : 0;
        }
        return formulas <= kMaxFormulas;
    };
    const auto end = [&] {
        // (a blank line is not a line of one field)
        const int had = fields == 1 && blank ? 0 : fields;
        if (first)
            manner->columns = had;
        else if (had != manner->columns)
            manner->even = false;
        manner->columns = std::max(manner->columns, had);
        first = false;
        row.shrink_to_fit();
        slots_ += qint64(row.size());
        rows->push_back(std::move(row));
        row = Row();
        fields = 0;
        blank = true;
        return slots_ <= kMaxSlots && rows->size() <= size_t(kMaxRows);
    };

    while (i < n) {
        QString text;
        qsizetype from = i;
        if (t.at(i) == u'"') {
            ++i;
            for (;;) {
                const qsizetype q = t.indexOf(u'"', i);
                if (q < 0) {
                    text += t.sliced(i);
                    i = n;
                    break;
                }
                text += t.sliced(i, q - i);
                i = q + 1;
                if (i >= n || t.at(i) != u'"')
                    break;
                text += u'"';
                ++i;
            }
            from = i;
        }
        while (i < n && t.at(i) != sep && !lineEnd(t.at(i)))
            ++i;
        text += t.sliced(from, i - from);
        if (!put(text))
            return false;
        if (i == n)
            break;
        if (t.at(i) == sep) {
            // (a separator last of all has an empty field after it)
            if (++i == n && !put(QString()))
                return false;
            continue;
        }
        const bool two = t.at(i) == u'\r' && i + 1 < n && t.at(i + 1) == u'\n';
        if (first)
            manner->newline = two ? QStringLiteral("\r\n") : QString(t.at(i));
        i += two ? 2 : 1;
        if (!end())
            return false;
        manner->endsLine = i == n;
    }
    return fields == 0 || end();
}

FileRead readFile(const QString &path, int sheet)
{
    FileRead out;
    out.stamp = stampOf(path);
    QByteArray bytes;
    switch (readPlainFile(path, kMaxBook, &bytes)) {
    case PlainRead::Missing:
        out.missing = true;
        return out;
    case PlainRead::Special:
        out.fault = QStringLiteral("not a file to read");
        return out;
    case PlainRead::Large:
        out.fault = QStringLiteral("too large to read here (%1 MiB at most)").arg(kMaxBytes / 1048576);
        out.excel = bytes.startsWith("PK\x03\x04");
        return out;
    case PlainRead::Unreadable:
        out.fault = QStringLiteral("can't be read");
        return out;
    case PlainRead::Ok:
        break;
    }
    if (bytes.startsWith("PK\x03\x04") || bytes.startsWith("\xD0\xCF\x11\xE0")) {
        readBook(bytes, sheet, &out);
        return out;
    }
    if (bytes.size() > kMaxBytes) {
        out.fault = QStringLiteral("too large to read here (%1 MiB at most)").arg(kMaxBytes / 1048576);
        return out;
    }
    Manner &m = out.manner;
    const auto found = QStringConverter::encodingForData(bytes);
    m.mark = found.has_value();
    m.encoding = found.value_or(QStringConverter::Utf8);
    if (!m.mark && bytes.contains('\0')) {
        out.fault = QStringLiteral("not a text file");
        return out;
    }
    QStringDecoder decoder(m.encoding);
    QString text = decoder.decode(bytes);
    if (decoder.hasError()) {
        // (an older program's, a byte a letter: every byte is one)
        m.mark = false;
        m.encoding = QStringConverter::Latin1;
        text = QString::fromLatin1(bytes);
    }
    bytes.clear();
    const bool tabs = path.endsWith(QLatin1StringView(".tsv"), Qt::CaseInsensitive) || path.endsWith(QLatin1StringView(".tab"), Qt::CaseInsensitive);
    if (!readRows(text, tabs ? QChar(u'\t') : QChar(), &out.rows, &m)) {
        out.rows.clear();
        out.fault = QStringLiteral("too many cells to hold here");
    }
    return out;
}

QString field(const QString &text, QChar separator)
{
    const bool plain = std::none_of(text.cbegin(), text.cend(), [separator](QChar c) { return c == separator || c == u'"' || lineEnd(c); });
    if (plain)
        return text;
    QString inside = text;
    inside.replace(u'"', QStringLiteral("\"\""));
    return u'"' + inside + u'"';
}

QString writeRows(const Rows &rows, const Manner &manner, qsizetype most)
{
    size_t last = rows.size(), wide = size_t(manner.columns);
    const auto used = [](const Row &r) {
        size_t n = r.size();
        while (n > 0 && r[n - 1].raw.isEmpty())
            --n;
        return n;
    };
    while (last > 0 && used(rows[last - 1]) == 0)
        --last;
    if (manner.even) {
        for (size_t r = 0; r < last; ++r)
            wide = std::max(wide, used(rows[r]));
    }
    QString out = QStringLiteral("");
    for (size_t r = 0; r < last; ++r) {
        const Row &row = rows[r];
        const size_t columns = manner.even ? wide : used(row);
        for (size_t c = 0; c < columns; ++c) {
            if (c > 0)
                out += manner.separator;
            if (c < row.size())
                out += field(row[c].raw, manner.separator);
        }
        if (r + 1 < last || manner.endsLine)
            out += manner.newline;
        if (most > 0 && out.size() > most)
            return QString();
    }
    return out;
}

QByteArray encoded(const QString &text, Manner *manner)
{
    const auto flags = manner->mark ? QStringConverter::Flag::WriteBom : QStringConverter::Flag::Default;
    QStringEncoder encoder(manner->encoding, flags);
    QByteArray out = encoder.encode(text);
    if (encoder.hasError()) {
        // (a letter the old encoding has not)
        manner->encoding = QStringConverter::Utf8;
        manner->mark = false;
        out = text.toUtf8();
    }
    return out;
}

} // namespace criticality::cells
