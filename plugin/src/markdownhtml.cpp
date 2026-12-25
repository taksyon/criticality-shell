// plugin/src/markdownhtml.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "markdownhtml.h"

#include <QBuffer>
#include <QFile>
#include <QHash>
#include <QImage>
#include <QImageReader>
#include <QRegularExpression>
#include <QSet>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextDocumentFragment>
#include <QTextFrame>
#include <QTextList>
#include <QTextTable>
#include <QUrl>

#include <atomic>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

namespace {

// the `<` of a tag, the `!` of a picture, and a `!` before that one:
// noncharacters, which no text that came from elsewhere is meant to hold
// (any it does hold are made U+FFFD first)
const QChar kTag(0xFDE0);
const QChar kPicture(0xFDE1);
const QChar kBang(0xFDE2);

// a text with more tags than this keeps the rest as letters: each tag
// holds cursors the document moves on every edit
const int kMostTags = 2000;
const qint64 kMostBytes = 16 * 1024 * 1024;
const int kMostSide = 8192;
// the most a picture is decoded at, a side: wider than any page it is
// drawn on, and a sixteenth of the memory of the largest file's
const int kDrawnSide = 2048;

const QTextDocument::MarkdownFeatures kFeatures = QTextDocument::MarkdownFeatures::fromInt(int(QTextDocument::MarkdownDialectGitHub) | int(QTextDocument::MarkdownNoHTML));

enum Kind { Unknown, Inline, Block, Table, Void };

Kind kindOf(const QString &name)
{
    static const QHash<QString, Kind> kinds = [] {
        QHash<QString, Kind> k;
        for (const char *n : {"b", "strong", "i", "em", "cite", "var", "dfn", "u", "ins", "s", "del", "strike", "code", "kbd", "samp",
                              "tt", "sup", "sub", "mark", "small", "big", "span", "font", "abbr", "a", "picture"})
            k.insert(QString::fromLatin1(n), Inline);
        for (const char *n : {"p", "div", "center", "h1", "h2", "h3", "h4", "h5", "h6", "details", "summary", "blockquote"})
            k.insert(QString::fromLatin1(n), Block);
        for (const char *n : {"table", "thead", "tbody", "tfoot", "tr", "td", "th"})
            k.insert(QString::fromLatin1(n), Table);
        for (const char *n : {"br", "hr", "img", "wbr", "source"})
            k.insert(QString::fromLatin1(n), Void);
        return k;
    }();
    return kinds.value(name, Unknown);
}

bool isSpace(QChar c)
{
    return c == QLatin1Char(' ') || c == QLatin1Char('\t') || c == QLatin1Char('\n') || c == QLatin1Char('\r');
}

// whether `md` at `at` (just past a `<`) begins a tag this knows, or a comment
bool startsTag(const QString &md, int at)
{
    if (md.mid(at, 3) == QLatin1String("!--"))
        return true;
    if (at < md.size() && md[at] == QLatin1Char('/'))
        ++at;
    int end = at;
    while (end < md.size() && md[end].unicode() < 128 && (md[end].isLetter() || (end > at && md[end].isDigit())))
        ++end;
    if (end == at || kindOf(md.mid(at, end - at).toLower()) == Unknown)
        return false;
    return end == md.size() || isSpace(md[end]) || md[end] == QLatin1Char('/') || md[end] == QLatin1Char('>');
}

// The formats Qt's own parser gives Markdown's code, links, headings,
// quotes, rules and tables, asked of it once: a tag's words then look
// as the same thing written in Markdown would.
struct Parsed {
    QTextCharFormat code, link, heading[6];
    QTextBlockFormat headingBlock[6], quote, rule;
    QTextTableFormat table;
};

QTextCharFormat charIn(QTextDocument &d, const QString &word)
{
    const QTextCursor found = d.find(word);
    QTextCursor at(&d);
    at.setPosition(found.isNull() ? 0 : found.selectionStart() + 1);
    return at.charFormat();
}

const Parsed &parsed()
{
    static const Parsed p = [] {
        Parsed out;
        QTextDocument d;
        d.setMarkdown(QStringLiteral("`zq`"), kFeatures);
        out.code = charIn(d, QStringLiteral("zq"));
        d.setMarkdown(QStringLiteral("[zq](https://a.invalid/)"), kFeatures);
        out.link = charIn(d, QStringLiteral("zq"));
        out.link.setAnchorHref(QString());
        for (int level = 1; level <= 6; ++level) {
            d.setMarkdown(QString(level, QLatin1Char('#')) + QStringLiteral(" zq"), kFeatures);
            out.heading[level - 1] = charIn(d, QStringLiteral("zq"));
            out.headingBlock[level - 1] = d.begin().blockFormat();
        }
        d.setMarkdown(QStringLiteral("> zq"), kFeatures);
        out.quote = d.begin().blockFormat();
        d.setMarkdown(QStringLiteral("a\n\n***\n\nb"), kFeatures);
        for (QTextBlock b = d.begin(); b.isValid(); b = b.next())
            if (b.blockFormat().hasProperty(QTextFormat::BlockTrailingHorizontalRulerWidth))
                out.rule = b.blockFormat();
        d.setMarkdown(QStringLiteral("| a |\n|---|\n| b |"), kFeatures);
        const QList<QTextFrame *> frames = d.rootFrame()->childFrames();
        for (QTextFrame *f : frames)
            if (auto *t = qobject_cast<QTextTable *>(f)) {
                out.table = t->format();
                break;
            }
        out.table.clearColumnWidthConstraints();
        return out;
    }();
    return p;
}

bool isCode(QTextDocument *doc, int pos)
{
    QTextCursor c(doc);
    c.setPosition(pos + 1);
    if (c.charFormat().fontFixedPitch())
        return true;
    const QTextBlockFormat bf = c.blockFormat();
    return bf.hasProperty(QTextFormat::BlockCodeFence) || bf.hasProperty(QTextFormat::BlockCodeLanguage);
}

// a file's bytes as a picture, or nothing: only a regular file, looked at
// before it is opened (a device is never opened) and again once open,
// and only while `left` lasts
QImage readPicture(const QString &path, PictureBudget::Allowance &left)
{
    const QByteArray name = QFile::encodeName(path);
    struct stat st;
    if (path.isEmpty() || ::stat(name.constData(), &st) != 0 || !S_ISREG(st.st_mode) || st.st_size > kMostBytes)
        return {};
    if (left.pictures <= 0) {
        ++left.refused;
        return {};
    }
    const int fd = ::open(name.constData(), O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOCTTY);
    if (fd < 0)
        return {};
    --left.pictures;
    QByteArray bytes;
    if (::fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_size <= kMostBytes) {
        bytes.resize(qsizetype(st.st_size));
        qsizetype got = 0;
        while (got < bytes.size()) {
            const ssize_t n = ::read(fd, bytes.data() + got, size_t(bytes.size() - got));
            if (n <= 0)
                break;
            got += n;
        }
        bytes.truncate(got);
    }
    ::close(fd);
    if (bytes.isEmpty())
        return {};
    QBuffer buf(&bytes);
    buf.open(QIODevice::ReadOnly);
    QImageReader reader(&buf);
    static const QSet<QByteArray> fit = {"png", "jpeg", "jpg", "gif", "webp", "bmp"};
    if (!fit.contains(reader.format().toLower()))
        return {};
    const QSize size = reader.size();
    if (!size.isValid() || size.width() > kMostSide || size.height() > kMostSide)
        return {};
    const qint64 pixels = qint64(size.width()) * size.height();
    if (pixels > left.pixels) {
        ++left.refused;
        return {};
    }
    left.pixels -= pixels;
    // (scaled as it is decoded: a JPEG is read at that size, never whole)
    const int side = qMax(size.width(), size.height());
    if (side > kDrawnSide)
        reader.setScaledSize(QSize(qMax(1, int(qint64(size.width()) * kDrawnSide / side)), qMax(1, int(qint64(size.height()) * kDrawnSide / side))));
    return reader.read();
}

// `src` as a picture on this machine, or nothing: a path (from `folder`
// unless it starts with /) or a file:// URL. An address of any other kind
// is never fetched.
QImage picture(const QString &src, const QString &folder, PictureBudget::Allowance &left)
{
    const QString s = src.trimmed();
    static const QRegularExpression scheme(QStringLiteral("^[A-Za-z][A-Za-z0-9+.-]*:"));
    QString path;
    if (s.startsWith(QLatin1String("file:"), Qt::CaseInsensitive))
        path = QUrl(s).toLocalFile();
    else if (s.isEmpty() || s.startsWith(QLatin1String("//")) || scheme.match(s).hasMatch())
        return {};
    else if (s.startsWith(QLatin1Char('/')))
        path = s;
    else if (!folder.isEmpty())
        path = folder + QLatin1Char('/') + s;
    QImage img = readPicture(path, left);
    if (img.isNull() && !path.isEmpty()) {
        // (as an address: written with %20, or ?raw=true and #dark after it)
        QString plain = path;
        const int cut = plain.indexOf(QRegularExpression(QStringLiteral("[?#]")));
        if (cut > 0)
            plain.truncate(cut);
        plain = QUrl::fromPercentEncoding(plain.toUtf8());
        if (plain != path)
            img = readPicture(plain, left);
    }
    return img;
}

int lengthOf(const QString &v)
{
    bool ok = false;
    QString t = v.trimmed();
    if (t.endsWith(QLatin1String("px")))
        t.chop(2);
    const int n = t.toInt(&ok);
    return ok && n > 0 && n <= kMostSide ? n : 0;
}

// the picture in place of what `c` has selected
void putPicture(QTextCursor &c, const QImage &img, const QHash<QString, QString> &attrs)
{
    static std::atomic<int> made{0};
    const QString name = QStringLiteral("crit-picture:%1").arg(++made);
    // (in the document's own resources: the TextEdit finds it there and
    // never goes looking for the name)
    c.document()->addResource(QTextDocument::ImageResource, QUrl(name), img);
    QTextImageFormat f;
    f.setName(name);
    const int w = lengthOf(attrs.value(QStringLiteral("width"))), h = lengthOf(attrs.value(QStringLiteral("height")));
    if (w > 0)
        f.setWidth(w);
    if (h > 0)
        f.setHeight(h);
    if (w > 0 && h <= 0)
        f.setHeight(qreal(w) * img.height() / qMax(1, img.width()));
    if (h > 0 && w <= 0)
        f.setWidth(qreal(h) * img.width() / qMax(1, img.height()));
    f.setMaximumWidth(QTextLength(QTextLength::PercentageLength, 100));
    c.insertImage(f);
}

// A picture not drawn: its alt text (or its file's name), a link when it
// is on the web.
void putWords(QTextCursor &c, const QString &src, QString alt)
{
    const QString s = src.trimmed();
    if (alt.trimmed().isEmpty()) {
        alt = QUrl(s).fileName();
        if (alt.isEmpty())
            alt = s;
    }
    QTextCharFormat f = c.charFormat();
    if (s.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) || s.startsWith(QLatin1String("https://"), Qt::CaseInsensitive)) {
        f.merge(parsed().link);
        f.setAnchor(true);
        f.setAnchorHref(s);
    }
    c.insertText(alt, f);
}

