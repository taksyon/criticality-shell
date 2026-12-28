// plugin/src/excelfile.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "excelpart.h"

#include <QDate>
#include <QDir>
#include <QElapsedTimer>
#include <QIODevice>
#include <QXmlStreamReader>

#include <algorithm>
#include <cmath>
#include <memory>

namespace criticality::cells {

namespace {

constexpr qint64 kMaxBookText = 32'000'000;   // characters
constexpr qint64 kMaxFormulaText = 16'000'000;
constexpr int kMaxXmlDepth = 64;
// between one > and the next: no text or attribute Excel writes is as long,
// and the XML reader holds all of it at once
constexpr qint64 kMaxPiece = 1024 * 1024;
constexpr int kMaxSheets = 1000;
constexpr int kMaxStyles = 100'000;
constexpr int kTrying = 3000; // ms over trying the formulas

struct ZipShut
{
    void operator()(zip_t *z) const { zip_discard(z); }
};
using ZipFile = std::unique_ptr<zip_t, ZipShut>;

// ---- reading ----------------------------------------------------------------

// one part of the zip, unpacked as it is read and no further than kMaxPart
class PartReader : public QIODevice
{
public:
    PartReader(zip_t *zip, const QString &name)
    {
        const zip_int64_t at = zip_name_locate(zip, name.toUtf8().constData(), ZIP_FL_NOCASE);
        m_file = at < 0 ? nullptr : zip_fopen_index(zip, zip_uint64_t(at), 0);
        if (m_file)
            open(QIODevice::ReadOnly | QIODevice::Unbuffered);
    }
    ~PartReader() override
    {
        if (m_file)
            zip_fclose(m_file);
    }
    bool isSequential() const override { return true; }
    bool over() const { return m_left <= 0; }

protected:
    qint64 readData(char *data, qint64 most) override
    {
        if (m_left <= 0)
            return -1;
        const zip_int64_t got = zip_fread(m_file, data, zip_uint64_t(std::min(most, m_left)));
        m_left -= std::max<zip_int64_t>(got, 0);
        if (got > 0) {
            const qsizetype end = QByteArrayView(data, got).lastIndexOf('>');
            m_piece = end < 0 ? m_piece + got : got - end;
            if (m_piece > kMaxPiece)
                m_left = 0;
        }
        return got > 0 ? got : -1;
    }
    qint64 writeData(const char *, qint64) override { return -1; }

private:
    zip_file_t *m_file = nullptr;
    qint64 m_left = kMaxPart, m_piece = 0;
};

// A part's XML, an element at a time. Names are taken without their
// namespace: the two kinds of these files differ in nothing else.
class PartXml
{
public:
    PartXml(zip_t *zip, const QString &name)
        : m_part(zip, name)
    {
        if (m_part.isOpen())
            m_xml.setDevice(&m_part);
    }
    bool there() const { return m_part.isOpen(); }
    int depth() const { return m_depth; }
    QStringView name() const { return m_xml.name(); }
    bool starts() const { return m_xml.isStartElement(); }
    bool starts(const char16_t *what) const { return starts() && m_xml.name() == QStringView(what); }
    bool ends(const char16_t *what) const { return m_xml.isEndElement() && m_xml.name() == QStringView(what); }
    bool isText() const { return m_xml.isCharacters(); }
    QStringView text() const { return m_xml.text(); }
    QString attribute(const char16_t *what) const
    {
        const auto all = m_xml.attributes();
        for (const QXmlStreamAttribute &a : all) {
            if (a.namespaceUri().isEmpty() && a.name() == QStringView(what))
                return a.value().toString();
        }
        return QString();
    }
    // r:id
    QString related() const
    {
        const auto all = m_xml.attributes();
        for (const QXmlStreamAttribute &a : all) {
            if (!a.namespaceUri().isEmpty() && a.name() == u"id")
                return a.value().toString();
        }
        return QString();
    }
    // the next thing in it; false at its end
    bool next()
    {
        if (m_xml.atEnd())
            return false;
        switch (m_xml.readNext()) {
        case QXmlStreamReader::StartElement:
            if (++m_depth > kMaxXmlDepth)
                bookFault("damaged: its parts go too deep");
            break;
        case QXmlStreamReader::EndElement:
            --m_depth;
            break;
        case QXmlStreamReader::DTD:
            bookFault("damaged: not as Excel writes one");
        case QXmlStreamReader::EndDocument:
            return false;
        case QXmlStreamReader::Invalid:
            if (m_part.over())
                bookFault("too large to read here once it is unpacked");
            bookFault("damaged: a part of it can't be read");
        default:
            break;
        }
        return true;
    }
    // The text in the element just begun, to its end: that of its <t>s (a
    // string's runs), but for how it is said aloud (<rPh>).
    QString runs()
    {
        const int from = m_depth;
        int aloud = 0;
        QString out;
        while (next() && m_depth >= from) {
            if (starts(u"rPh"))
                ++aloud;
            else if (ends(u"rPh"))
                --aloud;
            else if (starts(u"t") && aloud == 0)
                out += inside();
        }
        return unescaped(out);
    }
    // the text straight in the element just begun, to its end
    QString inside()
    {
        const int from = m_depth;
        QString out;
        while (next() && m_depth >= from) {
            if (isText() && m_depth == from)
                out += text();
        }
        return out;
    }

private:
    // _x000D_, a letter XML has not
    static QString unescaped(const QString &s)
    {
        if (!s.contains(u"_x"))
            return s;
        QString out;
        for (qsizetype i = 0; i < s.size(); ++i) {
            if (s.at(i) == u'_' && i + 6 < s.size() && s.at(i + 1) == u'x' && s.at(i + 6) == u'_') {
                bool ok = false;
                const uint code = QStringView(s).sliced(i + 2, 4).toUInt(&ok, 16);
                if (ok) {
                    out += QChar(char16_t(code));
                    i += 6;
                    continue;
                }
            }
            out += s.at(i);
        }
        return out;
    }

