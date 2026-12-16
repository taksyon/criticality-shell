// SPDX-License-Identifier: GPL-3.0-only
#include "retouch.h"

#include <QCursor>
#include <QDir>
#include <QFileInfo>
#include <QFont>
#include <QFontMetricsF>
#include <QImageReader>
#include <QLineF>
#include <QMouseEvent>
#include <QPainter>
#include <QPainterPath>
#include <QPolygonF>

#include <algorithm>
#include <cmath>
#include <iterator>

namespace {

// a rectangle from two corners; `square` makes its sides equal, the
// second corner moved along its own diagonal
QRectF boxOf(const QPointF &a, QPointF b, bool square)
{
    if (square) {
        const qreal side = std::max(std::abs(b.x() - a.x()), std::abs(b.y() - a.y()));
        b = QPointF(a.x() + (b.x() < a.x() ? -side : side), a.y() + (b.y() < a.y() ? -side : side));
    }
    return QRectF(a, b).normalized();
}

// the end of a line from `a`, turned to the nearest 15 degrees
QPointF snapped(const QPointF &a, const QPointF &b)
{
    const QLineF line(a, b);
    if (line.length() < 1)
        return b;
    QLineF turned = line;
    turned.setAngle(std::round(line.angle() / 15.0) * 15.0);
    return turned.p2();
}

// black or white, whichever reads on `c`
QColor inkOn(const QColor &c)
{
    const qreal luma = 0.2126 * c.redF() + 0.7152 * c.greenF() + 0.0722 * c.blueF();
    return luma > 0.55 ? QColor(Qt::black) : QColor(Qt::white);
}

}

Retouch::Retouch(QQuickItem *parent)
    : QQuickPaintedItem(parent)
{
    setAntialiasing(true);
    setAcceptedMouseButtons(Qt::NoButton);
}

Retouch::Kind Retouch::kindOf(const QString &tool)
{
    static const char *const names[] = {"pen", "line", "arrow", "rect", "ellipse", "highlight", "blur", "text", "marker", "crop", "select"};
    for (int i = 0; i < int(std::size(names)); ++i)
        if (tool == QLatin1String(names[i]))
            return Kind(i);
    return None;
}

void Retouch::setSource(const QString &source)
{
    if (source == m_source)
        return;
    m_source = source;
    cancel();
    select(-1);
    m_marks.clear();
    m_past.clear();
    m_future.clear();
    m_base = {};
    if (!source.isEmpty()) {
        QImageReader reader(source);
        reader.setAutoTransform(true);
        m_base = reader.read().convertToFormat(QImage::Format_ARGB32_Premultiplied);
        m_base.setDevicePixelRatio(1);
    }
    rebuild();
    Q_EMIT sourceChanged();
    // a new picture starts the count again: nothing has been done to it
    m_revision = 0;
    Q_EMIT changed();
}

void Retouch::setTool(const QString &tool)
{
    if (tool == m_tool)
        return;
    commit();
    m_drawing = m_moving = false;
    select(-1);
    m_tool = tool;
    const Kind kind = kindOf(tool);
    setAcceptedMouseButtons(kind == None ? Qt::NoButton : Qt::LeftButton);
    if (kind == None)
        unsetCursor();
    else
        setCursor(QCursor(kind == Text ? Qt::IBeamCursor : kind == Select ? Qt::ArrowCursor : Qt::CrossCursor));
    Q_EMIT toolChanged();
    update();
}

void Retouch::setColour(const QColor &colour)
{
    if (colour == m_colour)
        return;
    m_colour = colour;
    if (m_typing) {
        m_live.colour = colour;
        update();
    }
    // the mark picked up takes it
    if (m_selected >= 0 && m_marks[m_selected].colour != colour) {
        checkpoint();
        m_marks[m_selected].colour = colour;
        rebuild();
        bump();
    }
    Q_EMIT colourChanged();
}

void Retouch::setWeight(int weight)
{
    weight = std::clamp(weight, 1, 3);
    if (weight == m_weight)
        return;
    m_weight = weight;
    if (m_typing) {
        m_live.width = textHeight();
        update();
    }
    if (m_selected >= 0) {
        checkpoint();
        Mark &m = m_marks[m_selected];
        m.width = m.kind == Text ? textHeight() : m.kind == Marker ? textHeight() * 0.72 : lineWidth();
        rebuild();
        bump();
    }
    Q_EMIT weightChanged();
}

void Retouch::setFill(bool fill)
{
    if (fill == m_fill)
        return;
    m_fill = fill;
    Q_EMIT fillChanged();
}

