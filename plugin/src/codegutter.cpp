// plugin/src/codegutter.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codegutter.h"

#include <QAbstractTextDocumentLayout>
#include <QFontMetricsF>
#include <QMouseEvent>
#include <QPainter>
#include <QPainterPath>
#include <QTextBlock>
#include <QTextDocument>
#include <QTextLayout>
#include <algorithm>
#include <cmath>

CodeGutter::CodeGutter(QQuickItem *parent) : LazyPaintedItem(parent)
{
    setAcceptedMouseButtons(Qt::LeftButton);
    setAntialiasing(true);
    setFillColor(Qt::transparent);
    updateWidth();
}

QTextDocument *CodeGutter::textDocument() const
{
    return m_document ? m_document->document() : nullptr;
}

void CodeGutter::setDocument(CodeDocument *d)
{
    if (d == m_document)
        return;
    if (m_document)
        disconnect(m_document, nullptr, this, nullptr);
    m_document = d;
    if (m_document) {
        connect(m_document, &CodeDocument::textDocumentChanged, this, &CodeGutter::attach);
        connect(m_document, &CodeDocument::diagnosticsChanged, this, &CodeGutter::refresh);
        connect(m_document, &CodeDocument::lineCountChanged, this, [this] {
            updateWidth();
            refresh();
        });
    }
    attach();
    Q_EMIT documentChanged();
}

void CodeGutter::attach()
{
    for (const auto &link : std::as_const(m_links))
        disconnect(link);
    m_links.clear();
    QTextDocument *doc = textDocument();
    m_layout = doc ? doc->documentLayout() : nullptr;
    if (m_layout) {
        m_links << connect(m_layout, &QAbstractTextDocumentLayout::update, this, &CodeGutter::refresh);
        m_links << connect(m_layout, &QAbstractTextDocumentLayout::documentSizeChanged, this, &CodeGutter::refresh);
        m_links << connect(m_layout, &QAbstractTextDocumentLayout::updateBlock, this, &CodeGutter::refresh);
    }
    // a different document may bring a different layout object
    if (doc)
        m_links << connect(doc, &QTextDocument::documentLayoutChanged, this, &CodeGutter::attach);
    updateWidth();
    refresh();
}

void CodeGutter::setContentY(qreal v)
{
    if (qFuzzyCompare(v, m_contentY))
        return;
    m_contentY = v;
    Q_EMIT contentYChanged();
    refresh();
}

void CodeGutter::setTopPadding(qreal v)
{
    if (qFuzzyCompare(v, m_topPadding))
        return;
    m_topPadding = v;
    Q_EMIT styleChanged();
    refresh();
}

void CodeGutter::setFont(const QFont &f)
{
    if (f == m_font)
        return;
    m_font = f;
    Q_EMIT styleChanged();
    updateWidth();
    refresh();
}

void CodeGutter::setNumberScale(qreal v)
{
    if (qFuzzyCompare(v, m_numberScale))
        return;
    m_numberScale = v;
    Q_EMIT styleChanged();
    updateWidth();
    refresh();
}

QFont CodeGutter::numberFont() const
{
    QFont f = m_font;
    if (f.pixelSize() > 0)
        f.setPixelSize(std::max(1, int(std::lround(f.pixelSize() * m_numberScale))));
    else
        f.setPointSizeF(std::max(1.0, f.pointSizeF() * m_numberScale));
    return f;
}

void CodeGutter::setCurrentLine(int v)
{
    if (v == m_currentLine)
        return;
    m_currentLine = v;
    Q_EMIT currentLineChanged();
    refresh();
}

void CodeGutter::setHotLine(int v)
{
    if (v == m_hotLine)
        return;
    m_hotLine = v;
    Q_EMIT hotLineChanged();
    refresh();
}

#define COLOUR_SETTER(name, member)                                                                                    \
    void CodeGutter::name(const QColor &c)                                                                             \
    {                                                                                                                  \
        if (c == member)                                                                                               \
            return;                                                                                                    \
        member = c;                                                                                                    \
        Q_EMIT styleChanged();                                                                                         \
        refresh();                                                                                                     \
    }
COLOUR_SETTER(setTextColour, m_text)
COLOUR_SETTER(setDimColour, m_dim)
COLOUR_SETTER(setCurrentColour, m_current)
COLOUR_SETTER(setErrorColour, m_error)
COLOUR_SETTER(setWarningColour, m_warning)
COLOUR_SETTER(setInfoColour, m_info)
#undef COLOUR_SETTER

void CodeGutter::setNumbers(bool v)
{
    if (v == m_numbers)
        return;
    m_numbers = v;
    Q_EMIT styleChanged();
    updateWidth();
    refresh();
}

void CodeGutter::updateWidth()
{
    const QFontMetricsF fm(m_font);
    const qreal digit = fm.horizontalAdvance(QLatin1Char('0'));
    const qreal pad = std::round(digit * 0.6);
    const qreal mark = std::round(fm.height() * 0.6);
    qreal w = mark + pad * 2;
    if (m_numbers) {
        const int lines = m_document ? std::max(1, m_document->lineCount()) : 1;
        const int digits = std::max(2, int(std::floor(std::log10(lines))) + 1);
        w += digits * QFontMetricsF(numberFont()).horizontalAdvance(QLatin1Char('0')) + pad;
    }
    setImplicitWidth(std::ceil(w));
}