    PartReader m_part;
    QXmlStreamReader m_xml;
    int m_depth = 0;
};

struct PartLink
{
    QString id, kind, target;
};
// what a part is linked to, the targets as names in the zip
QList<PartLink> linksOf(zip_t *zip, const QString &part)
{
    const qsizetype slash = part.lastIndexOf(u'/');
    const QString folder = part.left(slash + 1);
    PartXml xml(zip, folder + QStringLiteral("_rels/") + part.sliced(slash + 1) + QStringLiteral(".rels"));
    QList<PartLink> out;
    while (xml.there() && xml.next()) {
        if (!xml.starts(u"Relationship") || out.size() > 4 * kMaxSheets)
            continue;
        const QString kind = xml.attribute(u"Type"), to = xml.attribute(u"Target");
        const QString whole = QDir::cleanPath(to.startsWith(u'/') ? to : u'/' + folder + to);
        out << PartLink{xml.attribute(u"Id"), kind.sliced(kind.lastIndexOf(u'/') + 1), whole.sliced(whole.startsWith(u'/') ? 1 : 0)};
    }
    return out;
}
QString targetOf(const QList<PartLink> &links, const QString &kind)
{
    for (const PartLink &l : links) {
        if (l.kind == kind)
            return l.target;
    }
    return QString();
}

// how a number is written, as far as it is a moment
enum DateLook : quint8 { NoDate = 0, HasDay = 1, HasTime = 2, Elapsed = 4 };

quint8 dateLook(const QString &code)
{
    quint8 out = NoDate;
    bool months = false;
    for (qsizetype i = 0; i < code.size() && code.at(i) != u';'; ++i) {
        const QChar c = code.at(i).toLower();
        if (c == u'"') {
            i = code.indexOf(u'"', i + 1);
            if (i < 0)
                break;
        } else if (c == u'\\' || c == u'_' || c == u'*') {
            ++i;
        } else if (c == u'[') {
            // (a colour, a language, or [h]: hours past a day)
            const qsizetype end = code.indexOf(u']', i);
            if (end < 0)
                break;
            const QString in = code.sliced(i + 1, end - i - 1).toLower();
            if (!in.isEmpty() && (in.count(u'h') == in.size() || in.count(u'm') == in.size() || in.count(u's') == in.size()))
                out |= Elapsed;
            i = end;
        } else if (c == u'd' || c == u'y') {
            out |= HasDay;
        } else if (c == u'h' || c == u's') {
            out |= HasTime;
        } else if (c == u'm') {
            months = true;
        } else if (c == u'0' || c == u'#' || c == u'?') {
            // (ss.000 has some too)
            if (out == NoDate && !months)
                return NoDate;
        }
    }
    if (out & Elapsed)
        return Elapsed;
    return out == NoDate && months ? quint8(HasDay) : out;
}
quint8 dateLook(int id)
{
    if ((id >= 14 && id <= 17) || (id >= 27 && id <= 31) || id == 36 || (id >= 50 && id <= 54) || id == 57 || id == 58)
        return HasDay;
    if ((id >= 18 && id <= 21) || (id >= 32 && id <= 35) || id == 45 || id == 47 || id == 55 || id == 56)
        return HasTime;
    return id == 22 ? HasDay | HasTime : id == 46 ? quint8(Elapsed) : quint8(NoDate);
}

// a number of days as the day and time it is; null when it is none
QString momentOf(double days, quint8 look, bool from1904)
{
    if (!(days >= 0) || days >= 2958466)
        return QString();
    const qint64 seconds = std::llround(days * 86400);
    const auto two = [](qint64 n) { return QStringLiteral("%1").arg(n, 2, 10, QLatin1Char('0')); };
    const auto clock = [&](qint64 s) {
        return two(s / 3600) + u':' + two(s / 60 % 60) + (s % 60 != 0 ? u':' + two(s % 60) : QString());
    };
    if (look & Elapsed)
        return clock(seconds);
    if (!(look & HasDay))
        return clock(seconds % 86400);
    // (Excel has a 29 February 1900, day 60, that was not)
    const qint64 day = look & HasTime ? seconds / 86400 : qint64(days);
    const QDate date = from1904 ? QDate(1904, 1, 1).addDays(day) : QDate(1899, 12, 30).addDays(day < 60 ? day + 1 : day);
    return date.toString(Qt::ISODate) + (look & HasTime ? u' ' + clock(seconds % 86400) : QString());
}

// "AB12", counting from 0
bool placeOf(const QString &name, int *row, int *column)
{
    qint64 c = 0, r = 0;
    qsizetype i = 0;
    for (; i < name.size() && i < 4 && name.at(i) >= u'A' && name.at(i) <= u'Z'; ++i)
        c = c * 26 + (name.at(i).unicode() - u'A' + 1);
    const qsizetype letters = i;
    for (; i < name.size() && i < letters + 8 && name.at(i) >= u'0' && name.at(i) <= u'9'; ++i)
        r = r * 10 + (name.at(i).unicode() - u'0');
    if (letters == 0 || i == letters || i != name.size() || r < 1 || r > kMaxRows)
        return false;
    *row = int(r) - 1;
    *column = int(c) - 1;
    return true;
}

// the cells as they were read, for a formula to be tried on
class AsSaved : public Source
{
public:
    explicit AsSaved(const Rows &rows)
        : m_rows(rows)
    {
        for (const Row &r : rows)
            m_columns = std::max(m_columns, int(r.size()));
    }
    Value at(int row, int column) const override
    {
        if (row < 0 || column < 0 || size_t(row) >= m_rows.size() || size_t(column) >= m_rows[size_t(row)].size())
            return {};
        const Cell &c = m_rows[size_t(row)][size_t(column)];
        return c.formula ? c.formula->value : c.literal();
    }
    int rows() const override { return int(m_rows.size()); }
    int columns() const override { return m_columns; }

private:
    const Rows &m_rows;
    int m_columns = 0;
};

bool sameValue(const Value &ours, const Value &saved)
{
    if (ours.kind == Value::Blank)
        return saved.kind == Value::Blank || (saved.kind == Value::Number && saved.n == 0) || (saved.kind == Value::Text && saved.s.isEmpty());
    if (ours.kind != saved.kind)
        return saved.kind == Value::Blank && ours.kind == Value::Text && ours.s.isEmpty();
    if (ours.kind != Value::Number)
        return ours.kind == Value::Boolean ? ours.n == saved.n : ours.s == saved.s;
    const double off = std::abs(ours.n - saved.n);
    return off <= 1e-9 * std::max(std::abs(ours.n), std::abs(saved.n)) || off < 1e-12;
}

class BookReader
{
public:
    BookReader(zip_t *zip, FileRead *out)
        : m_zip(zip)
        , m_out(out)
    {
    }

