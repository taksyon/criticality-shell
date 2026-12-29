// plugin/src/markdownink.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "markdownink.h"
#include "markdownhtml.h"
#include "markdowntasks.h"
#include "pathlinks.h"

#include <QImage>
#include <QRegularExpression>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextList>
#include <QTextTable>

#include <algorithm>

namespace {

// GitHub's dialect as the TextEdit's own MarkdownText has it, less HTML:
// a `<` is a letter, whatever follows it
const QTextDocument::MarkdownFeatures kFeatures = QTextDocument::MarkdownFeatures::fromInt(int(QTextDocument::MarkdownDialectGitHub) | int(QTextDocument::MarkdownNoHTML));

// what marks a link made of a path here, so it is not made again
constexpr int kPathLink = QTextFormat::UserProperty + 1;

int picturesIn(const QTextDocument *doc)
{
    int n = 0;
    const QList<QTextFormat> formats = doc->allFormats();
    for (const QTextFormat &f : formats)
        if (f.isImageFormat() || f.objectType() == QTextFormat::ImageObject)
            ++n;
    return n;
}

} // namespace

MarkdownInk::~MarkdownInk()
{
    giveBack();
}

void MarkdownInk::giveBack()
{
    if (m_budget)
        m_budget->give(m_spent);
    m_spent = {};
}

void MarkdownInk::setBudget(PictureBudget *b)
{
    if (b == m_budget)
        return;
    giveBack();
    m_budget = b;
    emit budgetChanged();
    // (a paragraph laid out before its budget came drew no pictures)
    if (m_fills && m_html)
        render();
}

void MarkdownInk::setDocument(QQuickTextDocument *d)
{
    if (d == m_quick)
        return;
    if (m_doc)
        disconnect(m_doc, nullptr, this, nullptr);
    m_quick = d;
    m_doc = d ? d->textDocument() : nullptr;
    if (m_doc)
        connect(m_doc, &QTextDocument::contentsChanged, this, &MarkdownInk::schedule);
    emit documentChanged();
    if (m_fills)
        render();
    schedule();
}

void MarkdownInk::setMarkdown(const QString &md)
{
    if (m_fills && md == m_markdown)
        return;
    m_markdown = md;
    m_fills = true;
    emit markdownChanged();
    render();
}

void MarkdownInk::setCodeFace(const QString &f)
{
    if (f == m_codeFace)
        return;
    m_codeFace = f;
    emit codeFaceChanged();
    schedule();
}

void MarkdownInk::setHtml(bool on)
{
    if (on == m_html)
        return;
    m_html = on;
    emit htmlChanged();
    if (m_fills)
        render();
}

void MarkdownInk::setFolder(const QString &f)
{
    if (f == m_folder)
        return;
    m_folder = f;
    emit folderChanged();
    if (m_fills && (m_html || m_paths))
        render();
}

void MarkdownInk::setPaths(bool on)
{
    if (on == m_paths)
        return;
    m_paths = on;
    disconnect(m_known);
    m_waiting.clear();
    if (on)
        m_known = connect(PathProbe::instance(), &PathProbe::known, this, [this](const QString &path) {
            if (m_waiting.contains(path))
                schedule();
        });
    emit pathsChanged();
    if (m_fills)
        render();
    schedule();
}

void MarkdownInk::setBoxes(bool on)
{
    if (on == m_boxes)
        return;
    m_boxes = on;
    emit boxesChanged();
    if (m_fills)
        render();
}

// (with `html`, the pictures in the text: those it drew from files are
// the only ones there can be, and a picture taken out leaves its format
// behind in the document's list)
int MarkdownInk::pictures() const
{
    if (!m_doc)
        return 0;
    if (!m_html)
        return picturesIn(m_doc);
    int n = 0;
    for (QTextBlock b = m_doc->begin(); b.isValid(); b = b.next())
        for (auto it = b.begin(); !it.atEnd(); ++it)
            if (it.fragment().charFormat().isImageFormat())
                n += it.fragment().length();
    return n;
}

// The document filled, and where in it the boxes of its task lists are.
void MarkdownInk::render()
{
    const QList<MarkdownTasks::Box> boxes = m_boxes && m_doc ? MarkdownTasks::inPart(m_markdown, m_html) : QList<MarkdownTasks::Box>();
    QList<int> items;
    for (const MarkdownTasks::Box &b : boxes)
        items << b.block;
    const QList<QTextCursor> at = fill(items);
    QVariantList tasks;
    for (qsizetype i = 0; i < boxes.size(); i++) {
        const QTextBlock b = at.value(i).block();
        tasks << QVariantMap{{QStringLiteral("at"), b.isValid() && b.textList() ? b.position() : -1}, {QStringLiteral("on"), boxes[i].on}};
    }
    if (tasks == m_tasks)
        return;
    m_tasks = tasks;
    emit tasksChanged();
}