struct Tag {
    QString name;
    bool close = false;
    bool selfClose = false;
    QHash<QString, QString> attrs;
    QTextCursor sel;
};

struct Pair {
    QString name;
    QHash<QString, QString> attrs;
    QTextCursor open, close; // the tags' letters (no close when implied)
    QTextCursor from, to; // what is inside
    int parent = -1;
    bool ok = true;
};

// Whether a tag of `open` left open ends where `next` begins: HTML lets
// a paragraph, a cell and a row go unclosed.
bool endsAt(const QString &open, const QString &next)
{
    const Kind k = kindOf(next);
    if (open == QLatin1String("p"))
        return k == Block || k == Table;
    if (open == QLatin1String("td") || open == QLatin1String("th"))
        return next == QLatin1String("td") || next == QLatin1String("th") || next == QLatin1String("tr") || next == QLatin1String("thead")
               || next == QLatin1String("tbody") || next == QLatin1String("tfoot");
    if (open == QLatin1String("tr"))
        return next == QLatin1String("tr") || next == QLatin1String("thead") || next == QLatin1String("tbody") || next == QLatin1String("tfoot");
    if (open == QLatin1String("thead") || open == QLatin1String("tbody") || open == QLatin1String("tfoot"))
        return next == QLatin1String("thead") || next == QLatin1String("tbody") || next == QLatin1String("tfoot");
    return false;
}

