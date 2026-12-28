// plugin/src/cellgrid.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "cellgrid.h"

#include <QFontMetricsF>
#include <QPainter>

#include <algorithm>
#include <cmath>

CellGrid::CellGrid(QQuickItem *parent)
    : LazyPaintedItem(parent)
{
    setFillColor(Qt::transparent);
    connect(this, &CellGrid::styleChanged, this, &CellGrid::again);
    connect(this, &CellGrid::pickedChanged, this, &CellGrid::again);
    connect(this, &CellGrid::scrolled, this, &CellGrid::again);
}

// What is shown has changed: gathered (updatePolish) and painted at the
// next frame, or once it is seen.
void CellGrid::again()
{
    polish();
    refresh();
}

void CellGrid::setSheet(CellSheet *sheet)
{
    if (sheet == m_sheet)
        return;
    if (m_sheet)
        disconnect(m_sheet, nullptr, this, nullptr);
    m_sheet = sheet;
    if (m_sheet) {
        connect(m_sheet, &CellSheet::revisionChanged, this, &CellGrid::again);
        connect(m_sheet, &CellSheet::shapeChanged, this, &CellGrid::lay);
        connect(m_sheet, &CellSheet::widthsChanged, this, &CellGrid::lay);
    }
    Q_EMIT sheetChanged();
    lay();
}

void CellGrid::setContentX(qreal x)
{
    if (x == m_x)
        return;
    m_x = x;
    Q_EMIT scrolled();
}
void CellGrid::setContentY(qreal y)
{
    if (y == m_y)
        return;
    m_y = y;
    Q_EMIT scrolled();
}
void CellGrid::setFont(const QFont &font)
{
    if (font == m_font)
        return;
    m_font = font;
    Q_EMIT styleChanged();
    lay();
}
void CellGrid::setCursor(const QPoint &cursor)
{
    if (cursor == m_cursor)
        return;
    m_cursor = cursor;
    Q_EMIT pickedChanged();
}
void CellGrid::setBlock(const QRect &block)
{
    if (block == m_block)
        return;
    m_block = block;
    Q_EMIT pickedChanged();
}
void CellGrid::setLit(bool lit)
{
    if (lit == m_lit)
        return;
    m_lit = lit;
    Q_EMIT pickedChanged();
}

// Where the columns stand, and how high a row is.
void CellGrid::lay()
{
    const QFontMetricsF fm(m_font);
    m_character = std::max<qreal>(1, fm.horizontalAdvance(u'0'));
    m_pad = std::round(m_character * 0.6);
    m_rowHeight = std::ceil(fm.height() * 1.45);
    const int columns = m_sheet ? m_sheet->columnCount() : 0;
    QList<qreal> left;
    left.reserve(columns + 1);
    left << 0;
    for (int c = 0; c < columns; ++c)
        left << left.last() + std::round(m_sheet->widthOf(c) * m_character);
    m_left = left;
    const int digits = int(QString::number(m_sheet ? m_sheet->rowCount() : 1).size());
    m_headWidth = std::ceil((std::max(3, digits) + 1) * m_character + m_pad);
    Q_EMIT laidOut();
    again();
}

qreal CellGrid::contentHeight() const
{
    return m_rowHeight * ((m_sheet ? m_sheet->rowCount() : 0) + 1);
}

int CellGrid::columnOf(qreal x) const
{
    const auto it = std::upper_bound(m_left.cbegin(), m_left.cend(), x);
    return std::clamp(int(it - m_left.cbegin()) - 1, 0, std::max(0, int(m_left.size()) - 2));
}

int CellGrid::rowOf(qreal y) const
{
    return int(std::clamp<qreal>(std::floor(y / m_rowHeight), 0, std::max(0, (m_sheet ? m_sheet->rowCount() : 1) - 1)));
}

QPoint CellGrid::cellAt(qreal x, qreal y) const
{
    return {columnOf(std::clamp(x, m_headWidth, std::max(m_headWidth, width() - 1)) - m_headWidth + m_x),
            rowOf(std::clamp(y, m_rowHeight, std::max(m_rowHeight, height() - 1)) - m_rowHeight + m_y)};
}

QString CellGrid::partAt(qreal x, qreal y) const
{
    const bool head = y < m_rowHeight, side = x < m_headWidth;
    return head && side ? QStringLiteral("all") : head ? QStringLiteral("column") : side ? QStringLiteral("row") : QStringLiteral("cell");
}