    void read(int sheet)
    {
        QString book = targetOf(linksOf(m_zip, QString()), QStringLiteral("officeDocument"));
        if (book.isEmpty())
            book = QStringLiteral("xl/workbook.xml");
        if (book.endsWith(u".bin"))
            bookFault("a binary Excel file (.xlsb): not read here");
        const QList<PartLink> links = linksOf(m_zip, book);
        QStringList parts;
        {
            PartXml xml(m_zip, book);
            bool is = false;
            while (xml.there() && xml.next()) {
                if (xml.depth() == 1 && xml.starts())
                    is = xml.starts(u"workbook");
                if (xml.starts(u"workbookPr")) {
                    const QString v = xml.attribute(u"date1904");
                    m_from1904 = v == u"1" || v == u"true";
                }
                if (!xml.starts(u"sheet") || parts.size() >= kMaxSheets)
                    continue;
                const QString id = xml.related();
                const auto it = std::find_if(links.cbegin(), links.cend(), [&](const PartLink &l) { return l.id == id; });
                // (a sheet that is a chart has no cells)
                if (it == links.cend() || it->kind != u"worksheet")
                    continue;
                const QString state = xml.attribute(u"state");
                parts << it->target;
                m_out->sheets << xml.attribute(u"name").left(64) + (state.isEmpty() || state == u"visible" ? QString() : QStringLiteral(" (hidden)"));
            }
            if (!is)
                bookFault("not an Excel file that can be read here");
        }
        if (parts.isEmpty())
            bookFault("an Excel file without a sheet of cells");
        m_out->sheet = std::clamp(sheet, 0, int(parts.size()) - 1);
        readStrings(targetOf(links, QStringLiteral("sharedStrings")));
        readStyles(targetOf(links, QStringLiteral("styles")));
        readSheet(parts.at(m_out->sheet));
        m_strings.clear();
        tryFormulas();
    }

private:
    void holds(qsizetype text)
    {
        m_text += text;
        if (m_text > kMaxBookText)
            bookFault("more text than can be held here");
    }