QTextCursor at(QTextDocument *doc, int pos, bool keep = false)
{
    QTextCursor c(doc);
    c.setPosition(pos);
    c.setKeepPositionOnInsert(keep);
    return c;
}

QTextCursor span(QTextDocument *doc, int from, int to)
{
    QTextCursor c(doc);
    c.setPosition(from);
    c.setPosition(to, QTextCursor::KeepAnchor);
    return c;
}

// A tag that stands for a block taken out with the spaces round it (what
// Markdown made of the line ends there), and its block cut in two where
// it stood mid-line. Returns where it was.
QTextCursor dropBlockTag(QTextCursor sel)
{
    QTextDocument *doc = sel.document();
    const QTextBlock block = sel.block();
    const int start = block.position(), end = block.position() + block.length() - 1;
    int a = sel.selectionStart(), b = sel.selectionEnd();
    while (a > start && doc->characterAt(a - 1) == QLatin1Char(' '))
        --a;
    while (b < end && doc->characterAt(b) == QLatin1Char(' '))
        ++b;
    QTextCursor c = span(doc, a, b);
    c.removeSelectedText();
    if (!c.atBlockStart() && !c.atBlockEnd())
        c.insertBlock();
    return c;
}

// `c` on an empty block of its own
void isolate(QTextCursor &c)
{
    if (!c.atBlockStart())
        c.insertBlock();
    if (!c.atBlockEnd()) {
        c.insertBlock();
        c.movePosition(QTextCursor::PreviousBlock);
    }
}