int CellGrid::edgeAt(qreal x, qreal y) const
{
    if (y >= m_rowHeight || m_left.size() < 2)
        return -1;
    const qreal reach = std::max<qreal>(3, m_character * 0.5);
    const qreal at = x - m_headWidth + m_x;
    if (x < m_headWidth - reach || at < reach)
        return -1;
    const int c = columnOf(at);
    if (m_left.at(c + 1) - at <= reach)
        return c;
    return c > 0 && at - m_left.at(c) <= reach ? c - 1 : -1;
}

QRectF CellGrid::cellRect(int row, int column) const
{
    const int c = std::clamp(column, 0, std::max(0, int(m_left.size()) - 2));
    const qreal left = m_left.at(c), right = m_left.value(c + 1, left);
    return {m_headWidth + left - m_x, m_rowHeight * (row + 1) - m_y, right - left, m_rowHeight};
}

QPointF CellGrid::bring(int row, int column) const
{
    const QRectF r = cellRect(row, column);
    qreal x = m_x, y = m_y;
    // (one wider than the view shows its start)
    if (r.right() > width())
        x += r.right() - width();
    if (r.left() - (x - m_x) < m_headWidth)
        x = m_x + r.left() - m_headWidth;
    if (r.bottom() > height())
        y += r.bottom() - height();
    if (r.top() - (y - m_y) < m_rowHeight)
        y = m_y + r.top() - m_rowHeight;
    return {std::max<qreal>(0, x), std::max<qreal>(0, y)};
}

qreal CellGrid::characters(qreal px) const
{
    return px / m_character;
}

int CellGrid::rowsInView() const
{
    return std::max(1, int(std::floor((height() - m_rowHeight) / m_rowHeight)));
}

void CellGrid::itemChange(ItemChange change, const ItemChangeData &value)
{
    LazyPaintedItem::itemChange(change, value);
    if (change == ItemVisibleHasChanged && value.boolValue)
        again();
}

void CellGrid::geometryChange(const QRectF &now, const QRectF &before)
{
    LazyPaintedItem::geometryChange(now, before);
    if (now.size() != before.size())
        again();
}

void CellGrid::updatePolish()
{
    m_shown.clear();
    m_rows = m_columns = 0;
    if (!m_sheet || !isVisible() || m_left.size() < 2 || width() <= m_headWidth || height() <= m_rowHeight)
        return;
    m_row = rowOf(m_y);
    m_column = columnOf(m_x);
    m_rows = rowOf(m_y + height() - m_rowHeight) - m_row + 1;
    m_columns = columnOf(m_x + width() - m_headWidth) - m_column + 1;
    m_shown.reserve(qsizetype(m_rows) * m_columns);
    for (int r = m_row; r < m_row + m_rows; ++r) {
        for (int c = m_column; c < m_column + m_columns; ++c) {
            Shown s;
            s.look = m_sheet->look(r, c);
            if (s.look != CellSheet::Nothing) {
                // (a cell shows its first line, and of that no more than
                // it could have room for)
                s.text = m_sheet->shown(r, c).left(400);
                if (const qsizetype end = s.text.indexOf(u'\n'); end >= 0)
                    s.text = s.text.left(end) + QStringLiteral(" ↵");
                s.formula = m_sheet->isFormula(r, c) && !m_sheet->isFixed(r, c);
            }
            m_shown << s;
        }
    }
}

