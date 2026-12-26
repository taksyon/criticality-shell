// plugin/src/textbox.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "textbox.h"

#include <QFontMetricsF>
#include <QPainter>
#include <QPainterPath>
#include <QTextLayout>
#include <QTextOption>

#include <algorithm>
#include <cmath>

namespace {

// (unhinted, or the letters would be set wider on one device than another
// and a line could break elsewhere in the file than on the screen)
QFont fontOf(const TextBox::Look &look)
{
    QFont font(look.family);
    font.setPixelSize(std::max(6, qRound(look.height)));
    font.setWeight(QFont::DemiBold);
    font.setHintingPreference(QFont::PreferNoHinting);
    return font;
}

void setUp(QTextLayout &layout, const TextBox::Look &look)
{
    layout.setFont(fontOf(look));
    QTextOption option;
    option.setWrapMode(QTextOption::WrapAtWordBoundaryOrAnywhere);
    option.setUseDesignMetrics(true);
    layout.setTextOption(option);
    QString text = look.text;
    // (a line ended by hand is a line of the same text, not a paragraph)
    text.replace(QLatin1Char('\n'), QChar::LineSeparator);
    layout.setText(text);
}

// the text broken into lines `width` across; how tall they stand together
qreal lay(QTextLayout &layout, const TextBox::Look &look, qreal width)
{
    const qreal spacing = QFontMetricsF(fontOf(look)).lineSpacing();
    qreal y = 0;
    layout.beginLayout();
    for (QTextLine line = layout.createLine(); line.isValid(); line = layout.createLine()) {
        line.setLineWidth(std::max<qreal>(1, width));
        line.setPosition(QPointF(0, y));
        y += spacing;
    }
    layout.endLayout();
    return std::max(y, spacing);
}

qreal inner(const TextBox::Look &look, qreal width)
{
    return width - 2 * TextBox::padding(look.height);
}

// `at` held to line `i`: the place after its last letter is the start of
// the next line, where the caret would show
int within(const QTextLayout &layout, int i, int at)
{
    const QTextLine line = layout.lineAt(i);
    const int end = line.textStart() + line.textLength();
    if (i < layout.lineCount() - 1 && end > line.textStart())
        return std::min(at, end - 1);
    return std::min(at, end);
}

QColor inkOn(const QColor &c)
{
    const qreal luma = 0.2126 * c.redF() + 0.7152 * c.greenF() + 0.0722 * c.blueF();
    return luma > 0.55 ? QColor(Qt::black) : QColor(Qt::white);
}

}

qreal TextBox::padding(qreal height)
{
    return height * 0.4;
}

qreal TextBox::leastWidth(qreal height)
{
    return height + 2 * padding(height);
}

qreal TextBox::heightFor(const Look &look, qreal width)
{
    QTextLayout layout;
    setUp(layout, look);
    return lay(layout, look, inner(look, width)) + 2 * padding(look.height);
}

void TextBox::draw(QPainter &p, const Look &look, const QRectF &box, const QColor &colour, bool fill, int caret)
{
    const QColor ink = fill ? inkOn(colour) : colour;
    p.setPen(Qt::NoPen);
    if (fill) {
        p.setBrush(colour);
        p.drawRect(box);
    }
    const qreal pad = padding(look.height);
    QTextLayout layout;
    setUp(layout, look);
    lay(layout, look, inner(look, box.width()));
    const QFont font = fontOf(look);
    const QFontMetricsF fm(font);
    const QPointF from = box.topLeft() + QPointF(pad, pad);
    for (int i = 0; i < layout.lineCount(); ++i) {
        const QTextLine line = layout.lineAt(i);
        QString text = layout.text().mid(line.textStart(), line.textLength());
        text.remove(QChar::LineSeparator);
        if (text.isEmpty())
            continue;
        QPainterPath glyphs;
        glyphs.addText(from + QPointF(0, line.y() + fm.ascent()), font, text);
        if (!fill) {
            // a thin dark edge, so it reads on a picture of its own colour
            p.setPen(QPen(QColor(0, 0, 0, 150), std::max<qreal>(1, look.height / 9), Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            p.setBrush(Qt::NoBrush);
            p.drawPath(glyphs);
        }
        p.setPen(Qt::NoPen);
        p.setBrush(ink);
        p.drawPath(glyphs);
    }
    if (caret < 0)
        return;
    const QTextLine line = layout.lineForTextPosition(std::min<int>(caret, layout.text().size()));
    const qreal x = line.isValid() ? line.cursorToX(caret) : 0;
    const qreal y = line.isValid() ? line.y() : 0;
    p.setPen(QPen(ink, std::max<qreal>(1.5, look.height / 12)));
    p.setBrush(Qt::NoBrush);
    p.drawLine(from + QPointF(x, y), from + QPointF(x, y + fm.height()));
}

int TextBox::placeAt(const Look &look, const QRectF &box, const QPointF &at)
{
    QTextLayout layout;
    setUp(layout, look);
    lay(layout, look, inner(look, box.width()));
    if (layout.lineCount() == 0)
        return 0;
    const qreal pad = padding(look.height);
    const QPointF p = at - box.topLeft() - QPointF(pad, pad);
    const qreal spacing = QFontMetricsF(fontOf(look)).lineSpacing();
    const int i = std::clamp(int(std::floor(p.y() / spacing)), 0, layout.lineCount() - 1);
    return within(layout, i, layout.lineAt(i).xToCursor(p.x()));
}

int TextBox::hop(const Look &look, int caret, int way)
{
    QTextLayout layout;
    setUp(layout, look);
    return way < 0 ? layout.previousCursorPosition(caret) : layout.nextCursorPosition(caret);
}

int TextBox::step(const Look &look, const QRectF &box, int caret, int way)
{
    QTextLayout layout;
    setUp(layout, look);
    lay(layout, look, inner(look, box.width()));
    const QTextLine line = layout.lineForTextPosition(caret);
    if (!line.isValid())
        return caret;
    const int i = line.lineNumber();
    if (way == -2)
        return line.textStart();
    if (way == 2)
        return within(layout, i, int(look.text.size()));
    if (i + way < 0)
        return 0;
    if (i + way >= layout.lineCount())
        return int(look.text.size());
    return within(layout, i + way, layout.lineAt(i + way).xToCursor(line.cursorToX(caret)));
}