Qt::Alignment alignOf(const QString &v)
{
    const QString a = v.trimmed().toLower();
    if (a == QLatin1String("center") || a == QLatin1String("middle"))
        return Qt::AlignHCenter;
    if (a == QLatin1String("right"))
        return Qt::AlignRight;
    if (a == QLatin1String("justify"))
        return Qt::AlignJustify;
    if (a == QLatin1String("left"))
        return Qt::AlignLeft;
    return {};
}

// the blocks from `from` to `to` (to's own when it sits at a block's start)
QList<QTextBlock> blocksOf(QTextDocument *doc, int from, int to)
{
    QList<QTextBlock> out;
    if (to > from && doc->findBlock(to).position() == to)
        --to;
    for (QTextBlock b = doc->findBlock(from); b.isValid() && b.position() <= qMax(from, to); b = b.next())
        out << b;
    return out;
}

void removeEmptyBlock(QTextBlock block)
{
    const QTextDocument *doc = block.document();
    if (!block.isValid() || block.length() != 1 || doc->blockCount() < 2 || block.textList()
        || block.blockFormat().hasProperty(QTextFormat::BlockTrailingHorizontalRulerWidth) || QTextCursor(block).currentTable())
        return;
    const QTextBlock next = block.next(), prev = block.previous();
    if (next.isValid() && !QTextCursor(next).currentTable()) {
        QTextCursor c(block);
        c.setBlockFormat(next.blockFormat());
        c.setBlockCharFormat(next.charFormat());
        c.deleteChar();
    } else if (!next.isValid() && prev.isValid() && !QTextCursor(prev).currentTable()) {
        QTextCursor c(block);
        c.deletePreviousChar();
    }
}

QString plainOf(QTextDocument *doc, int from, int to)
{
    QString t = span(doc, from, to).selectedText();
    t.remove(QRegularExpression(QStringLiteral("[\\s\\x{2029}\\x{2028}\\x{fffc}]")));
    return t;
}

