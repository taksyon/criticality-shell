// SPDX-License-Identifier: GPL-3.0-only
#include "retouch.h"

#include <QCursor>
#include <QDir>
#include <QFileInfo>
#include <QFont>
#include <QFontMetricsF>
#include <QHoverEvent>
#include <QImageReader>
#include <QLineF>
#include <QMouseEvent>
#include <QPainter>
#include <QPainterPath>
#include <QPolygonF>
#include <QQuickWindow>
#include <QtMath>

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

// how far `p` is from the stretch of line between `a` and `b`
qreal distanceTo(const QPointF &p, const QPointF &a, const QPointF &b)
{
    const QPointF ab = b - a;
    const qreal len2 = QPointF::dotProduct(ab, ab);
    const qreal t = len2 > 0 ? std::clamp(QPointF::dotProduct(p - a, ab) / len2, 0.0, 1.0) : 0;
    return QLineF(p, a + ab * t).length();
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
    static const char *const names[] = {"pen", "line", "arrow", "rect", "ellipse", "highlight", "blur", "text", "marker", "crop", "select", "pixelate", "spotlight", "picker"};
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
    m_drawing = m_moving = m_picking = false;
    m_resizing = NoHandle;
    select(-1);
    m_tool = tool;
    const Kind kind = kindOf(tool);
    setAcceptedMouseButtons(kind == None ? Qt::NoButton : Qt::LeftButton);
    // (the select tool's pointer says what a press would do: see
    // hoverMoveEvent)
    setAcceptHoverEvents(kind == Select);
    m_cursor = -1;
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
    // (not one with no colour to it: that would be a change to undo
    // with nothing to see)
    if (m_selected >= 0 && m_marks[m_selected].colour != colour) {
        const Kind kind = m_marks[m_selected].kind;
        if (kind != Blur && kind != Pixelate && kind != Spotlight) {
            // (a turn of the colour wheel is many colours, one after the
            // other: one change to undo, not hundreds)
            if (m_tinted != m_selected) {
                checkpoint();
                m_tinted = m_selected;
            }
            m_marks[m_selected].colour = colour;
            rebuild();
            bump();
        }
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
    case Blur:
    case Pixelate: {
        const QRect box = QRectF(a, b).normalized().toAlignedRect() & under.rect();
        if (box.width() < 2 || box.height() < 2)
            break;
        // down to a few pixels and back up: nothing the size of a letter
        // survives it. Smoothed on the way back up it is a blur; left as
        // it is, the few pixels are blocks.
        const bool blocks = m.kind == Pixelate;
        const qreal cell = blocks ? std::max<qreal>(8, 12 * m_density) : std::max<qreal>(8, 11 * m_density);
        const QSize small(std::max(1, qCeil(box.width() / cell)), std::max(1, qCeil(box.height() / cell)));
        const QImage soft = under.copy(box)
                                .scaled(small, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                                .scaled(box.size(), Qt::IgnoreAspectRatio, blocks ? Qt::FastTransformation : Qt::SmoothTransformation);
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
    // (a spotlight is not drawn over the picture: see apply())
    case Spotlight:
    case Crop:
    case Select:
    case Picker:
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
    // a line's own thickness (and an arrow's head) round its points
    const bool flat = m.kind == Highlight || m.kind == Blur || m.kind == Pixelate || m.kind == Spotlight || ((m.kind == Rect || m.kind == Ellipse) && m.fill);
    const qreal half = flat ? 0 : m.kind == Arrow ? m.width * 2 + 3 : m.width / 2;
    return coreOf(m).adjusted(-half, -half, half, half);
}

QRectF Retouch::coreOf(const Mark &m) const
{
    if (m.points.isEmpty())
        return {};
    if (m.kind == Text || m.kind == Marker)
        return boundsOf(m);
    qreal left = m.points.first().x(), right = left, top = m.points.first().y(), bottom = top;
    for (const QPointF &p : m.points) {
        left = std::min(left, p.x());
        right = std::max(right, p.x());
        top = std::min(top, p.y());
        bottom = std::max(bottom, p.y());
    }
    return QRectF(QPointF(left, top), QPointF(right, bottom));
}

// whether a press at `at` is on the mark: on the line itself for a line,
// and on the edge of an outline, so that what lies inside one (or across a
// line's box) can still be reached
bool Retouch::hits(const Mark &m, const QPointF &at, qreal room) const
{
    if (m.points.isEmpty() || m.kind == Crop)
        return false;
    if (!boundsOf(m).adjusted(-room, -room, room, room).contains(at))
        return false;
    const qreal reach = room + m.width / 2;
    switch (m.kind) {
    case Pen:
    case Line:
    case Arrow: {
        const qreal near = reach + (m.kind == Arrow ? m.width : 0);
        for (qsizetype i = 1; i < m.points.size(); ++i)
            if (distanceTo(at, m.points[i - 1], m.points[i]) <= near)
                return true;
        return m.points.size() == 1;
    }
    case Rect:
    case Spotlight: {
        if (m.kind == Rect && m.fill)
            return true;
        const qreal in = reach + 3 * m_density;
        const QRectF inside = coreOf(m).adjusted(in, in, -in, -in);
        return !inside.isValid() || !inside.contains(at);
    }
    case Ellipse: {
        if (m.fill)
            return true;
        const QRectF core = coreOf(m);
        const qreal rx = core.width() / 2, ry = core.height() / 2;
        if (rx < 1 || ry < 1)
            return true;
        const QPointF d = at - core.center();
        const qreal r = std::hypot(d.x() / rx, d.y() / ry);
        return std::abs(r - 1) * std::min(rx, ry) <= reach + 3 * m_density;
    }
    default:
        return true;
    }
}

QPointF Retouch::toItem(const QPointF &p) const
{
    if (m_crop.isEmpty())
        return {};
    return QPointF((p.x() - m_crop.x()) * width() / m_crop.width(), (p.y() - m_crop.y()) * height() / m_crop.height());
}

// the handles round a mark, where they are shown: a line has one at each
// end; anything else has its box's corners and, where there is room and it
// has sides of its own to stretch, the middles of its sides
QList<Retouch::Grip> Retouch::gripsOf(const Mark &m) const
{
    if (m.points.isEmpty())
        return {};
    if (m.kind == Line || m.kind == Arrow)
        return {{toItem(m.points.first()), First}, {toItem(m.points.last()), Last}};
    const QRectF b = boundsOf(m);
    const QRectF box = QRectF(toItem(b.topLeft()), toItem(b.bottomRight())).adjusted(-4, -4, 4, 4);
    QList<Grip> grips = {
        {box.topLeft(), Left | Top},
        {box.topRight(), Right | Top},
        {box.bottomRight(), Right | Bottom},
        {box.bottomLeft(), Left | Bottom},
    };
    if (m.kind == Text || m.kind == Marker)
        return grips;
    if (box.width() >= 36) {
        grips.append({QPointF(box.center().x(), box.top()), Top});
        grips.append({QPointF(box.center().x(), box.bottom()), Bottom});
    }
    if (box.height() >= 36) {
        grips.append({QPointF(box.left(), box.center().y()), Left});
        grips.append({QPointF(box.right(), box.center().y()), Right});
    }
    return grips;
}

int Retouch::handleAt(qreal x, qreal y) const
{
    if (m_selected < 0 || m_selected >= m_marks.size())
        return NoHandle;
    const QList<Grip> grips = gripsOf(m_marks[m_selected]);
    for (const Grip &g : grips)
        if (std::abs(g.at.x() - x) <= 9 && std::abs(g.at.y() - y) <= 9)
            return g.handle;
    return NoHandle;
}

// `from` (whose points span `box`) with one handle pulled `by` this much,
// the pointer now at `at`. A line's end goes where the pointer is. A text
// or a number has a size, not sides: it grows in proportion, away from the
// corner opposite. So does anything else with `constrain`.
Retouch::Mark Retouch::resized(const Mark &from, const QRectF &box, int handle, const QPointF &by, const QPointF &at, bool constrain) const
{
    Mark m = from;
    if (handle & (First | Last)) {
        const bool first = handle & First;
        const QPointF other = first ? from.points.last() : from.points.first();
        (first ? m.points.first() : m.points.last()) = constrain ? snapped(other, at) : at;
        return m;
    }
    const bool corner = (handle & (Left | Right)) && (handle & (Top | Bottom));
    const bool sized = from.kind == Text || from.kind == Marker;
    const qreal least = 2 * m_density;
    qreal sx = 1, sy = 1;
    QRectF to = box;
    if (sized || (constrain && corner)) {
        const QPointF anchor(handle & Left ? box.right() : box.left(), handle & Top ? box.bottom() : box.top());
        const QPointF was(handle & Left ? box.left() : box.right(), handle & Top ? box.top() : box.bottom());
        const QPointF span = was - anchor;
        const qreal len2 = QPointF::dotProduct(span, span);
        // along the box's own diagonal
        qreal s = len2 > 0 ? QPointF::dotProduct(was + by - anchor, span) / len2 : 1;
        s = std::max({s, 0.05, least / std::max<qreal>(1, std::max(box.width(), box.height()))});
        if (sized && from.width > 0)
            s = std::clamp(s, 6 * m_density / from.width, 400 * m_density / from.width);
        sx = sy = s;
        to = QRectF(anchor, anchor + span * s).normalized();
    } else {
        if (handle & Left)
            to.setLeft(std::min(box.left() + by.x(), box.right() - least));
        if (handle & Right)
            to.setRight(std::max(box.right() + by.x(), box.left() + least));
        if (handle & Top)
            to.setTop(std::min(box.top() + by.y(), box.bottom() - least));
        if (handle & Bottom)
            to.setBottom(std::max(box.bottom() + by.y(), box.top() + least));
        sx = box.width() > 0.5 ? to.width() / box.width() : 1;
        sy = box.height() > 0.5 ? to.height() / box.height() : 1;
    }
    for (QPointF &p : m.points)
        p = QPointF(to.left() + (p.x() - box.left()) * sx, to.top() + (p.y() - box.top()) * sy);
    if (sized)
        m.width = from.width * sx;
    return m;
}

void Retouch::pickAt(const QPointF &at)
{
    const QPoint px(qFloor(at.x()), qFloor(at.y()));
    if (!m_crop.contains(px) || !m_flat.rect().contains(px))
        return;
    QColor c = m_flat.pixelColor(px);
    c.setAlpha(255);
    Q_EMIT picked(c);
}

void Retouch::select(int index)
{
    if (index == m_selected)
        return;
    m_tinted = -1;
    m_selected = index;
    Q_EMIT selectedChanged();
    update();
}

void Retouch::checkpoint()
{
    m_past.append(m_marks);
    m_future.clear();
    m_tinted = -1;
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
    ++m_flatRevision;
    if (m.kind == Spotlight) {
        const QRect box = QRectF(m.points.first(), m.points.last()).normalized().toAlignedRect() & m_flat.rect();
        if (box.isEmpty())
            return;
        // the first: the picture as it was is kept (a copy of its own,
        // taken before anything paints on this one), and all of it outside
        // the box dimmed
        const bool first = m_lit.isNull();
        if (first)
            m_lit = m_flat.copy();
        QPainter p(&m_flat);
        if (first) {
            QPainterPath rest;
            rest.addRect(QRectF(m_flat.rect()));
            rest.addRect(QRectF(box));
            p.fillPath(rest, QColor(0, 0, 0, 150));
        } else {
            // another: its box is lit again
            p.setCompositionMode(QPainter::CompositionMode_Source);
            p.drawImage(box.topLeft(), m_lit, box);
        }
        return;
    }
    {
        QPainter p(&m_flat);
        p.setRenderHint(QPainter::Antialiasing);
        p.setRenderHint(QPainter::SmoothPixmapTransform);
        draw(p, m, m_flat, false);
    }
    // (and on the undimmed one, for a later spotlight to show)
    if (!m_lit.isNull()) {
        QPainter p(&m_lit);
        p.setRenderHint(QPainter::Antialiasing);
        p.setRenderHint(QPainter::SmoothPixmapTransform);
        draw(p, m, m_lit, false);
    }
}

void Retouch::rebuild()
{
    const QSize before = m_crop.size();
    m_flat = m_base;
    ++m_flatRevision;
    m_lit = {};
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
    m_resizing = NoHandle;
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
    if (kind == Picker) {
        m_picking = true;
        pickAt(at);
        return;
    }
    if (kind == Select) {
        m_resizing = NoHandle;
        m_moving = m_moved = false;
        m_grip = at;
        // a handle of the mark picked up, first
        if (const int handle = handleAt(x, y)) {
            m_resizing = handle;
            m_origin = m_marks[m_selected];
            m_originBox = coreOf(m_origin);
            return;
        }
        // then the topmost mark under the pointer, with a little room
        // round it; failing that, the one picked up by anywhere in its box
        const qreal room = 5 * m_density;
        int hit = -1;
        for (int i = int(m_marks.size()) - 1; i >= 0 && hit < 0; --i)
            if (hits(m_marks[i], at, room))
                hit = i;
        if (hit < 0 && m_selected >= 0 && boundsOf(m_marks[m_selected]).adjusted(-room, -room, room, room).contains(at))
            hit = m_selected;
        select(hit);
        m_moving = hit >= 0;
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
    if (m_picking) {
        pickAt(toImage(x, y));
        return;
    }
    if (m_resizing != NoHandle && m_selected >= 0) {
        const QPointF at = toImage(x, y);
        const QPointF by = at - m_grip;
        if (!m_moved && std::max(std::abs(by.x()), std::abs(by.y())) < 1.5 * m_density)
            return;
        if (!m_moved)
            checkpoint();
        m_moved = true;
        m_marks[m_selected] = resized(m_origin, m_originBox, m_resizing, by, at, constrain);
        rebuild();
        return;
    }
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
    if (m_picking) {
        m_picking = false;
        Q_EMIT pickEnded();
        return;
    }
    if (m_resizing != NoHandle) {
        drag(x, y, constrain);
        m_resizing = NoHandle;
        if (m_moved)
            bump();
        return;
    }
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

// the select tool's pointer: what a press here would do
void Retouch::hoverMoveEvent(QHoverEvent *event)
{
    if (kindOf(m_tool) != Select || m_flat.isNull())
        return;
    const QPointF pos = event->position();
    int shape = Qt::ArrowCursor;
    if (const int handle = handleAt(pos.x(), pos.y())) {
        const bool across = handle & (Left | Right), up = handle & (Top | Bottom);
        if (handle & (First | Last))
            shape = Qt::CrossCursor;
        else if (across && up)
            shape = ((handle & Left) != 0) == ((handle & Top) != 0) ? Qt::SizeFDiagCursor : Qt::SizeBDiagCursor;
        else
            shape = across ? Qt::SizeHorCursor : Qt::SizeVerCursor;
    } else {
        const QPointF at = toImage(pos.x(), pos.y());
        const qreal room = 5 * m_density;
        bool over = m_selected >= 0 && boundsOf(m_marks[m_selected]).adjusted(-room, -room, room, room).contains(at);
        for (qsizetype i = 0; i < m_marks.size() && !over; ++i)
            over = hits(m_marks[i], at, room);
        if (over)
            shape = Qt::SizeAllCursor;
    }
    if (shape != m_cursor) {
        m_cursor = shape;
        setCursor(QCursor(Qt::CursorShape(shape)));
    }
}

void Retouch::paint(QPainter *painter)
{
    if (m_flat.isNull() || m_crop.isEmpty() || width() <= 0 || height() <= 0)
        return;
    painter->setRenderHint(QPainter::Antialiasing);
    painter->setRenderHint(QPainter::SmoothPixmapTransform);
    // The picture is far bigger than it is shown, and fitting it is the
    // dear part of a repaint (a 5 megapixel shot, smoothed down). So it is
    // fitted once for each change to it, not once for each repaint: while
    // a line is being drawn the picture under it is the same every time.
    const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1;
    const QSize shown = (QSizeF(width(), height()) * dpr).toSize().expandedTo(QSize(1, 1));
    if (m_fitRevision != m_flatRevision || m_fitCrop != m_crop || m_fit.size() != shown) {
        m_fit = m_flat.copy(m_crop).scaled(shown, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        m_fitRevision = m_flatRevision;
        m_fitCrop = m_crop;
    }
    painter->drawImage(QRectF(0, 0, width(), height()), m_fit);
    if (m_selected >= 0 && m_selected < m_marks.size()) {
        // the mark picked up: boxed, in dashes that show on anything (a
        // line is its own box), with its handles
        const Mark &m = m_marks[m_selected];
        if (m.kind != Line && m.kind != Arrow) {
            const QRectF b = boundsOf(m);
            const QRectF box = QRectF(toItem(b.topLeft()), toItem(b.bottomRight())).adjusted(-4, -4, 4, 4);
            painter->setBrush(Qt::NoBrush);
            painter->setPen(QPen(QColor(0, 0, 0, 200), 1.5));
            painter->drawRect(box);
            painter->setPen(QPen(Qt::white, 1.5, Qt::DashLine));
            painter->drawRect(box);
        }
        painter->setPen(QPen(QColor(0, 0, 0, 220), 1.5));
        painter->setBrush(Qt::white);
        const QList<Grip> grips = gripsOf(m);
        for (const Grip &g : grips)
            painter->drawRect(QRectF(g.at.x() - 4, g.at.y() - 4, 8, 8));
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
    } else if (m_live.kind == Spotlight) {
        // as it will be: the rest dimmed, or (with one there already) this
        // much more lit
        const QRectF keep = QRectF(m_live.points.first(), m_live.points.last()).normalized() & QRectF(m_crop);
        if (m_lit.isNull()) {
            QPainterPath rest;
            rest.addRect(QRectF(m_crop));
            rest.addRect(keep);
            painter->fillPath(rest, QColor(0, 0, 0, 150));
        } else {
            painter->drawImage(keep, m_lit, keep);
        }
    } else {
        draw(*painter, m_live, m_flat, true);
    }
    painter->restore();
}