int CodeGutter::firstBlockBelow(qreal y) const
{
    QTextDocument *doc = textDocument();
    if (!doc || !m_layout)
        return 0;
    int lo = 0, hi = doc->blockCount() - 1;
    while (lo < hi) {
        const int mid = (lo + hi) / 2;
        const QRectF r = m_layout->blockBoundingRect(doc->findBlockByNumber(mid));
        if (r.bottom() <= y)
            lo = mid + 1;
        else
            hi = mid;
    }
    return lo;
}

int CodeGutter::lineAt(qreal y) const
{
    QTextDocument *doc = textDocument();
    if (!doc)
        return 0;
    return std::clamp(firstBlockBelow(y + m_contentY - m_topPadding), 0, doc->blockCount() - 1);
}

void CodeGutter::paint(QPainter *p)
{
    QTextDocument *doc = textDocument();
    if (!doc || !m_layout)
        return;
    const qreal top = m_contentY - m_topPadding; // document y at the gutter's top
    const qreal bottom = top + height();
    const QFontMetricsF fm(m_font);
    const qreal digit = fm.horizontalAdvance(QLatin1Char('0'));
    const qreal pad = std::round(digit * 0.6);
    const qreal mark = std::round(fm.height() * 0.6);
    const QFont small = numberFont();
    const QFontMetricsF numbers(small);
    p->setFont(small);

    for (QTextBlock b = doc->findBlockByNumber(firstBlockBelow(top)); b.isValid(); b = b.next()) {
        const QRectF r = m_layout->blockBoundingRect(b);
        if (r.top() >= bottom)
            break;
        const int line = b.blockNumber();
        const QTextLayout *layout = b.layout();
        // the block's first line: where its number goes (wrapped lines get
        // none)
        qreal lineTop = r.top(), lineHeight = fm.height(), ascent = fm.ascent();
        if (layout && layout->lineCount() > 0) {
            const QTextLine first = layout->lineAt(0);
            lineTop = layout->position().y() + first.y();
            lineHeight = first.height();
            ascent = first.ascent();
        }
        const qreal y = lineTop - top;
        if (line == m_currentLine && m_current.alpha() > 0)
            p->fillRect(QRectF(0, r.top() - top, width(), r.height()), m_current);

        const int severity = m_document->faultAt(line);
        if (severity > 0) {
            const QColor colour = severity == 1 ? m_error : severity == 2 ? m_warning : severity == 3 ? m_info : m_dim;
            // a small diamond lamp, centred on the line
            const qreal cx = pad + mark / 2, cy = y + lineHeight / 2, h = mark / 2;
            if (line == m_hotLine) {
                // under the pointer: the line tinted, a ring round the lamp
                QColor tint = colour;
                tint.setAlphaF(0.22f);
                p->fillRect(QRectF(0, r.top() - top, width(), r.height()), tint);
                const qreal o = h + std::max<qreal>(2.0, std::round(mark * 0.3));
                QPainterPath ring;
                ring.moveTo(cx, cy - o);
                ring.lineTo(cx + o, cy);
                ring.lineTo(cx, cy + o);
                ring.lineTo(cx - o, cy);
                ring.closeSubpath();
                p->save();
                p->setRenderHint(QPainter::Antialiasing);
                p->setPen(QPen(colour, 1));
                p->setBrush(Qt::NoBrush);
                p->drawPath(ring);
                p->restore();
            }
            QPainterPath diamond;
            diamond.moveTo(cx, cy - h);
            diamond.lineTo(cx + h, cy);
            diamond.lineTo(cx, cy + h);
            diamond.lineTo(cx - h, cy);
            diamond.closeSubpath();
            p->fillPath(diamond, colour);
        }
        if (m_numbers) {
            p->setPen(line == m_currentLine ? m_text : m_dim);
            const QString number = QString::number(line + 1);
            const qreal x = width() - pad - numbers.horizontalAdvance(number);
            p->drawText(QPointF(x, y + ascent), number);
        }
    }
}

void CodeGutter::mousePressEvent(QMouseEvent *event)
{
    if (!textDocument()) {
        event->ignore();
        return;
    }
    // (nothing the gutter is in takes the drag for a flick)
    setKeepMouseGrab(true);
    m_heldLine = lineAt(event->position().y());
    Q_EMIT lineClicked(m_heldLine, int(event->modifiers()));
    event->accept();
}

void CodeGutter::mouseMoveEvent(QMouseEvent *event)
{
    const int line = lineAt(event->position().y());
    if (textDocument() && line != m_heldLine) {
        m_heldLine = line;
        Q_EMIT lineDragged(line);
    }
    event->accept();
}

void CodeGutter::mouseReleaseEvent(QMouseEvent *event)
{
    setKeepMouseGrab(false);
    event->accept();
}