// The pairs of `t` make it a table: rows of cells, made again as Qt's
// table in its place. False (and nothing changed) when anything in it
// is outside a cell.
bool makeTable(QTextDocument *doc, const QList<Pair> &pairs, int t)
{
    const Pair &table = pairs[t];
    auto under = [&](int i, int top) {
        for (int p = pairs[i].parent; p >= 0; p = pairs[p].parent)
            if (p == top)
                return true;
        return false;
    };
    QList<int> rows;
    QHash<int, QList<int>> cells;
    for (int i = t + 1; i < pairs.size(); ++i) {
        const Pair &p = pairs[i];
        if (!p.ok || !under(i, t))
            continue;
        if (p.name == QLatin1String("table"))
            return false;
        if (p.name == QLatin1String("tr")) {
            const int up = p.parent;
            if (up != t && !(pairs[up].parent == t && (pairs[up].name == QLatin1String("thead") || pairs[up].name == QLatin1String("tbody") || pairs[up].name == QLatin1String("tfoot"))))
                return false;
            rows << i;
        } else if (p.name == QLatin1String("td") || p.name == QLatin1String("th")) {
            if (p.parent < 0 || pairs[p.parent].name != QLatin1String("tr"))
                return false;
            cells[p.parent] << i;
        }
    }
    int cols = 0;
    QString inCells;
    for (int r : rows) {
        cols = qMax(cols, int(cells.value(r).size()));
        for (int c : cells.value(r))
            inCells += plainOf(doc, pairs[c].from.position(), pairs[c].to.position());
    }
    if (rows.isEmpty() || cols == 0 || inCells != plainOf(doc, table.from.position(), table.to.position()))
        return false;
    QList<QList<QTextDocumentFragment>> frags;
    for (int r : rows) {
        QList<QTextDocumentFragment> row;
        for (int c : cells.value(r))
            row << QTextDocumentFragment(span(doc, pairs[c].from.position(), pairs[c].to.position()));
        frags << row;
    }
    QTextCursor all = span(doc, table.from.position(), table.to.position());
    all.removeSelectedText();
    isolate(all);
    // (from the end of the block before, as Qt's parser puts a table: put
    // on the empty block it would leave that block as a line over it)
    const QTextBlock before = all.block().previous();
    if (before.isValid() && !QTextCursor(before).currentTable() && !before.blockFormat().hasProperty(QTextFormat::BlockTrailingHorizontalRulerWidth))
        all.setPosition(before.position() + before.length() - 1);
    QTextTable *made = all.insertTable(int(rows.size()), cols, parsed().table);
    for (int r = 0; r < rows.size(); ++r) {
        const QList<int> row = cells.value(rows[r]);
        for (int c = 0; c < row.size(); ++c) {
            const QTextTableCell cell = made->cellAt(r, c);
            QTextCursor in = cell.firstCursorPosition();
            const int start = in.position();
            if (!frags[r][c].isEmpty())
                in.insertFragment(frags[r][c]);
            const Pair &p = pairs[row[c]];
            QTextCursor whole = span(doc, start, cell.lastCursorPosition().position());
            if (p.name == QLatin1String("th")) {
                QTextCharFormat bold;
                bold.setFontWeight(QFont::Bold);
                whole.mergeCharFormat(bold);
            }
            if (const Qt::Alignment a = alignOf(p.attrs.value(QStringLiteral("align")))) {
                QTextBlockFormat bf;
                bf.setAlignment(a);
                whole.mergeBlockFormat(bf);
            }
        }
    }
    // (the empty line the table was put before)
    QTextBlock after = made->lastCursorPosition().block().next();
    removeEmptyBlock(after);
    return true;
}

} // namespace

