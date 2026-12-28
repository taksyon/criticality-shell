// plugin/src/cellgrid.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "cellsheet.h"
#include "lazypainted.h"

#include <QColor>
#include <QFont>
#include <QPointF>
#include <QPointer>
#include <QRectF>

// The spreadsheet's grid: the cells of a CellSheet in view, the column
// letters over them, the row numbers beside them and what is picked, in one
// picture. A picture and not an item a cell: a window has room for a
// thousand of them, and all of them change as it scrolls.
//
// It stands still over a Flickable whose contentX and contentY it is given
// (contentWidth and contentHeight are what that has to hold, headers and
// all). What it shows is gathered on the GUI thread before it is painted.
class CellGrid : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(CellSheet *sheet READ sheet WRITE setSheet NOTIFY sheetChanged)
    Q_PROPERTY(qreal contentX MEMBER m_x WRITE setContentX NOTIFY scrolled)
    Q_PROPERTY(qreal contentY MEMBER m_y WRITE setContentY NOTIFY scrolled)
    Q_PROPERTY(QFont font MEMBER m_font WRITE setFont NOTIFY styleChanged)
    // the cell picked, and the block (its corners in any order)
    Q_PROPERTY(QPoint cursor MEMBER m_cursor WRITE setCursor NOTIFY pickedChanged)
    Q_PROPERTY(QRect block MEMBER m_block WRITE setBlock NOTIFY pickedChanged)
    Q_PROPERTY(bool lit MEMBER m_lit WRITE setLit NOTIFY pickedChanged)

    Q_PROPERTY(qreal contentWidth READ contentWidth NOTIFY laidOut)
    Q_PROPERTY(qreal contentHeight READ contentHeight NOTIFY laidOut)
    Q_PROPERTY(qreal rowHeight READ rowHeight NOTIFY laidOut)
    Q_PROPERTY(qreal headWidth READ headWidth NOTIFY laidOut)

    Q_PROPERTY(QColor textColour MEMBER m_text NOTIFY styleChanged)
    Q_PROPERTY(QColor formulaColour MEMBER m_formula NOTIFY styleChanged)
    Q_PROPERTY(QColor errorColour MEMBER m_error NOTIFY styleChanged)
    Q_PROPERTY(QColor dimColour MEMBER m_dim NOTIFY styleChanged)
    Q_PROPERTY(QColor lineColour MEMBER m_line NOTIFY styleChanged)
    Q_PROPERTY(QColor headColour MEMBER m_head NOTIFY styleChanged)
    Q_PROPERTY(QColor headTextColour MEMBER m_headText NOTIFY styleChanged)
    Q_PROPERTY(QColor pickedColour MEMBER m_picked NOTIFY styleChanged)

public:
    explicit CellGrid(QQuickItem *parent = nullptr);

    void paint(QPainter *painter) override;

    CellSheet *sheet() const { return m_sheet; }
    void setSheet(CellSheet *sheet);
    void setContentX(qreal x);
    void setContentY(qreal y);
    void setFont(const QFont &font);
    void setCursor(const QPoint &cursor);
    void setBlock(const QRect &block);
    void setLit(bool lit);
    qreal contentWidth() const { return m_headWidth + m_left.last(); }
    qreal contentHeight() const;
    // the column letters' row is as high as any other
    qreal rowHeight() const { return m_rowHeight; }
    qreal headWidth() const { return m_headWidth; }

    // The cell at a point (x its column, y its row); one over the letters
    // or the numbers is the nearest cell in view.
    Q_INVOKABLE QPoint cellAt(qreal x, qreal y) const;
    // "cell", "column" (the letters), "row" (the numbers) or "all"
    Q_INVOKABLE QString partAt(qreal x, qreal y) const;
    // the column whose right edge is under a point among the letters, or -1
    Q_INVOKABLE int edgeAt(qreal x, qreal y) const;
    // where a cell is on the item
    Q_INVOKABLE QRectF cellRect(int row, int column) const;
    // the contentX and contentY that have a cell in view, the nearest
    Q_INVOKABLE QPointF bring(int row, int column) const;
    // a width in px as a column has it, in characters
    Q_INVOKABLE qreal characters(qreal px) const;
    // the rows that stand in view whole
    Q_INVOKABLE int rowsInView() const;

Q_SIGNALS:
    void sheetChanged();
    void scrolled();
    void styleChanged();
    void pickedChanged();
    void laidOut();

protected:
    void updatePolish() override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    void geometryChange(const QRectF &now, const QRectF &before) override;

private:
    struct Shown
    {
        QString text;
        CellSheet::Look look = CellSheet::Nothing;
        bool formula = false;
    };

    void again();
    void lay();
    int columnOf(qreal x) const; // x among the cells
    int rowOf(qreal y) const;

    QPointer<CellSheet> m_sheet;
    qreal m_x = 0, m_y = 0;
    QFont m_font;
    QPoint m_cursor;
    QRect m_block{0, 0, 1, 1};
    bool m_lit = true;

    // the left edge of every column, and the right one of the last
    QList<qreal> m_left{0};
    qreal m_character = 8, m_pad = 5, m_rowHeight = 24, m_headWidth = 40;

    // what is in view, as gathered
    int m_row = 0, m_column = 0, m_rows = 0, m_columns = 0;
    QList<Shown> m_shown;

    QColor m_text{0xe0, 0xe0, 0xe0};
    QColor m_formula{0x50, 0xd0, 0xc0};
    QColor m_error{0xe0, 0x50, 0x40};
    QColor m_dim{0x80, 0x80, 0x80};
    QColor m_line{255, 255, 255, 20};
    QColor m_head{0x20, 0x20, 0x20};
    QColor m_headText{0xa0, 0xa0, 0xa0};
    QColor m_picked{0x50, 0xd0, 0xc0};
};