// The Markdown into the document, with no HTML taken and no picture left.
// A picture is written `![`: a text without one has none (the common
// case, one parse). With one, the parser says whether it is a picture or
// only letters (code such as `vec![1]`); if a picture, every `![` of the
// text loses its marks, which leaves a link where each picture was (and
// costs code in that same text its `!`, the price of not guessing where
// code is). Should a picture come through all the same, the text is laid
// out as plain text. With `html`, every `![` is made a link at once,
// with a sign that says it was a picture (MarkdownHtml), and code keeps
// its `!`.
// `items`, in order: the blocks with a box. A cursor back for each, which
// goes with its item where HTML before it is taken out. The parser gives the
// mark of a box to a line broken by hand in the item too, which is no box:
// a bullet, as in any list.
QList<QTextCursor> MarkdownInk::fill(const QList<int> &items)
{
    QList<QTextCursor> at;
    giveBack();
    if (!m_doc)
        return at;
    QString md = m_html ? MarkdownHtml::unpicture(MarkdownHtml::mark(m_markdown)) : m_markdown;
    if (md.contains(QLatin1String("!["))) {
        QTextDocument scratch;
        scratch.setMarkdown(md, kFeatures);
        if (picturesIn(&scratch) > 0) {
            static const QRegularExpression marks(QStringLiteral("!+\\["));
            md.replace(marks, QStringLiteral("["));
            scratch.setMarkdown(md, kFeatures);
            if (md.contains(QLatin1String("![")) || picturesIn(&scratch) > 0) {
                m_doc->setPlainText(m_markdown);
                return at;
            }
        }
    }
    m_doc->setMarkdown(md, kFeatures);
    if (picturesIn(m_doc) > 0) {
        m_doc->setPlainText(m_markdown);
        return at;
    }
    if (m_boxes) {
        QTextBlockFormat bare;
        bare.setMarker(QTextBlockFormat::MarkerType::NoMarker);
        for (QTextBlock b = m_doc->begin(); b.isValid(); b = b.next())
            if (b.blockFormat().marker() != QTextBlockFormat::MarkerType::NoMarker && !std::binary_search(items.begin(), items.end(), b.blockNumber()))
                QTextCursor(b).mergeBlockFormat(bare);
        for (const int i : items)
            at << QTextCursor(m_doc->findBlockByNumber(i));
    }
    if (m_html) {
        // (the budget's room is taken whole, and what was not spent given
        // back: each paragraph is laid out in turn, never two at once)
        const PictureBudget::Allowance room = m_budget ? m_budget->left() : PictureBudget::Allowance{};
        PictureBudget::Allowance left = room;
        MarkdownHtml::apply(m_doc, m_folder, left);
        m_spent = {room.pictures - left.pictures, room.pixels - left.pixels, left.refused};
        if (m_budget)
            m_budget->take(m_spent);
        else
            m_spent = {};
    }
    return at;
}

QVariantList MarkdownInk::pictureSizes() const
{
    QVariantList out;
    if (!m_doc)
        return out;
    for (QTextBlock b = m_doc->begin(); b.isValid(); b = b.next())
        for (auto it = b.begin(); !it.atEnd(); ++it) {
            const QTextCharFormat f = it.fragment().charFormat();
            if (!f.isImageFormat())
                continue;
            const QImage img = m_doc->resource(QTextDocument::ImageResource, QUrl(f.toImageFormat().name())).value<QImage>();
            out.append(QVariant(QVariantList{img.width(), img.height()}));
        }
    return out;
}

void MarkdownInk::setColours(const QVariantMap &c)
{
    if (c == m_colours)
        return;
    m_colours = c;
    emit coloursChanged();
    schedule();
}

// After the change is done (a new text sets the document in several
// steps), once; and not for the change this makes itself.
void MarkdownInk::schedule()
{
    if (m_busy || m_queued)
        return;
    m_queued = true;
    QMetaObject::invokeMethod(this, [this] {
        m_queued = false;
        apply();
    }, Qt::QueuedConnection);
}