namespace MarkdownHtml {

QString mark(const QString &in)
{
    QString md = in;
    md.replace(kTag, QChar(0xFFFD));
    md.replace(kPicture, QChar(0xFFFD));
    md.replace(kBang, QChar(0xFFFD));
    int signs = 0;
    for (int i = md.indexOf(QLatin1Char('<')); i >= 0 && signs < kMostTags; i = md.indexOf(QLatin1Char('<'), i + 1)) {
        // (`\<` is Markdown's own way to write the letter)
        int slashes = 0;
        while (i - slashes > 0 && md[i - slashes - 1] == QLatin1Char('\\'))
            ++slashes;
        if (slashes % 2 == 0 && startsTag(md, i + 1)) {
            md[i] = kTag;
            ++signs;
        }
    }
    return md;
}

QString unpicture(const QString &md)
{
    static const QRegularExpression marks(QStringLiteral("(!+)\\["));
    QString out;
    out.reserve(md.size() + 1);
    qsizetype at = 0;
    for (auto it = marks.globalMatch(md); it.hasNext();) {
        const QRegularExpressionMatch m = it.next();
        out += QStringView(md).mid(at, m.capturedStart() - at);
        int bangs = m.capturedLength(1);
        // (`\!` is a `!` in Markdown, not a picture's)
        int slashes = 0;
        while (m.capturedStart() - slashes > 0 && md[m.capturedStart() - slashes - 1] == QLatin1Char('\\'))
            ++slashes;
        if (slashes % 2 == 1) {
            out += QLatin1Char('!');
            --bangs;
        }
        if (bangs > 0) {
            out += QString(bangs - 1, kBang);
            out += QLatin1Char('[');
            out += kPicture;
        } else {
            out += QLatin1Char('[');
        }
        at = m.capturedEnd();
    }
    out += QStringView(md).mid(at);
    return out;
}

int apply(QTextDocument *doc, const QString &folder, PictureBudget::Allowance &left)
{
    if (!doc)
        return 0;
    static const QRegularExpression tagRe(QStringLiteral(
        "(/?)([A-Za-z][A-Za-z0-9]*)((?:\\s+[^\\s\"'>/=]+(?:\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s\"'=<>`]+))?)*)\\s*(/?)>"));
    static const QRegularExpression attrRe(QStringLiteral("([^\\s\"'>/=]+)(?:\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'=<>`]+)))?"));

    QTextCursor edit(doc);
    edit.beginEditBlock();

    // The tags, in the order they come (none in what is code), and the
    // comments.
    QList<Tag> tags;
    QList<QTextCursor> comments;
    for (int from = 0;;) {
        const QTextCursor found = doc->find(QString(kTag), from);
        if (found.isNull() || tags.size() + comments.size() >= kMostTags)
            break;
        const int pos = found.selectionStart();
        from = pos + 1;
        if (isCode(doc, pos))
            continue;
        const QTextBlock block = doc->findBlock(pos);
        const QString text = block.text();
        const int i = pos - block.position();
        if (text.mid(i + 1, 3) == QLatin1String("!--")) {
            const QTextCursor end = doc->find(QStringLiteral("-->"), pos + 4);
            if (end.isNull())
                continue;
            comments << span(doc, pos, end.selectionEnd());
            comments.last().setKeepPositionOnInsert(true);
            from = end.selectionEnd();
            continue;
        }
        const QRegularExpressionMatch m = tagRe.match(text, i + 1, QRegularExpression::NormalMatch, QRegularExpression::AnchorAtOffsetMatchOption);
        if (!m.hasMatch())
            continue;
        Tag tag;
        tag.name = m.captured(2).toLower();
        if (kindOf(tag.name) == Unknown)
            continue;
        tag.close = !m.captured(1).isEmpty();
        tag.selfClose = !m.captured(4).isEmpty();
        for (auto a = attrRe.globalMatch(m.captured(3)); a.hasNext();) {
            const QRegularExpressionMatch am = a.next();
            const QString v = am.hasCaptured(2) ? am.captured(2) : am.hasCaptured(3) ? am.captured(3) : am.captured(4);
            tag.attrs.insert(am.captured(1).toLower(), v);
        }
        // (a tag's letters never take in what is put down at their end:
        // a picture put where the next tag was is not that tag's)
        tag.sel = span(doc, pos, block.position() + m.capturedEnd());
        tag.sel.setKeepPositionOnInsert(true);
        tags << tag;
    }

    // Tags into pairs, an open one with the close that ends it.
    QList<Pair> pairs;
    QList<int> stack;
    QList<QTextCursor> voids, strays;
    QList<QString> voidNames;
    QList<QHash<QString, QString>> voidAttrs;
    auto endAt = [&](int p, int pos) {
        pairs[p].to = at(doc, pos, true);
    };
    for (const Tag &tag : std::as_const(tags)) {
        const Kind kind = kindOf(tag.name);
        if (kind == Void) {
            if (!tag.close) {
                voids << tag.sel;
                voidNames << tag.name;
                voidAttrs << tag.attrs;
            } else if (tag.name == QLatin1String("br")) {
                // (</br> is read as <br> by every browser)
                voids << tag.sel;
                voidNames << tag.name;
                voidAttrs << tag.attrs;
            }
            continue;
        }
        if (!tag.close) {
            while (!stack.isEmpty() && endsAt(pairs[stack.last()].name, tag.name))
                endAt(stack.takeLast(), tag.sel.selectionStart());
            if (tag.selfClose) {
                if (kind != Inline)
                    strays << tag.sel;
                continue;
            }
            Pair p;
            p.name = tag.name;
            p.attrs = tag.attrs;
            p.open = tag.sel;
            p.from = at(doc, tag.sel.selectionEnd());
            p.parent = stack.isEmpty() ? -1 : stack.last();
            pairs << p;
            stack << int(pairs.size() - 1);
            continue;
        }
        int k = int(stack.size()) - 1;
        while (k >= 0 && pairs[stack[k]].name != tag.name)
            --k;
        if (k < 0) {
            // (a block's stray close says nothing: one whose open was in
            // another paragraph, past a block of code)
            if (kind != Inline)
                strays << tag.sel;
            continue;
        }
        while (int(stack.size()) - 1 > k) {
            const int p = stack.takeLast();
            if (kindOf(pairs[p].name) == Inline)
                pairs[p].ok = false;
            else
                endAt(p, tag.sel.selectionStart());
        }
        const int p = stack.takeLast();
        pairs[p].close = tag.sel;
        endAt(p, tag.sel.selectionStart());
    }
    while (!stack.isEmpty()) {
        const int p = stack.takeLast();
        if (kindOf(pairs[p].name) == Inline)
            pairs[p].ok = false;
        else
            endAt(p, doc->characterCount() - 1);
    }

    // The words' own formats.
    const Parsed &look = parsed();
    for (const Pair &p : std::as_const(pairs)) {
        if (!p.ok)
            continue;
        const QString &n = p.name;
        QTextCharFormat f;
        if (n == QLatin1String("b") || n == QLatin1String("strong") || n == QLatin1String("mark") || n == QLatin1String("summary"))
            f.setFontWeight(QFont::Bold);
        else if (n == QLatin1String("i") || n == QLatin1String("em") || n == QLatin1String("cite") || n == QLatin1String("var") || n == QLatin1String("dfn"))
            f.setFontItalic(true);
        else if (n == QLatin1String("u") || n == QLatin1String("ins"))
            f.setFontUnderline(true);
        else if (n == QLatin1String("s") || n == QLatin1String("del") || n == QLatin1String("strike"))
            f.setFontStrikeOut(true);
        else if (n == QLatin1String("code") || n == QLatin1String("kbd") || n == QLatin1String("samp") || n == QLatin1String("tt"))
            f = look.code;
        else if (n == QLatin1String("sup"))
            f.setVerticalAlignment(QTextCharFormat::AlignSuperScript);
        else if (n == QLatin1String("sub"))
            f.setVerticalAlignment(QTextCharFormat::AlignSubScript);
        else if (n == QLatin1String("a") && !p.attrs.value(QStringLiteral("href")).trimmed().isEmpty()) {
            f = look.link;
            f.setAnchor(true);
            f.setAnchorHref(p.attrs.value(QStringLiteral("href")).trimmed());
        } else if (n.size() == 2 && n[0] == QLatin1Char('h') && n[1] >= QLatin1Char('1') && n[1] <= QLatin1Char('6'))
            f = look.heading[n[1].unicode() - '1'];
        if (f.properties().isEmpty())
            continue;
        span(doc, p.from.position(), p.to.position()).mergeCharFormat(f);
    }

    // Pictures (and the links Markdown's pictures were made), breaks, rules.
    int drawn = 0;
    QList<QTextCursor> rules;
    for (int v = 0; v < voids.size(); ++v) {
        QTextCursor c = voids[v];
        const QString &n = voidNames[v];
        if (n == QLatin1String("br")) {
            c.insertText(QString(QChar::LineSeparator));
        } else if (n == QLatin1String("img")) {
            const QString src = voidAttrs[v].value(QStringLiteral("src"));
            const QImage img = picture(src, folder, left);
            if (!img.isNull()) {
                putPicture(c, img, voidAttrs[v]);
                ++drawn;
            } else {
                c.removeSelectedText();
                putWords(c, src, voidAttrs[v].value(QStringLiteral("alt")));
            }
        } else if (n == QLatin1String("hr")) {
            rules << c;
        } else {
            c.removeSelectedText();
        }
    }
    for (int from = 0;;) {
        const QTextCursor found = doc->find(QString(kPicture), from);
        if (found.isNull())
            break;
        const int pos = found.selectionStart();
        from = pos + 1;
        QTextCursor c = at(doc, pos + 1);
        const QTextCharFormat f = c.charFormat();
        if (isCode(doc, pos) || !f.isAnchor())
            continue;
        const QString href = f.anchorHref();
        const QTextBlock block = c.block();
        const int end = block.position() + block.length() - 1;
        int last = pos + 1;
        while (last < end) {
            const QTextCharFormat next = at(doc, last + 1).charFormat();
            if (!next.isAnchor() || next.anchorHref() != href)
                break;
            ++last;
        }
        const QImage img = picture(href, folder, left);
        if (img.isNull()) {
            span(doc, pos, pos + 1).removeSelectedText();
            continue;
        }
        QTextCursor sel = span(doc, pos, last);
        putPicture(sel, img, {});
        ++drawn;
    }

    // The tags themselves taken out: comments and inline ones as they
    // stand, a block's with its line made a block of its own.
    QList<QTextCursor> emptied;
    for (QTextCursor c : std::as_const(comments)) {
        c.removeSelectedText();
        // (one space where the comment stood between two)
        if (c.position() > 0 && doc->characterAt(c.position() - 1) == QLatin1Char(' ') && doc->characterAt(c.position()) == QLatin1Char(' '))
            c.deleteChar();
        emptied << c;
    }
    for (const Pair &p : std::as_const(pairs)) {
        if (!p.ok || kindOf(p.name) != Inline)
            continue;
        for (QTextCursor c : {p.open, p.close})
            if (!c.isNull()) {
                c.removeSelectedText();
                emptied << c;
            }
    }
    for (const Pair &p : std::as_const(pairs)) {
        if (!p.ok || kindOf(p.name) == Inline)
            continue;
        for (const QTextCursor &c : {p.open, p.close})
            if (!c.isNull())
                emptied << dropBlockTag(c);
    }
    for (const QTextCursor &c : std::as_const(strays))
        emptied << dropBlockTag(c);
    for (const QTextCursor &c : std::as_const(rules)) {
        QTextCursor r = dropBlockTag(c);
        isolate(r);
        r.setBlockFormat(look.rule);
    }

    // Blocks: alignment, headings, quotes, a summary's mark.
    for (const Pair &p : std::as_const(pairs)) {
        if (!p.ok || kindOf(p.name) != Block)
            continue;
        const QString &n = p.name;
        const QList<QTextBlock> blocks = blocksOf(doc, p.from.position(), p.to.position());
        Qt::Alignment align = n == QLatin1String("center") ? Qt::AlignHCenter : alignOf(p.attrs.value(QStringLiteral("align")));
        for (const QTextBlock &b : blocks) {
            QTextCursor c(b);
            if (n.size() == 2 && n[0] == QLatin1Char('h') && n[1] >= QLatin1Char('1') && n[1] <= QLatin1Char('6'))
                c.mergeBlockFormat(look.headingBlock[n[1].unicode() - '1']);
            if (n == QLatin1String("blockquote")) {
                QTextBlockFormat q = look.quote;
                q.setProperty(QTextFormat::BlockQuoteLevel, b.blockFormat().intProperty(QTextFormat::BlockQuoteLevel) + 1);
                q.setLeftMargin(look.quote.leftMargin() * q.intProperty(QTextFormat::BlockQuoteLevel));
                c.mergeBlockFormat(q);
            }
            if (align) {
                QTextBlockFormat a;
                a.setAlignment(align);
                c.mergeBlockFormat(a);
            }
        }
        if (n == QLatin1String("summary") && !blocks.isEmpty()) {
            // (a details' words are always shown: the mark says what it was)
            QTextCursor c(blocks.first());
            QTextCharFormat bold = c.charFormat();
            bold.setFontWeight(QFont::Bold);
            c.insertText(QStringLiteral("\u25BE "), bold);
        }
    }

    // Tables, made again as tables (what is not one stays as words).
    for (int t = 0; t < pairs.size(); ++t)
        if (pairs[t].ok && pairs[t].name == QLatin1String("table"))
            makeTable(doc, pairs, t);

    // Every sign left is a letter again: a tag in code or one not taken,
    // a picture in code or one Markdown did not make a link.
    for (int from = 0;;) {
        QTextCursor found = doc->find(QString(kTag), from);
        if (found.isNull())
            break;
        from = found.selectionStart();
        found.insertText(QStringLiteral("<"));
    }
    for (int from = 0;;) {
        QTextCursor found = doc->find(QString(kPicture), from);
        if (found.isNull())
            break;
        const int pos = found.selectionStart();
        if (pos > 0 && doc->characterAt(pos - 1) == QLatin1Char('[')) {
            QTextCursor two = span(doc, pos - 1, pos + 1);
            two.insertText(QStringLiteral("!["));
        } else {
            found.removeSelectedText();
        }
        from = pos;
    }
    for (int from = 0;;) {
        QTextCursor found = doc->find(QString(kBang), from);
        if (found.isNull())
            break;
        from = found.selectionStart();
        found.insertText(QStringLiteral("!"));
    }

    // a block that held only tags or a comment takes no line
    for (const QTextCursor &c : std::as_const(emptied))
        removeEmptyBlock(c.block());

    // Qt Quick draws a line of nothing but pictures at the left whatever
    // its alignment says (a centred logo): a no-break space before them
    // gives the line words to be placed by
    if (drawn > 0)
        for (QTextBlock b = doc->begin(); b.isValid(); b = b.next()) {
            const Qt::Alignment a = b.blockFormat().alignment() & Qt::AlignHorizontal_Mask;
            if (!(a & (Qt::AlignHCenter | Qt::AlignRight)))
                continue;
            const QString text = b.text();
            if (!text.contains(QChar::ObjectReplacementCharacter) || !QString(text).remove(QChar::ObjectReplacementCharacter).trimmed().isEmpty())
                continue;
            QTextCursor c(b);
            c.insertText(QString(QChar::Nbsp));
        }

    edit.endEditBlock();
    return drawn;
}

} // namespace MarkdownHtml
