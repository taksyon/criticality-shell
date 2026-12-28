// plugin/src/excelwrite.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "excelpart.h"

#include <QBuffer>
#include <QRegularExpression>
#include <QXmlStreamWriter>

#include <algorithm>
#include <memory>

namespace criticality::cells {

namespace {

// The number format that shows a number as it was typed ("007", "1.50",
// "$1,200", "8%"); empty when Excel's own way does.
QString formatFor(QStringView raw)
{
    raw = raw.trimmed();
    if (raw.startsWith(u'-') || raw.startsWith(u'+'))
        raw = raw.sliced(1);
    QString before;
    if (!raw.isEmpty() && QStringView(u"$£€").contains(raw.first(1))) {
        before = u'"' + raw.first(1).toString() + u'"';
        raw = raw.sliced(1);
    }
    const bool percent = raw.endsWith(u'%');
    if (percent)
        raw.chop(1);
    if (raw.contains(u'e', Qt::CaseInsensitive))
        return QString();
    const qsizetype dot = raw.indexOf(u'.');
    const QStringView whole = dot < 0 ? raw : raw.first(dot), part = dot < 0 ? QStringView() : raw.sliced(dot + 1);
    const bool threes = whole.contains(u','), zeros = whole.size() > 1 && whole.startsWith(u'0');
    if (whole.size() > 20 || part.size() > 15 || (before.isEmpty() && !percent && !threes && !zeros && !part.endsWith(u'0')))
        return QString();
    return before + (threes ? QStringLiteral("#,##0") : zeros ? QString(whole.size(), u'0') : QStringLiteral("0"))
        + (part.isEmpty() ? QString() : u'.' + QString(part.size(), u'0')) + (percent ? QStringLiteral("%") : QString());
}

// letters XML has not, as _x000B_
QString escaped(const QString &s)
{
    static const QRegularExpression odd(QStringLiteral("[\\x{0}-\\x{8}\\x{b}-\\x{1f}\\x{fffe}\\x{ffff}]|_(?=x[0-9A-Fa-f]{4}_)"));
    if (s.isValidUtf16() && !s.contains(odd))
        return s;
    // (half a letter is made a mark for one)
    const QString whole = QString::fromUtf8(s.toUtf8());
    QString out;
    qsizetype at = 0;
    for (auto it = odd.globalMatch(whole); it.hasNext();) {
        const auto m = it.next();
        out += QStringView(whole).sliced(at, m.capturedStart() - at)
            + QStringLiteral("_x%1_").arg(uint(m.capturedView().at(0).unicode()), 4, 16, QLatin1Char('0')).toUpper().replace(1, 1, u'x');
        at = m.capturedEnd();
    }
    return out + QStringView(whole).sliced(at);
}

QString sheetName(QString name)
{
    static const QRegularExpression not_(QStringLiteral("[\\[\\]:*?/\\\\\\x{0}-\\x{1f}]"));
    name = name.replace(not_, QStringLiteral(" ")).left(31).trimmed();
    while (name.startsWith(u'\''))
        name.remove(0, 1);
    while (name.endsWith(u'\'') || (!name.isEmpty() && name.back().isHighSurrogate()))
        name.chop(1);
    return name.isEmpty() || name.compare(u"history", Qt::CaseInsensitive) == 0 ? QStringLiteral("Sheet1") : name;
}

const QString kMainXml = QStringLiteral("http://schemas.openxmlformats.org/spreadsheetml/2006/main");
const QString kLinkXml = QStringLiteral("http://schemas.openxmlformats.org/officeDocument/2006/relationships");
const QString kPartLinks = QStringLiteral("http://schemas.openxmlformats.org/package/2006/relationships");

template<typename Write>
QByteArray partOf(const Write &write)
{
    QByteArray bytes;
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::WriteOnly);
    QXmlStreamWriter xml(&buffer);
    xml.writeStartDocument(QStringLiteral("1.0"), true);
    write(xml);
    xml.writeEndDocument();
    if (xml.hasError())
        bookFault("a text in it can't be put in an Excel file");
    return bytes;
}

QByteArray linksPart(const QList<QPair<QString, QString>> &to)
{
    return partOf([&](QXmlStreamWriter &xml) {
        xml.writeStartElement(QStringLiteral("Relationships"));
        xml.writeDefaultNamespace(kPartLinks);
        for (qsizetype i = 0; i < to.size(); ++i) {
            xml.writeEmptyElement(QStringLiteral("Relationship"));
            xml.writeAttribute(QStringLiteral("Id"), QStringLiteral("rId%1").arg(i + 1));
            xml.writeAttribute(QStringLiteral("Type"), kLinkXml + u'/' + to.at(i).first);
            xml.writeAttribute(QStringLiteral("Target"), to.at(i).second);
        }
        xml.writeEndElement();
    });
}

QByteArray cellsPart(const QList<BookCell> &cells, const QHash<int, qreal> &widths, QStringList *formats)
{
    QHash<QString, int> known;
    const auto styleOf = [&](const QString &format) {
        if (format.isEmpty())
            return 0;
        auto it = known.constFind(format);
        if (it == known.constEnd()) {
            // (Excel takes some two hundred of them)
            if (known.size() >= 150)
                return 0;
            *formats << format;
            it = known.insert(format, int(formats->size()));
        }
        return *it;
    };
    QByteArray bytes;
    bytes = partOf([&](QXmlStreamWriter &xml) {
        const auto text = [&xml](const QString &s) {
            if (s.size() > kMaxText)
                bookFault("a cell holds more text than Excel takes (32,767 characters)");
            xml.writeAttribute(QStringLiteral("t"), QStringLiteral("inlineStr"));
            xml.writeStartElement(QStringLiteral("is"));
            xml.writeStartElement(QStringLiteral("t"));
            xml.writeAttribute(QStringLiteral("xml:space"), QStringLiteral("preserve"));
            xml.writeCharacters(escaped(s));
            xml.writeEndElement();
            xml.writeEndElement();
        };
        const auto plain = [&xml](const char *type, const QString &v) {
            if (*type)
                xml.writeAttribute(QStringLiteral("t"), QLatin1StringView(type));
            xml.writeTextElement(QStringLiteral("v"), v);
        };
        const auto number = [](double n) { return typed(Value::number(n)); };

        xml.writeStartElement(QStringLiteral("worksheet"));
        xml.writeDefaultNamespace(kMainXml);
        if (!widths.isEmpty()) {
            QList<int> columns = widths.keys();
            std::sort(columns.begin(), columns.end());
            xml.writeStartElement(QStringLiteral("cols"));
            for (const int c : std::as_const(columns)) {
                xml.writeEmptyElement(QStringLiteral("col"));
                xml.writeAttribute(QStringLiteral("min"), QString::number(c + 1));
                xml.writeAttribute(QStringLiteral("max"), QString::number(c + 1));
                xml.writeAttribute(QStringLiteral("width"), QString::number(widths.value(c), 'f', 2));
                xml.writeAttribute(QStringLiteral("customWidth"), QStringLiteral("1"));
            }
            xml.writeEndElement();
        }
        xml.writeStartElement(QStringLiteral("sheetData"));
        int row = -1;
        for (const BookCell &it : cells) {
            if (it.row != row) {
                if (row >= 0)
                    xml.writeEndElement();
                row = it.row;
                xml.writeStartElement(QStringLiteral("row"));
                xml.writeAttribute(QStringLiteral("r"), QString::number(row + 1));
                if (xml.device()->pos() > kMaxPart)
                    bookFault("too large for an Excel file from here");
            }
            xml.writeStartElement(QStringLiteral("c"));
            xml.writeAttribute(QStringLiteral("r"), columnName(it.column) + QString::number(it.row + 1));
            // (a formula Excel would call damaged goes as the text it is)
            const bool isFormula = it.raw.size() > 1 && it.raw.startsWith(u'=');
            const QString formula = isFormula ? toExcel(it.raw) : QString();
            if (isFormula && formula.isEmpty()) {
                text(it.raw);
            } else if (isFormula) {
                static const QStringList errors{QStringLiteral("#REF!"), QStringLiteral("#DIV/0!"), QStringLiteral("#VALUE!"),
                                                QStringLiteral("#NAME?"), QStringLiteral("#NUM!"), QStringLiteral("#N/A")};
                const Value &v = it.value;
                const bool error = v.kind == Value::Error;
                const bool says = it.known && (!error || errors.contains(v.s));
                if (says && v.kind != Value::Number && v.kind != Value::Blank)
                    xml.writeAttribute(QStringLiteral("t"), error ? QStringLiteral("e") : v.kind == Value::Boolean ? QStringLiteral("b") : QStringLiteral("str"));
                xml.writeTextElement(QStringLiteral("f"), formula);
                if (says)
                    xml.writeTextElement(QStringLiteral("v"), v.kind == Value::Number || v.kind == Value::Blank ? number(v.n) : v.kind == Value::Boolean ? QString::number(v.n != 0) : escaped(v.s));
            } else {
                const Cell cell(it.raw);
                if (cell.kind == Value::Number) {
                    if (const int style = styleOf(formatFor(it.raw)); style > 0)
                        xml.writeAttribute(QStringLiteral("s"), QString::number(style));
                    plain("", number(cell.n));
                } else if (cell.kind == Value::Boolean) {
                    plain("b", cell.n != 0 ? QStringLiteral("1") : QStringLiteral("0"));
                } else {
                    text(cell.literal().s);
                }
            }
            xml.writeEndElement();
        }
        if (row >= 0)
            xml.writeEndElement();
        xml.writeEndElement();
        xml.writeEndElement();
    });
    return bytes;
}

QByteArray stylesPart(const QStringList &formats)
{
    return partOf([&](QXmlStreamWriter &xml) {
        const auto one = [&xml](const char *list, const auto &inside) {
            xml.writeStartElement(QLatin1StringView(list));
            xml.writeAttribute(QStringLiteral("count"), QStringLiteral("1"));
            inside();
            xml.writeEndElement();
        };
        const auto xf = [&xml](int format, bool ofCell) {
            xml.writeEmptyElement(QStringLiteral("xf"));
            xml.writeAttribute(QStringLiteral("numFmtId"), QString::number(format));
            for (const char *zero : {"fontId", "fillId", "borderId"})
                xml.writeAttribute(QLatin1StringView(zero), QStringLiteral("0"));
            if (ofCell)
                xml.writeAttribute(QStringLiteral("xfId"), QStringLiteral("0"));
            if (format > 0)
                xml.writeAttribute(QStringLiteral("applyNumberFormat"), QStringLiteral("1"));
        };
        xml.writeStartElement(QStringLiteral("styleSheet"));
        xml.writeDefaultNamespace(kMainXml);
        if (!formats.isEmpty()) {
            xml.writeStartElement(QStringLiteral("numFmts"));
            xml.writeAttribute(QStringLiteral("count"), QString::number(formats.size()));
            for (qsizetype i = 0; i < formats.size(); ++i) {
                xml.writeEmptyElement(QStringLiteral("numFmt"));
                xml.writeAttribute(QStringLiteral("numFmtId"), QString::number(164 + i));
                xml.writeAttribute(QStringLiteral("formatCode"), formats.at(i));
            }
            xml.writeEndElement();
        }
        one("fonts", [&] {
            xml.writeStartElement(QStringLiteral("font"));
            xml.writeEmptyElement(QStringLiteral("sz"));
            xml.writeAttribute(QStringLiteral("val"), QStringLiteral("11"));
            xml.writeEmptyElement(QStringLiteral("name"));
            xml.writeAttribute(QStringLiteral("val"), QStringLiteral("Calibri"));
            xml.writeEndElement();
        });
        xml.writeStartElement(QStringLiteral("fills"));
        xml.writeAttribute(QStringLiteral("count"), QStringLiteral("2"));
        for (const char *fill : {"none", "gray125"}) {
            xml.writeStartElement(QStringLiteral("fill"));
            xml.writeEmptyElement(QStringLiteral("patternFill"));
            xml.writeAttribute(QStringLiteral("patternType"), QLatin1StringView(fill));
            xml.writeEndElement();
        }
        xml.writeEndElement();
        one("borders", [&] { xml.writeEmptyElement(QStringLiteral("border")); });
        one("cellStyleXfs", [&] { xf(0, false); });
        xml.writeStartElement(QStringLiteral("cellXfs"));
        xml.writeAttribute(QStringLiteral("count"), QString::number(formats.size() + 1));
        xf(0, true);
        for (qsizetype i = 0; i < formats.size(); ++i)
            xf(int(164 + i), true);
        xml.writeEndElement();
        one("cellStyles", [&] {
            xml.writeEmptyElement(QStringLiteral("cellStyle"));
            xml.writeAttribute(QStringLiteral("name"), QStringLiteral("Normal"));
            xml.writeAttribute(QStringLiteral("xfId"), QStringLiteral("0"));
            xml.writeAttribute(QStringLiteral("builtinId"), QStringLiteral("0"));
        });
        xml.writeEndElement();
    });
}

QByteArray zipped(const QList<QPair<QString, QByteArray>> &parts)
{
    zip_error_t error;
    zip_error_init(&error);
    zip_source_t *memory = zip_source_buffer_create(nullptr, 0, 0, &error);
    if (!memory)
        bookFault("no memory to pack it in");
    zip_source_keep(memory);
    const std::unique_ptr<zip_source_t, void (*)(zip_source_t *)> held(memory, zip_source_free);
    zip_t *zip = zip_open_from_source(memory, ZIP_TRUNCATE, &error);
    if (!zip) {
        zip_source_free(memory);
        bookFault("it can't be packed");
    }
    for (const auto &[name, bytes] : parts) {
        // (`parts` outlives the zip: nothing is copied)
        zip_source_t *from = zip_source_buffer(zip, bytes.constData(), zip_uint64_t(bytes.size()), 0);
        if (!from || zip_file_add(zip, name.toUtf8().constData(), from, ZIP_FL_ENC_UTF_8) < 0) {
            zip_source_free(from);
            zip_discard(zip);
            bookFault("it can't be packed");
        }
    }
    if (zip_close(zip) != 0) {
        zip_discard(zip);
        bookFault("it can't be packed");
    }
    zip_stat_t stat;
    if (zip_source_stat(memory, &stat) != 0 || zip_source_open(memory) != 0)
        bookFault("it can't be packed");
    QByteArray out(qsizetype(stat.size), Qt::Uninitialized);
    const zip_int64_t got = zip_source_read(memory, out.data(), stat.size);
    zip_source_close(memory);
    if (got != zip_int64_t(stat.size))
        bookFault("it can't be packed");
    return out;
}

} // namespace