QColor MarkdownInk::colour(const char *key) const
{
    const QVariant v = m_colours.value(QString::fromLatin1(key));
    if (v.metaType().id() == QMetaType::QColor)
        return v.value<QColor>();
    const QString s = v.toString();
    return s.isEmpty() ? QColor() : QColor::fromString(s);
}

// The paths in the words made links, each where it is: those known to be
// there now; the rest are asked after, and this runs again when one is
// found (the words are not laid out again, only their links set).
void MarkdownInk::linkify()
{
    m_waiting.clear();
    struct Span
    {
        int at;
        int length;
        QString href;
    };
    QList<Span> spans;
    PathProbe *probe = PathProbe::instance();
    auto ask = [&](const pathlinks::Found &f, int at, int length) {
        const PathProbe::State s = probe->state(f.path);
        if (PathProbe::there(s))
            spans.append(Span{at, length, pathlinks::href(f.path, f.line, s == PathProbe::Dir)});
        else
            m_waiting.insert(f.path);
    };
    for (QTextBlock block = m_doc->begin(); block.isValid(); block = block.next()) {
        for (auto it = block.begin(); !it.atEnd(); ++it) {
            const QTextFragment frag = it.fragment();
            if (!frag.isValid())
                continue;
            const QTextCharFormat cf = frag.charFormat();
            if (cf.boolProperty(kPathLink) || cf.isImageFormat())
                continue;
            if (cf.isAnchor()) {
                const pathlinks::Found f = pathlinks::fromHref(cf.anchorHref(), m_folder);
                if (!f.path.isEmpty())
                    ask(f, frag.position(), frag.length());
                continue;
            }
            // inline code: only a path that is the whole of it
            const QList<pathlinks::Found> found = pathlinks::find(frag.text(), m_folder, cf.fontFixedPitch());
            for (const pathlinks::Found &f : found)
                ask(f, frag.position() + f.start, f.length);
        }
    }
    if (spans.isEmpty())
        return;
    QTextCursor cursor(m_doc);
    cursor.beginEditBlock();
    for (const Span &s : spans) {
        cursor.setPosition(s.at);
        cursor.setPosition(s.at + s.length, QTextCursor::KeepAnchor);
        QTextCharFormat f;
        f.setAnchor(true);
        f.setAnchorHref(s.href);
        f.setFontUnderline(true);
        f.setProperty(kPathLink, true);
        cursor.mergeCharFormat(f);
    }
    cursor.endEditBlock();
}

void MarkdownInk::apply()
{
    if (!m_doc)
        return;
    if (m_paths) {
        m_busy = true;
        linkify();
        m_busy = false;
    }
    if (m_colours.isEmpty())
        return;
    m_busy = true;
    const QColor heading[3] = {colour("heading1"), colour("heading2"), colour("heading3")};
    const QColor strong = colour("strong"), emphasis = colour("emphasis"), link = colour("link"), code = colour("code"),
                 quote = colour("quote"), bullet = colour("bullet"), number = colour("number"), table = colour("table");
    QTextCursor cursor(m_doc);
    cursor.beginEditBlock();
    for (QTextBlock block = m_doc->begin(); block.isValid(); block = block.next()) {
        const QTextBlockFormat bf = block.blockFormat();
        QColor own;
        if (bf.headingLevel() > 0)
            own = heading[qMin(bf.headingLevel(), 3) - 1];
        else if (bf.intProperty(QTextFormat::BlockQuoteLevel) > 0)
            own = quote;
        else if (QTextCursor(block).currentTable())
            own = table;
        // the list's marker is drawn in the block's character colour
        if (QTextList *list = block.textList()) {
            const QColor marker = m_boxes && bf.marker() != QTextBlockFormat::MarkerType::NoMarker ? QColor(Qt::transparent)
                                  : list->format().style() <= QTextListFormat::ListDisc && list->format().style() >= QTextListFormat::ListSquare
                                      ? bullet
                                      : number;
            if (marker.isValid()) {
                QTextCursor c(block);
                QTextCharFormat f;
                f.setForeground(marker);
                c.mergeBlockCharFormat(f);
            }
        }
        for (auto it = block.begin(); !it.atEnd(); ++it) {
            const QTextFragment frag = it.fragment();
            if (!frag.isValid())
                continue;
            const QTextCharFormat cf = frag.charFormat();
            if (cf.fontFixedPitch() && !m_codeFace.isEmpty() && cf.fontFamilies().toStringList() != QStringList{m_codeFace}) {
                cursor.setPosition(frag.position());
                cursor.setPosition(frag.position() + frag.length(), QTextCursor::KeepAnchor);
                QTextCharFormat f;
                f.setFontFamilies({m_codeFace});
                cursor.mergeCharFormat(f);
            }
            QColor ink;
            if (cf.isAnchor() && link.isValid())
                ink = link;
            else if (cf.fontFixedPitch() && code.isValid())
                ink = code;
            else if (own.isValid())
                ink = own;
            else if (cf.fontWeight() >= QFont::Bold && strong.isValid())
                ink = strong;
            else if (cf.fontItalic() && emphasis.isValid())
                ink = emphasis;
            if (!ink.isValid() || cf.foreground().color() == ink)
                continue;
            cursor.setPosition(frag.position());
            cursor.setPosition(frag.position() + frag.length(), QTextCursor::KeepAnchor);
            QTextCharFormat f;
            f.setForeground(ink);
            cursor.mergeCharFormat(f);
        }
    }
    cursor.endEditBlock();
    m_busy = false;
}