void Retouch::setDensity(qreal density)
{
    density = std::clamp(density, 0.25, 8.0);
    if (qFuzzyCompare(density, m_density))
        return;
    m_density = density;
    Q_EMIT densityChanged();
}

void Retouch::setFontFamily(const QString &family)
{
    if (family == m_fontFamily)
        return;
    m_fontFamily = family;
    Q_EMIT fontFamilyChanged();
    update();
}

QPointF Retouch::toImage(qreal x, qreal y) const
{
    if (width() <= 0 || height() <= 0 || m_crop.isEmpty())
        return {};
    return QPointF(m_crop.x() + x * m_crop.width() / width(), m_crop.y() + y * m_crop.height() / height());
}

qreal Retouch::lineWidth() const
{
    static const qreal widths[] = {2.5, 5, 9};
    return widths[m_weight - 1] * m_density;
}

qreal Retouch::textHeight() const
{
    static const qreal heights[] = {15, 22, 34};
    return heights[m_weight - 1] * m_density;
}

int Retouch::nextNumber() const
{
    int n = 0;
    for (const Mark &m : m_marks)
        if (m.kind == Marker)
            n = std::max(n, m.number);
    return n + 1;
}

// One mark, in picture pixels. `under` is the picture so far, for the blur
// to work on; `live` marks one still being drawn (a text shows its caret).
void Retouch::draw(QPainter &p, const Mark &m, const QImage &under, bool live) const
{
    if (m.points.isEmpty())
        return;
    const QPointF a = m.points.first(), b = m.points.last();
    QPen pen(m.colour, m.width, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin);
    p.setPen(pen);
    p.setBrush(Qt::NoBrush);

    switch (m.kind) {
    case Pen: {
        if (m.points.size() == 1) {
            p.drawPoint(a);
            break;
        }
        // through the midpoints, each point the curve's control: the
        // corners of a hand-drawn line rounded off
        QPainterPath path(a);
        for (qsizetype i = 1; i + 1 < m.points.size(); ++i)
            path.quadTo(m.points[i], (m.points[i] + m.points[i + 1]) / 2);
        path.lineTo(b);
        p.drawPath(path);
        break;
    }
    case Line:
        p.drawLine(a, b);
        break;
    case Arrow: {
        const QLineF shaft(a, b);
        const qreal head = std::min(shaft.length(), m.width * 4.2 + 6);
        if (shaft.length() < 1)
            break;
        // the shaft stops inside the head, so its round end doesn't blunt
        // the point
        QLineF back(b, a);
        back.setLength(head * 0.8);
        p.drawLine(a, back.p2());
        QLineF left(b, a), right(b, a);
        left.setLength(head);
        right.setLength(head);
        left.setAngle(left.angle() + 24);
        right.setAngle(right.angle() - 24);
        p.setPen(QPen(m.colour, 1, Qt::SolidLine, Qt::RoundCap, Qt::MiterJoin));
        p.setBrush(m.colour);
        p.drawPolygon(QPolygonF({b, left.p2(), right.p2()}));
        break;
    }
    case Rect:
    case Ellipse: {
        const QRectF box = QRectF(a, b).normalized();
        if (m.fill) {
            p.setPen(Qt::NoPen);
            p.setBrush(m.colour);
        } else {
            pen.setJoinStyle(Qt::MiterJoin);
            p.setPen(pen);
        }
        if (m.kind == Rect)
            p.drawRect(box);
        else
            p.drawEllipse(box);
        break;
    }
    case Highlight: {
        QColor wash = m.colour;
        wash.setAlphaF(0.38);
        p.fillRect(QRectF(a, b).normalized(), wash);
        break;
    }
    case Blur: {
        const QRect box = QRectF(a, b).normalized().toAlignedRect() & under.rect();
        if (box.width() < 2 || box.height() < 2)
            break;
        // down to a few pixels and back up, smoothed both ways: nothing
        // the size of a letter survives it
        const qreal cell = std::max<qreal>(8, 11 * m_density);
        const QSize small(std::max(1, qRound(box.width() / cell)), std::max(1, qRound(box.height() / cell)));
        const QImage soft = under.copy(box)
                                .scaled(small, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                                .scaled(box.size(), Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        p.save();
        p.setCompositionMode(QPainter::CompositionMode_Source);
        p.drawImage(box.topLeft(), soft);
        p.restore();
        break;
    }
    case Text: {
        QFont font(m_fontFamily);
        font.setPixelSize(std::max(6, qRound(m.width)));
        font.setWeight(QFont::DemiBold);
        const QFontMetricsF fm(font);
        p.setFont(font);
        const QStringList lines = m.text.split(QLatin1Char('\n'));
        // the click is the first line's left end, at its middle height
        qreal y = a.y() - fm.height() / 2 + fm.ascent();
        qreal endX = a.x();
        for (const QString &line : lines) {
            // a thin dark edge, so it reads on a picture of its own colour
            QPainterPath glyphs;
            glyphs.addText(QPointF(a.x(), y), font, line);
            p.setPen(QPen(QColor(0, 0, 0, 150), std::max<qreal>(1, m.width / 9), Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            p.setBrush(Qt::NoBrush);
            p.drawPath(glyphs);
            p.setPen(Qt::NoPen);
            p.setBrush(m.colour);
            p.drawPath(glyphs);
            endX = a.x() + fm.horizontalAdvance(line);
            y += fm.lineSpacing();
        }
        if (live) {
            y -= fm.lineSpacing();
            p.setPen(QPen(m.colour, std::max<qreal>(1.5, m.width / 12)));
            p.drawLine(QPointF(endX + m.width / 10, y - fm.ascent()), QPointF(endX + m.width / 10, y + fm.descent()));
        }
        break;
    }
    case Marker: {
        const qreal r = m.width;
        p.setPen(QPen(QColor(0, 0, 0, 150), std::max<qreal>(1, r / 9)));
        p.setBrush(m.colour);
        p.drawEllipse(a, r, r);
        QFont font(m_fontFamily);
        const QString label = QString::number(m.number);
        font.setPixelSize(std::max(6, qRound(r * (label.size() > 1 ? 1.0 : 1.25))));
        font.setWeight(QFont::Bold);
        p.setFont(font);
        p.setPen(inkOn(m.colour));
        p.drawText(QRectF(a.x() - r, a.y() - r, r * 2, r * 2), Qt::AlignCenter, label);
        break;
    }
    case Crop:
    case Select:
    case None:
        break;
    }
}

// the box round a mark, in picture pixels: what a click has to land in
QRectF Retouch::boundsOf(const Mark &m) const
{
    if (m.points.isEmpty() || m.kind == Crop)
        return {};
    const QPointF a = m.points.first();
    if (m.kind == Text) {
        QFont font(m_fontFamily);
        font.setPixelSize(std::max(6, qRound(m.width)));
        font.setWeight(QFont::DemiBold);
        const QFontMetricsF fm(font);
        const QStringList lines = m.text.split(QLatin1Char('\n'));
        qreal wide = 0;
        for (const QString &line : lines)
            wide = std::max(wide, fm.horizontalAdvance(line));
        return QRectF(a.x(), a.y() - fm.height() / 2, wide, fm.height() + fm.lineSpacing() * (lines.size() - 1));
    }
    if (m.kind == Marker)
        return QRectF(a.x() - m.width, a.y() - m.width, m.width * 2, m.width * 2);
    QRectF box(a, a);
    for (const QPointF &p : m.points)
        box |= QRectF(p, p).adjusted(-0.5, -0.5, 0.5, 0.5);
    // a line's own thickness (and an arrow's head) round its points
    const qreal half = m.kind == Highlight || m.kind == Blur || m.fill ? 0 : m.kind == Arrow ? m.width * 2 + 3 : m.width / 2;
    return box.adjusted(-half, -half, half, half);
}

void Retouch::select(int index)
{
    if (index == m_selected)
        return;
    m_selected = index;
    Q_EMIT selectedChanged();
    update();
}

void Retouch::checkpoint()
{
    m_past.append(m_marks);
    m_future.clear();
}

void Retouch::remove()
{
    if (m_selected < 0)
        return;
    checkpoint();
    m_marks.removeAt(m_selected);
    select(-1);
    rebuild();
    bump();
}

// a finished mark onto the flat picture (a crop only narrows what is kept)
void Retouch::apply(const Mark &m)
{
    if (m.kind == Crop) {
        const QRect box = QRectF(m.points.first(), m.points.last()).normalized().toAlignedRect() & m_crop;
        if (box.width() >= 2 && box.height() >= 2)
            m_crop = box;
        return;
    }
    QPainter p(&m_flat);
    p.setRenderHint(QPainter::Antialiasing);
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    draw(p, m, m_flat, false);
}

void Retouch::rebuild()
{
    const QSize before = m_crop.size();
    m_flat = m_base;
    m_crop = m_base.rect();
    for (const Mark &m : std::as_const(m_marks))
        apply(m);
    if (m_crop.size() != before)
        Q_EMIT imageSizeChanged();
    update();
}

void Retouch::add(const Mark &m)
{
    const QSize before = m_crop.size();
    checkpoint();
    m_marks.append(m);
    apply(m);
    if (m_crop.size() != before)
        Q_EMIT imageSizeChanged();
    bump();
}

void Retouch::bump()
{
    ++m_revision;
    Q_EMIT changed();
    update();
}

void Retouch::setTyping(bool typing)
{
    if (typing == m_typing)
        return;
    m_typing = typing;
    Q_EMIT typingChanged();
}

void Retouch::undo()
{
    if (m_typing) {
        cancel();
        return;
    }
    if (m_past.isEmpty())
        return;
    m_drawing = m_moving = false;
    select(-1);
    m_future.append(m_marks);
    m_marks = m_past.takeLast();
    rebuild();
    bump();
}

void Retouch::redo()
{
    if (m_typing) {
        // (keeping the text is a change of its own: nothing left to redo)
        commit();
        return;
    }
    if (m_future.isEmpty())
        return;
    select(-1);
    m_past.append(m_marks);
    m_marks = m_future.takeLast();
    rebuild();
    bump();
}

void Retouch::reset()
{
    cancel();
    if (m_marks.isEmpty())
        return;
    // one change: undo brings them all back
    checkpoint();
    select(-1);
    m_marks.clear();
    rebuild();
    bump();
}

bool Retouch::type(int key, const QString &text, int modifiers)
{
    if (!m_typing)
        return false;
    if (key == Qt::Key_Escape) {
        cancel();
    } else if (key == Qt::Key_Return || key == Qt::Key_Enter) {
        if (modifiers & Qt::ShiftModifier)
            m_live.text += QLatin1Char('\n');
        else
            commit();
    } else if (key == Qt::Key_Backspace) {
        m_live.text.chop(1);
    } else if (!(modifiers & (Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier)) && !text.isEmpty() && text.at(0).isPrint()) {
        m_live.text += text;
    } else {
        // a key that isn't text (an arrow, a shortcut with Ctrl): not
        // taken, but not let through to the tool keys either
        return !(modifiers & Qt::ControlModifier);
    }
    update();
    return true;
}

void Retouch::commit()
{
    if (!m_typing)
        return;
    setTyping(false);
    m_live.text = m_live.text.trimmed();
    if (!m_live.text.isEmpty())
        add(m_live);
    m_live = {};
    update();
}

void Retouch::cancel()
{
    m_drawing = false;
    m_live = {};
    setTyping(false);
    update();
}

bool Retouch::save(const QString &path)
{
    commit();
    if (m_flat.isNull() || m_crop.isEmpty() || path.isEmpty())
        return false;
    if (!QDir().mkpath(QFileInfo(path).absolutePath()))
        return false;
    return m_flat.copy(m_crop).save(path, "PNG");
}

void Retouch::press(qreal x, qreal y, bool constrain)
{
    Q_UNUSED(constrain)
    const Kind kind = kindOf(m_tool);
    if (kind == None || m_flat.isNull())
        return;
    commit();
    const QPointF at = toImage(x, y);
    if (kind == Select) {
        // the topmost mark under the pointer, with a little room round it
        const qreal room = 4 * m_density;
        int hit = -1;
        for (int i = int(m_marks.size()) - 1; i >= 0 && hit < 0; --i)
            if (boundsOf(m_marks[i]).adjusted(-room, -room, room, room).contains(at))
                hit = i;
        select(hit);
        m_moving = hit >= 0;
        m_moved = false;
        m_grip = at;
        return;
    }
    m_live = {};
    m_live.kind = kind;
    m_live.colour = m_colour;
    m_live.fill = m_fill;
    m_live.points = {at};
    if (kind == Text) {
        m_live.width = textHeight();
        setTyping(true);
    } else if (kind == Marker) {
        m_live.width = textHeight() * 0.72;
        m_live.number = nextNumber();
        m_drawing = true;
    } else {
        m_live.width = lineWidth();
        m_live.points.append(at);
        m_drawing = true;
    }
    update();
}

void Retouch::drag(qreal x, qreal y, bool constrain)
{
    if (m_moving && m_selected >= 0) {
        const QPointF at = toImage(x, y);
        const QPointF by = at - m_grip;
        if (!m_moved && std::max(std::abs(by.x()), std::abs(by.y())) < 1.5 * m_density)
            return;
        if (!m_moved)
            checkpoint();
        m_moved = true;
        m_grip = at;
        for (QPointF &p : m_marks[m_selected].points)
            p += by;
        rebuild();
        return;
    }
    if (!m_drawing)
        return;
    const QPointF at = toImage(x, y);
    const QPointF from = m_live.points.first();
    switch (m_live.kind) {
    case Pen:
        // (the second point was a copy of the first, to make it a line)
        if (QLineF(m_live.points.last(), at).length() >= 0.75)
            m_live.points.append(at);
        break;
    case Line:
    case Arrow:
        m_live.points.last() = constrain ? snapped(from, at) : at;
        break;
    case Rect:
    case Ellipse: {
        const QRectF box = boxOf(from, at, constrain);
        // the corner dragged, not the box's own bottom right
        m_live.points.last() = QPointF(at.x() < from.x() ? box.left() : box.right(), at.y() < from.y() ? box.top() : box.bottom());
        break;
    }
    case Marker:
        m_live.points.first() = at;
        break;
    default:
        m_live.points.last() = at;
        break;
    }
    update();
}

void Retouch::release(qreal x, qreal y, bool constrain)
{
    if (m_moving) {
        drag(x, y, constrain);
        m_moving = false;
        if (m_moved)
            bump();
        return;
    }
    if (!m_drawing)
        return;
    drag(x, y, constrain);
    m_drawing = false;
    const Mark m = m_live;
    m_live = {};
    const QPointF a = m.points.first(), b = m.points.last();
    const qreal span = std::max(std::abs(b.x() - a.x()), std::abs(b.y() - a.y()));
    // a click with a dragging tool leaves nothing (a dot with the pen)
    const bool nothing = m.kind != Pen && m.kind != Marker && span < 2 * m_density;
    if (!nothing)
        add(m);
    update();
}

void Retouch::mousePressEvent(QMouseEvent *event)
{
    press(event->position().x(), event->position().y(), event->modifiers().testFlag(Qt::ShiftModifier));
    event->accept();
}

void Retouch::mouseMoveEvent(QMouseEvent *event)
{
    drag(event->position().x(), event->position().y(), event->modifiers().testFlag(Qt::ShiftModifier));
    event->accept();
}

void Retouch::mouseReleaseEvent(QMouseEvent *event)
{
    release(event->position().x(), event->position().y(), event->modifiers().testFlag(Qt::ShiftModifier));
    event->accept();
}

void Retouch::paint(QPainter *painter)
{
    if (m_flat.isNull() || m_crop.isEmpty() || width() <= 0 || height() <= 0)
        return;
    painter->setRenderHint(QPainter::Antialiasing);
    painter->setRenderHint(QPainter::SmoothPixmapTransform);
    painter->drawImage(QRectF(0, 0, width(), height()), m_flat, QRectF(m_crop));
    if (m_selected >= 0 && m_selected < m_marks.size()) {
        // the mark picked up: boxed, in dashes that show on anything
        const QRectF b = boundsOf(m_marks[m_selected]);
        const qreal sx = width() / m_crop.width(), sy = height() / m_crop.height();
        const QRectF box = QRectF((b.x() - m_crop.x()) * sx, (b.y() - m_crop.y()) * sy, b.width() * sx, b.height() * sy).adjusted(-4, -4, 4, 4);
        painter->setBrush(Qt::NoBrush);
        painter->setPen(QPen(QColor(0, 0, 0, 200), 1.5));
        painter->drawRect(box);
        painter->setPen(QPen(Qt::white, 1.5, Qt::DashLine));
        painter->drawRect(box);
    }
    if (m_live.kind == None)
        return;

    // the mark in hand, in the picture's pixels
    painter->save();
    painter->scale(width() / m_crop.width(), height() / m_crop.height());
    painter->translate(-m_crop.topLeft());
    if (m_live.kind == Crop) {
        // what would go is dimmed; what would stay is outlined
        const QRectF keep = QRectF(m_live.points.first(), m_live.points.last()).normalized() & QRectF(m_crop);
        QPainterPath gone;
        gone.addRect(QRectF(m_crop));
        gone.addRect(keep);
        painter->fillPath(gone, QColor(0, 0, 0, 150));
        const qreal px = m_crop.width() / width();
        painter->setPen(QPen(m_colour, 1.5 * px, Qt::DashLine));
        painter->setBrush(Qt::NoBrush);
        painter->drawRect(keep);
    } else {
        draw(*painter, m_live, m_flat, true);
    }
    painter->restore();
}