    void readStrings(const QString &part)
    {
        PartXml xml(m_zip, part);
        while (!part.isEmpty() && xml.there() && xml.next()) {
            if (!xml.starts(u"si"))
                continue;
            m_strings << xml.runs();
            holds(m_strings.last().size() + 8);
        }
    }

    void readStyles(const QString &part)
    {
        PartXml xml(m_zip, part);
        QHash<int, quint8> codes;
        bool cells = false;
        while (!part.isEmpty() && xml.there() && xml.next()) {
            if (xml.starts(u"numFmt") && codes.size() < kMaxStyles)
                codes.insert(xml.attribute(u"numFmtId").toInt(), dateLook(xml.attribute(u"formatCode")));
            else if (xml.starts(u"cellXfs"))
                cells = true;
            else if (xml.ends(u"cellXfs"))
                cells = false;
            else if (cells && xml.starts(u"xf") && m_looks.size() < kMaxStyles) {
                const int id = xml.attribute(u"numFmtId").toInt();
                m_looks << codes.value(id, dateLook(id));
            }
        }
    }

    void readSheet(const QString &part)
    {
        PartXml xml(m_zip, part);
        if (!xml.there())
            bookFault("damaged: a sheet is missing from it");
        int row = -1, column = -1;
        bool data = false;
        while (xml.next()) {
            if (xml.starts(u"col") && !data) {
                bool ok = false;
                const double w = xml.attribute(u"width").toDouble(&ok);
                const int from = xml.attribute(u"min").toInt() - 1, to = std::min(xml.attribute(u"max").toInt(), kMaxColumns);
                for (int c = std::max(0, from); ok && std::isfinite(w) && w > 0 && c < to; ++c)
                    m_out->widths.insert(c, std::clamp(w, 2.0, 200.0));
            } else if (xml.starts(u"sheetData")) {
                data = true;
            } else if (xml.ends(u"sheetData")) {
                return;
            } else if (data && xml.starts(u"row")) {
                const int r = xml.attribute(u"r").toInt();
                row = r > 0 ? r - 1 : row + 1;
                column = -1;
            } else if (data && xml.starts(u"c")) {
                int r = row, c = column + 1;
                placeOf(xml.attribute(u"r"), &r, &c);
                row = r;
                column = c;
                readCell(xml, r, c);
            }
        }
    }