QString MarkdownInk::colourOf(const QString &text) const
{
    if (!m_doc)
        return {};
    const QTextCursor found = m_doc->find(text);
    if (found.isNull())
        return {};
    QTextCursor at(m_doc);
    // (the format after the first letter of what was found)
    at.setPosition(found.selectionStart() + 1);
    const QBrush b = at.charFormat().foreground();
    return b.style() == Qt::NoBrush ? QString() : b.color().name();
}

QVariantMap MarkdownInk::look(const QString &text) const
{
    QVariantMap out;
    const QTextCursor found = m_doc ? m_doc->find(text) : QTextCursor();
    out[QStringLiteral("found")] = !found.isNull();
    if (found.isNull())
        return out;
    QTextCursor at(m_doc);
    at.setPosition(found.selectionStart() + 1);
    const QTextCharFormat cf = at.charFormat();
    const QTextBlockFormat bf = at.blockFormat();
    out[QStringLiteral("bold")] = cf.fontWeight() >= QFont::Bold;
    out[QStringLiteral("italic")] = cf.fontItalic();
    out[QStringLiteral("underline")] = cf.fontUnderline();
    out[QStringLiteral("strike")] = cf.fontStrikeOut();
    out[QStringLiteral("code")] = cf.fontFixedPitch();
    out[QStringLiteral("sup")] = cf.verticalAlignment() == QTextCharFormat::AlignSuperScript;
    out[QStringLiteral("sub")] = cf.verticalAlignment() == QTextCharFormat::AlignSubScript;
    out[QStringLiteral("href")] = cf.isAnchor() ? cf.anchorHref() : QString();
    const Qt::Alignment a = bf.alignment() & Qt::AlignHorizontal_Mask;
    out[QStringLiteral("align")] = a & Qt::AlignHCenter ? QStringLiteral("center")
                                   : a & Qt::AlignRight ? QStringLiteral("right")
                                   : a & Qt::AlignJustify ? QStringLiteral("justify")
                                                          : QStringLiteral("left");
    out[QStringLiteral("heading")] = bf.headingLevel();
    out[QStringLiteral("quote")] = bf.intProperty(QTextFormat::BlockQuoteLevel);
    out[QStringLiteral("table")] = at.currentTable() != nullptr;
    out[QStringLiteral("rule")] = bf.hasProperty(QTextFormat::BlockTrailingHorizontalRulerWidth);
    return out;
}

QVariantMap MarkdownInk::codeAt(int position) const
{
    const QTextBlock block = m_doc ? m_doc->findBlock(position) : QTextBlock();
    if (!block.isValid())
        return {};
    // (the ink may cut one run of code in several)
    QString text;
    int start = -1;
    for (auto it = block.begin(); !it.atEnd(); ++it) {
        const QTextFragment frag = it.fragment();
        const QTextCharFormat cf = frag.charFormat();
        if (!cf.fontFixedPitch() || cf.isAnchor()) {
            if (start >= 0 && position < start + text.size())
                break;
            text.clear();
            start = -1;
            continue;
        }
        if (start < 0)
            start = frag.position();
        text += frag.text();
    }
    if (start < 0 || position < start || position >= start + text.size())
        return {};
    return {{QStringLiteral("text"), text}, {QStringLiteral("start"), start}};
}

int MarkdownInk::pathsAsked() const
{
    return PathProbe::instance()->asked();
}
