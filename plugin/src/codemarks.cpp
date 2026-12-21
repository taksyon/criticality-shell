// plugin/src/codemarks.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codemarks.h"

#include <QAbstractTextDocumentLayout>
#include <QFontMetricsF>
#include <QPainter>
#include <QPainterPath>
#include <QTextBlock>
#include <QTextDocument>
#include <QTextLayout>
#include <algorithm>
#include <cmath>

namespace {

const char *const SeverityNames[] = {"", "error", "warning", "info", "hint"};

} // namespace

CodeMarks::CodeMarks(QQuickItem *parent) : LazyPaintedItem(parent)
{
    setAntialiasing(true);
    setFillColor(Qt::transparent);
}

void CodeMarks::setDocument(CodeDocument *d)
{
    if (d == m_document)
        return;
    if (m_document)
        disconnect(m_document, nullptr, this, nullptr);
    m_document = d;
    if (m_document) {
        connect(m_document, &CodeDocument::textDocumentChanged, this, &CodeMarks::attach);
        connect(m_document, &CodeDocument::marksChanged, this, &CodeMarks::repaint);
    }
    attach();
    Q_EMIT documentChanged();
}

void CodeMarks::attach()
{
    for (const auto &link : std::as_const(m_links))
        disconnect(link);
    m_links.clear();
    QTextDocument *doc = m_document ? m_document->document() : nullptr;
    m_layout = doc ? doc->documentLayout() : nullptr;
    if (m_layout) {
        // edits move the lines the marks sit on
        m_links << connect(m_layout, &QAbstractTextDocumentLayout::update, this, &CodeMarks::repaint);
        m_links << connect(m_layout, &QAbstractTextDocumentLayout::documentSizeChanged, this, &CodeMarks::repaint);
    }
    if (doc)
        m_links << connect(doc, &QTextDocument::documentLayoutChanged, this, &CodeMarks::attach);
    repaint();
}

bool CodeMarks::hasMarks() const
{
    return m_document && m_layout && (!m_document->faults().isEmpty() || !m_document->matches().isEmpty());
}

void CodeMarks::repaint()
{
    if (hasMarks() || m_drawn)
        refresh();
}

#define VIEW_SETTER(name, member)                                                                                      \
    void CodeMarks::name(qreal v)                                                                                      \
    {                                                                                                                  \
        if (qFuzzyCompare(v, member))                                                                                  \
            return;                                                                                                    \
        member = v;                                                                                                    \
        Q_EMIT viewChanged();                                                                                          \
        repaint();                                                                                                     \
    }
VIEW_SETTER(setContentX, m_contentX)
VIEW_SETTER(setContentY, m_contentY)
VIEW_SETTER(setLeftPadding, m_leftPadding)
VIEW_SETTER(setTopPadding, m_topPadding)
VIEW_SETTER(setThickness, m_thickness)
#undef VIEW_SETTER

void CodeMarks::setHot(int v)
{
    if (v == m_hot)
        return;
    m_hot = v;
    Q_EMIT hotChanged();
    repaint();
}