    void readCell(PartXml &xml, int row, int column)
    {
        const QString type = xml.attribute(u"t");
        const quint8 look = m_looks.value(xml.attribute(u"s").toInt(), NoDate);
        const int from = xml.depth();
        QString v, formula;
        bool has = false;
        while (xml.next() && xml.depth() >= from) {
            if (xml.starts(u"v")) {
                v = xml.inside();
                has = true;
            } else if (xml.starts(u"is")) {
                v = xml.runs();
                has = true;
            } else if (xml.starts(u"f")) {
                formula = formulaOf(xml, row, column);
            }
        }
        // (an empty <v> is none: a program that does not work them out)
        has = has && (!v.isEmpty() || type == u"str");
        const Value value = has ? valueOf(type, v, look) : Value();
        if (formula.isEmpty() && (value.kind == Value::Blank || (value.kind == Value::Text && value.s.isEmpty())))
            return;
        if (row < 0 || row >= kMaxRows || column < 0)
            bookFault("damaged: a cell of it is nowhere");
        if (column >= kMaxColumns)
            bookFault("wider than the 1,024 columns held here");
        if (type != u"s")
            holds(value.s.size());

        Rows &rows = m_out->rows;
        if (size_t(row) >= rows.size())
            rows.resize(size_t(row) + 1);
        Row &line = rows[size_t(row)];
        if (size_t(column) >= line.size()) {
            m_slots += column + 1 - qint64(line.size());
            if (m_slots > kMaxSlots)
                bookFault("too many cells to hold here");
            line.resize(size_t(column) + 1);
        }
        Cell &cell = line[size_t(column)];
        cell = Cell(formula.isEmpty() ? typed(value) : formula);
        // (a day written out is longer than the one it had room for)
        if (look != NoDate && value.kind == Value::Text && double(value.s.size() + 2) > m_out->widths.value(column, 12))
            m_out->widths.insert(column, double(value.s.size() + 2));
        if (!cell.formula)
            return;
        if (++m_out->formulas > kMaxFormulas)
            bookFault("more formulas than can be held here");
        // (without a saved value, from a program that only writes, it is
        // worked out here)
        if (has) {
            cell.formula->value = value;
            cell.formula->state = FormulaCell::Done;
        }
    }