QByteArray writeBook(const QList<BookCell> &cells, const QString &name, const QHash<int, qreal> &widths, QString *fault)
{
    try {
        QStringList formats;
        const QByteArray sheet = cellsPart(cells, widths, &formats);
        const QString type = QStringLiteral("application/vnd.openxmlformats-officedocument.spreadsheetml.");
        const QByteArray types = partOf([&](QXmlStreamWriter &xml) {
            xml.writeStartElement(QStringLiteral("Types"));
            xml.writeDefaultNamespace(QStringLiteral("http://schemas.openxmlformats.org/package/2006/content-types"));
            const auto put = [&xml](const char *what, const char *key, const QString &of, const QString &is) {
                xml.writeEmptyElement(QLatin1StringView(what));
                xml.writeAttribute(QLatin1StringView(key), of);
                xml.writeAttribute(QStringLiteral("ContentType"), is);
            };
            put("Default", "Extension", QStringLiteral("rels"), QStringLiteral("application/vnd.openxmlformats-package.relationships+xml"));
            put("Default", "Extension", QStringLiteral("xml"), QStringLiteral("application/xml"));
            put("Override", "PartName", QStringLiteral("/xl/workbook.xml"), type + QStringLiteral("sheet.main+xml"));
            put("Override", "PartName", QStringLiteral("/xl/worksheets/sheet1.xml"), type + QStringLiteral("worksheet+xml"));
            put("Override", "PartName", QStringLiteral("/xl/styles.xml"), type + QStringLiteral("styles+xml"));
            xml.writeEndElement();
        });
        const QByteArray book = partOf([&](QXmlStreamWriter &xml) {
            xml.writeStartElement(QStringLiteral("workbook"));
            xml.writeDefaultNamespace(kMainXml);
            xml.writeNamespace(kLinkXml, QStringLiteral("r"));
            xml.writeStartElement(QStringLiteral("sheets"));
            xml.writeEmptyElement(QStringLiteral("sheet"));
            xml.writeAttribute(QStringLiteral("name"), sheetName(name));
            xml.writeAttribute(QStringLiteral("sheetId"), QStringLiteral("1"));
            xml.writeAttribute(kLinkXml, QStringLiteral("id"), QStringLiteral("rId1"));
            xml.writeEndElement();
            // (worked out anew as it is opened)
            xml.writeEmptyElement(QStringLiteral("calcPr"));
            xml.writeAttribute(QStringLiteral("fullCalcOnLoad"), QStringLiteral("1"));
            xml.writeEndElement();
        });
        const QByteArray out = zipped({{QStringLiteral("[Content_Types].xml"), types},
                                       {QStringLiteral("_rels/.rels"), linksPart({{QStringLiteral("officeDocument"), QStringLiteral("xl/workbook.xml")}})},
                                       {QStringLiteral("xl/workbook.xml"), book},
                                       {QStringLiteral("xl/_rels/workbook.xml.rels"),
                                        linksPart({{QStringLiteral("worksheet"), QStringLiteral("worksheets/sheet1.xml")}, {QStringLiteral("styles"), QStringLiteral("styles.xml")}})},
                                       {QStringLiteral("xl/styles.xml"), stylesPart(formats)},
                                       {QStringLiteral("xl/worksheets/sheet1.xml"), sheet}});
        if (out.size() > kMaxBook)
            bookFault("too large for an Excel file from here");
        return out;
    } catch (const BookFault &f) {
        *fault = f.why;
        return {};
    }
}

bool endsAsBook(const QString &path)
{
    static const QRegularExpression ending(QStringLiteral("\\.(xls|xlt|xlsx|xlsm|xlsb|xltx|xltm|xla|xlam|ods|ots|fods|numbers)$"), QRegularExpression::CaseInsensitiveOption);
    return ending.match(path).hasMatch();
}

} // namespace criticality::cells