void CellGrid::paint(QPainter *p)
{
    if (m_shown.isEmpty())
        return;
    const QFontMetricsF fm(m_font);
    const qreal w = width(), h = height();
    const qreal up = std::round((m_rowHeight - fm.height()) / 2 + fm.ascent());
    p->setFont(m_font);

    // ---- the cells ----
    p->save();
    p->setClipRect(QRectF(m_headWidth, m_rowHeight, w - m_headWidth, h - m_rowHeight));
    const QRect b = m_block.normalized();
    const QRectF first = cellRect(b.top(), b.left()), last = cellRect(b.bottom(), b.right());
    const QRectF picked = first.united(last);
    const bool many = b.width() > 1 || b.height() > 1;
    if (many) {
        QColor fill = m_picked;
        fill.setAlphaF(m_lit ? 0.16f : 0.08f);
        p->fillRect(picked, fill);
    }
    const auto line = [&](qreal x0, qreal y0, qreal x1, qreal y1) { p->fillRect(QRectF(x0, y0, std::max<qreal>(1, x1 - x0), std::max<qreal>(1, y1 - y0)), m_line); };
    for (int r = 0; r < m_rows; ++r) {
        const qreal y = std::round(cellRect(m_row + r, 0).bottom()) - 1;
        line(m_headWidth, y, w, y);
    }
    for (int c = 0; c < m_columns; ++c) {
        const qreal x = std::round(cellRect(0, m_column + c).right()) - 1;
        line(x, m_rowHeight, x, h);
    }
    for (int r = 0; r < m_rows; ++r) {
        for (int c = 0; c < m_columns; ++c) {
            const Shown &s = m_shown.at(qsizetype(r) * m_columns + c);
            if (s.text.isEmpty())
                continue;
            const QRectF box = cellRect(m_row + r, m_column + c).adjusted(m_pad, 0, -m_pad, 0);
            QString text = s.text;
            qreal wide = fm.horizontalAdvance(text);
            if (wide > box.width()) {
                // (a number cut short would read as another one)
                text = s.look == CellSheet::Number ? QString(std::max(1, int(box.width() / fm.horizontalAdvance(u'#'))), u'#')
                                                   : fm.elidedText(text, Qt::ElideRight, box.width());
                wide = fm.horizontalAdvance(text);
            }
            qreal x = box.left();
            if (s.look == CellSheet::Number || s.look == CellSheet::Waiting)
                x = box.right() - wide;
            else if (s.look == CellSheet::Boolean || s.look == CellSheet::Error)
                x = box.center().x() - wide / 2;
            p->setPen(s.look == CellSheet::Error ? m_error : s.look == CellSheet::Waiting ? m_dim : s.formula ? m_formula : m_text);
            p->drawText(QPointF(std::round(x), std::round(box.top()) + up), text);
        }
    }
    const auto frame = [&](const QRectF &r, qreal thick, const QColor &colour) {
        p->fillRect(QRectF(r.left(), r.top(), r.width(), thick), colour);
        p->fillRect(QRectF(r.left(), r.bottom() - thick, r.width(), thick), colour);
        p->fillRect(QRectF(r.left(), r.top(), thick, r.height()), colour);
        p->fillRect(QRectF(r.right() - thick, r.top(), thick, r.height()), colour);
    };
    QColor rim = m_picked;
    if (!m_lit)
        rim.setAlphaF(0.45f);
    // (one line outside the block's cells, on the grid's own)
    if (many)
        frame(picked.adjusted(-1, -1, 0, 0), 1, rim);
    frame(cellRect(m_cursor.y(), m_cursor.x()).adjusted(-1, -1, 0, 0), 2, rim);
    p->restore();

    // ---- the letters and the numbers ----
    QColor over = m_picked;
    over.setAlphaF(0.22f);
    p->fillRect(QRectF(0, 0, w, m_rowHeight), m_head);
    p->fillRect(QRectF(0, 0, m_headWidth, h), m_head);
    p->save();
    p->setClipRect(QRectF(m_headWidth, 0, w - m_headWidth, m_rowHeight));
    for (int c = 0; c < m_columns; ++c) {
        const QRectF r = cellRect(0, m_column + c);
        const bool in = m_column + c >= b.left() && m_column + c <= b.right();
        if (in)
            p->fillRect(QRectF(r.left(), 0, r.width(), m_rowHeight), over);
        line(std::round(r.right()) - 1, 0, std::round(r.right()) - 1, m_rowHeight);
        const QString name = CellSheet::columnName(m_column + c);
        p->setPen(in ? m_text : m_headText);
        p->drawText(QPointF(std::round(r.center().x() - fm.horizontalAdvance(name) / 2), up), name);
    }
    p->restore();
    p->save();
    p->setClipRect(QRectF(0, m_rowHeight, m_headWidth, h - m_rowHeight));
    for (int r = 0; r < m_rows; ++r) {
        const QRectF box = cellRect(m_row + r, 0);
        const bool in = m_row + r >= b.top() && m_row + r <= b.bottom();
        if (in)
            p->fillRect(QRectF(0, box.top(), m_headWidth, m_rowHeight), over);
        line(0, std::round(box.bottom()) - 1, m_headWidth, std::round(box.bottom()) - 1);
        const QString name = QString::number(m_row + r + 1);
        p->setPen(in ? m_text : m_headText);
        p->drawText(QPointF(std::round(m_headWidth - m_pad - fm.horizontalAdvance(name)), std::round(box.top()) + up), name);
    }
    p->restore();
    line(0, m_rowHeight - 1, w, m_rowHeight - 1);
    line(m_headWidth - 1, 0, m_headWidth - 1, h);
}