    // with its =, or empty
    QString formulaOf(PartXml &xml, int row, int column)
    {
        const QString kind = xml.attribute(u"t"), shared = xml.attribute(u"si");
        QString text = xml.inside();
        if (kind == u"dataTable")
            return QString();
        if (!text.isEmpty()) {
            text = u'=' + fromExcel(text);
            if (kind == u"shared")
                m_shared.insert(shared.toInt(), Shared{row, column, text});
        } else if (kind == u"shared") {
            const auto it = m_shared.constFind(shared.toInt());
            if (it != m_shared.constEnd())
                text = moved(it->text, row - it->row, column - it->column);
        }
        m_formulaText += text.size();
        if (m_formulaText > kMaxFormulaText)
            bookFault("more formulas than can be held here");
        return text;
    }

    Value valueOf(const QString &type, const QString &v, quint8 look) const
    {
        if (type == u"s") {
            bool ok = false;
            const int at = v.trimmed().toInt(&ok);
            return Value::text(ok ? m_strings.value(at) : QString());
        }
        if (type == u"str" || type == u"inlineStr" || type == u"d")
            return Value::text(v);
        if (type == u"b")
            return Value::boolean(v.trimmed() == u"1" || v.trimmed() == u"true");
        if (type == u"e") {
            Value e = Value::error("#VALUE!");
            if (v.startsWith(u'#') && v.size() < 20)
                e.s = v;
            return e;
        }
        bool ok = false;
        const double n = v.trimmed().toDouble(&ok);
        if (!ok || !std::isfinite(n))
            return Value::text(v);
        if (look != NoDate) {
            if (const QString when = momentOf(n, look, m_from1904); !when.isNull())
                return Value::text(when);
        }
        return Value::number(n);
    }

    // Which formulas come to here what they came to in Excel. Each is tried
    // on the saved values of the cells it reads, so none waits for another.
    void tryFormulas()
    {
        const AsSaved saved(m_out->rows);
        QElapsedTimer clock;
        clock.start();
        for (Row &row : m_out->rows) {
            for (Cell &c : row) {
                if (!c.formula || c.formula->state != FormulaCell::Done)
                    continue;
                // (one there was no time for is not vouched for)
                c.formula->fixed = clock.elapsed() > kTrying || !sameValue(run(c.formula->formula, saved), c.formula->value);
                m_out->fixed += c.formula->fixed ? 1 : 0;
            }
        }
    }

    struct Shared
    {
        int row, column;
        QString text;
    };
    zip_t *m_zip;
    FileRead *m_out;
    QStringList m_strings;
    QList<quint8> m_looks;
    QHash<int, Shared> m_shared;
    bool m_from1904 = false;
    qint64 m_slots = 0, m_text = 0, m_formulaText = 0;
};

} // namespace

void readBook(const QByteArray &bytes, int sheet, FileRead *out)
{
    out->excel = true;
    if (!bytes.startsWith("PK")) {
        // (what a password locks is in an old kind of box)
        const QString mark = QStringLiteral("EncryptedPackage");
        const bool locked = bytes.contains(QByteArray(reinterpret_cast<const char *>(mark.utf16()), mark.size() * 2));
        out->fault = locked ? QStringLiteral("locked with a password: not read here") : QStringLiteral("an old Excel file (.xls): not read here");
        return;
    }
    zip_error_t error;
    zip_error_init(&error);
    zip_source_t *source = zip_source_buffer_create(bytes.constData(), zip_uint64_t(bytes.size()), 0, &error);
    const ZipFile zip(source ? zip_open_from_source(source, ZIP_RDONLY, &error) : nullptr);
    if (!zip) {
        zip_source_free(source);
        out->fault = QStringLiteral("damaged: it can't be unpacked");
        return;
    }
    try {
        BookReader(zip.get(), out).read(sheet);
    } catch (const BookFault &f) {
        const QStringList sheets = out->sheets;
        const int at = out->sheet;
        const Stamp stamp = out->stamp;
        *out = FileRead();
        out->excel = true;
        out->sheets = sheets;
        out->sheet = at;
        out->stamp = stamp;
        out->fault = f.why;
    }
}

} // namespace criticality::cells