void CodeMarks::paintRange(QPainter *p, const QTextBlock &block, int from, int to, bool wave, const QColor &colour,
                           bool pastEnd)
{
    const QTextLayout *layout = block.layout();
    if (!layout)
        return;
    const QPointF origin = layout->position();
    const int lines = layout->lineCount();
    for (int i = 0; i < lines; ++i) {
        const QTextLine line = layout->lineAt(i);
        const int start = line.textStart();
        const int end = start + line.textLength();
        const int s = std::max(from, start);
        const int e = std::min(to, end);
        // a match that takes in the line break shows past the line's end
        const bool tail = pastEnd && i == lines - 1;
        if (s > e || (s == e && !tail))
            continue;
        const qreal x0 = origin.x() + line.cursorToX(s);
        qreal x1 = origin.x() + line.cursorToX(e);
        if (tail)
            x1 += QFontMetricsF(block.document()->defaultFont()).horizontalAdvance(QLatin1Char(' '));
        const qreal y = origin.y() + line.y();
        if (!wave) {
            p->fillRect(QRectF(x0, y, x1 - x0, line.height()), colour);
            continue;
        }
        // a wave just under the baseline, kept inside the line
        const qreal a = std::max<qreal>(1.0, m_thickness);
        const qreal period = std::max<qreal>(4.0, std::round(line.height() / 4));
        qreal mid = y + line.ascent() + std::max<qreal>(m_thickness, line.descent() * 0.45);
        mid = std::min(mid, y + line.height() - a - m_thickness / 2);
        QPainterPath path(QPointF(x0, mid));
        int k = 0;
        for (qreal x = x0; x < x1; x += period / 2, ++k) {
            const qreal nx = std::min(x + period / 2, x1);
            path.quadTo(QPointF((x + nx) / 2, mid + (k % 2 ? a : -a) * 2), QPointF(nx, mid));
        }
        p->setPen(QPen(colour, m_thickness, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->setBrush(Qt::NoBrush);
        p->drawPath(path);
    }
}

void CodeMarks::paint(QPainter *p)
{
    m_drawn = false;
    if (!hasMarks())
        return;
    QTextDocument *doc = m_document->document();
    const qreal top = m_contentY - m_topPadding; // document y at the item's top
    const qreal bottom = top + height();

    // the first block in view, by its bounding box
    int lo = 0, hi = doc->blockCount() - 1;
    while (lo < hi) {
        const int mid = (lo + hi) / 2;
        if (m_layout->blockBoundingRect(doc->findBlockByNumber(mid)).bottom() <= top)
            lo = mid + 1;
        else
            hi = mid;
    }
    const QTextBlock first = doc->findBlockByNumber(lo);
    QTextBlock last = first;
    for (QTextBlock b = first; b.isValid(); b = b.next()) {
        if (m_layout->blockBoundingRect(b).top() >= bottom)
            break;
        last = b;
    }
    if (!first.isValid())
        return;

    p->setRenderHint(QPainter::Antialiasing);
    p->translate(m_leftPadding - m_contentX, m_topPadding - m_contentY);

    const QColor match = m_document->markColour(QStringLiteral("match"));
    const auto &matches = m_document->matches();
    if (match.isValid() && !matches.isEmpty()) {
        const int from = first.position();
        const int to = last.position() + last.length();
        auto it = std::lower_bound(matches.cbegin(), matches.cend(), from,
                                   [](const QPair<int, int> &m, int pos) { return m.second <= pos; });
        for (; it != matches.cend() && it->first < to; ++it) {
            for (QTextBlock b = doc->findBlock(std::max(it->first, from)); b.isValid() && b.position() < it->second;
                 b = b.next()) {
                const int lineEnd = b.position() + b.length() - 1;
                paintRange(p, b, std::max(it->first, b.position()) - b.position(),
                           std::min(it->second, lineEnd) - b.position(), false, match, it->second > lineEnd);
                if (b == last)
                    break;
            }
        }
    }

    const auto &faults = m_document->faults();
    if (!faults.isEmpty()) {
        for (QTextBlock b = first; b.isValid(); b = b.next()) {
            const int line = b.blockNumber();
            QList<int> on = m_document->faultsOn(line);
            if (!on.isEmpty()) {
                // the worst drawn last, on top
                std::sort(on.begin(), on.end(),
                          [&](int x, int y) { return faults.at(x).severity > faults.at(y).severity; });
                const int length = b.length() - 1;
                for (int i : std::as_const(on)) {
                    const CodeDocument::Fault &f = faults.at(i);
                    const QColor colour = m_document->markColour(QLatin1String(SeverityNames[f.severity]));
                    if (!colour.isValid())
                        continue;
                    int s = f.line == line ? std::clamp(f.column, 0, length) : 0;
                    int e = f.endLine == line ? std::clamp(f.endColumn, 0, length) : length;
                    if (e <= s) {
                        // an empty range still shows: the character there, or
                        // the one before at the end of the line
                        if (s < length)
                            e = s + 1;
                        else if (length > 0)
                            s = length - 1, e = length;
                        else
                            continue;
                    }
                    if (i == m_hot) {
                        QColor tint = colour;
                        tint.setAlphaF(0.28f);
                        paintRange(p, b, s, e, false, tint, false);
                    }
                    paintRange(p, b, s, e, true, colour, false);
                }
            }
            if (b == last)
                break;
        }
    }
    m_drawn = true;
}
