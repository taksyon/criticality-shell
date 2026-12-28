// plugin/src/retouch.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "retouch.h"
#include "textbox.h"

#include <QClipboard>
#include <QCursor>
#include <QDir>
#include <QFileInfo>
#include <QFont>
#include <QFontMetricsF>
#include <QGuiApplication>
#include <QHoverEvent>
#include <QImageReader>
#include <QLineF>
#include <QMouseEvent>
#include <QPainter>
#include <QPainterPath>
#include <QPolygonF>
#include <QQuickWindow>
#include <QSaveFile>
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

// a curved arrow's shaft: from `a` to `b` by way of `through`, the point
// half way along it
QPainterPath bowOf(const QPointF &a, const QPointF &through, const QPointF &b)
{
    QPainterPath path(a);
    path.quadTo(through * 2 - (a + b) / 2, b);
    return path;
}

// a regular figure of `tips` points round `centre`, one of them at `angle`
// (radians); `inner` > 0 puts a corner at that radius between each pair (a
// star). Closed: the first point again at the end.
QList<QPointF> figureOf(const QPointF &centre, qreal radius, qreal angle, int tips, qreal inner)
{
    QList<QPointF> out;
    const int n = inner > 0 ? tips * 2 : tips;
    for (int i = 0; i < n; ++i) {
        const qreal r = inner > 0 && i % 2 ? inner : radius;
        const qreal at = angle + 2 * M_PI * i / n;
        out.append(centre + QPointF(std::cos(at), std::sin(at)) * r);
    }
    out.append(out.first());
    return out;
}

// black or white, whichever reads on `c`
QColor inkOn(const QColor &c)
{
    const qreal luma = 0.2126 * c.redF() + 0.7152 * c.greenF() + 0.0722 * c.blueF();
    return luma > 0.55 ? QColor(Qt::black) : QColor(Qt::white);
}

// the pointer over a handle: which way it pulls
Qt::CursorShape cursorOver(bool left, bool right, bool top, bool bottom)
{
    if ((left || right) && (top || bottom))
        return left == top ? Qt::SizeFDiagCursor : Qt::SizeBDiagCursor;
    return left || right ? Qt::SizeHorCursor : Qt::SizeVerCursor;
}

}

Retouch::Retouch(QQuickItem *parent)
    : QQuickPaintedItem(parent)
{
    setAntialiasing(true);
    setAcceptedMouseButtons(Qt::NoButton);
    // (pointer() is known before a tool that asks for it is taken up)
    setAcceptHoverEvents(true);
    m_hold.setSingleShot(true);
    m_hold.setInterval(450);
    connect(&m_hold, &QTimer::timeout, this, [this] {
        if (m_drawing && !m_snapped && m_live.kind == Pen && recognise())
            update();
    });
    // (the ring is as wide as the stroke will be, as the picture is shown)
    connect(this, &Retouch::viewChanged, this, &Retouch::rubSizeChanged);
    connect(this, &Retouch::weightChanged, this, &Retouch::rubSizeChanged);
    connect(this, &Retouch::densityChanged, this, &Retouch::rubSizeChanged);
}

void Retouch::setSmart(bool smart)
{
    if (smart == m_smart)
        return;
    m_smart = smart;
    if (!smart)
        m_hold.stop();
    Q_EMIT smartChanged();
}

// A closed pen stroke with the corners of a triangle or a five-pointed
// star: `shape` becomes that figure, regular, where and as large as it was
// drawn and turned the way it was (upright when nearly so).
bool Retouch::figure(Mark &shape, QString &name) const
{
    const QList<QPointF> &pts = m_live.points;
    // the same number of points evenly round the loop, back to its start
    QList<QPointF> loop = pts;
    loop.append(pts.first());
    qreal length = 0;
    for (qsizetype i = 1; i < loop.size(); ++i)
        length += QLineF(loop[i - 1], loop[i]).length();
    const int n = 120;
    QList<QPointF> even;
    qreal walked = 0;
    qsizetype seg = 1;
    for (int i = 0; i < n; ++i) {
        const qreal want = length * i / n;
        while (seg < loop.size() - 1 && walked + QLineF(loop[seg - 1], loop[seg]).length() < want) {
            walked += QLineF(loop[seg - 1], loop[seg]).length();
            ++seg;
        }
        const qreal len = QLineF(loop[seg - 1], loop[seg]).length();
        even.append(len > 0 ? loop[seg - 1] + (loop[seg] - loop[seg - 1]) * std::min<qreal>(1, (want - walked) / len) : loop[seg]);
    }
    // how far the line turns at each point, over a short run either side
    const int k = 5;
    QList<qreal> turn(n);
    for (int i = 0; i < n; ++i) {
        const QPointF in = even[i] - even[(i - k + n) % n], out = even[(i + k) % n] - even[i];
        turn[i] = std::atan2(in.x() * out.y() - in.y() * out.x(), QPointF::dotProduct(in, out)) * 180 / M_PI;
    }
    // the corners: where it turns most, one to a neighbourhood
    QList<int> corners;
    for (int i = 0; i < n; ++i) {
        if (std::abs(turn[i]) < 48)
            continue;
        bool most = true;
        for (int d = -5; d <= 5 && most; ++d) {
            const int j = (i + d + n) % n;
            most = d == 0 || std::abs(turn[j]) < std::abs(turn[i]) || (std::abs(turn[j]) == std::abs(turn[i]) && d > 0);
        }
        if (most)
            corners.append(i);
    }
    int tips = 0;
    qreal inner = 0;
    QList<QPointF> at;
    const auto sameWay = [&] {
        for (int c : corners)
            if ((turn[c] > 0) != (turn[corners.first()] > 0))
                return false;
        return true;
    };
    if (corners.size() == 3 && sameWay()) {
        tips = 3;
        for (int c : corners)
            at.append(even[c]);
    } else if (corners.size() == 5 && sameWay()) {
        // drawn in one line through itself: each corner turns well past a
        // pentagon's
        for (int c : corners)
            if (std::abs(turn[c]) < 105)
                return false;
        tips = 5;
        for (int c : corners)
            at.append(even[c]);
    } else if (corners.size() >= 9 && corners.size() <= 11 && !sameWay()) {
        // its outline: the five corners farthest out are the points
        QPointF middle;
        for (const QPointF &p : even)
            middle += p / n;
        QList<int> far = corners;
        std::sort(far.begin(), far.end(), [&](int x, int y) {
            return QLineF(middle, even[x]).length() > QLineF(middle, even[y]).length();
        });
        tips = 5;
        for (int i = 0; i < 5; ++i)
            at.append(even[far[i]]);
    } else {
        return false;
    }
    QPointF centre;
    for (const QPointF &p : at)
        centre += p / at.size();
    qreal radius = 0, sine = 0, cosine = 0;
    for (const QPointF &p : at) {
        radius += QLineF(centre, p).length() / at.size();
        const qreal angle = std::atan2(p.y() - centre.y(), p.x() - centre.x());
        sine += std::sin(angle * tips);
        cosine += std::cos(angle * tips);
    }
    // the points evenly round the middle, or it is some other figure
    for (const QPointF &p : at)
        if (std::abs(QLineF(centre, p).length() - radius) > radius * 0.35)
            return false;
    if (std::hypot(sine, cosine) < at.size() * 0.6)
        return false;
    qreal angle = std::atan2(sine, cosine) / tips;
    // a point straight up, down or to a side when it nearly is
    const qreal quarter = M_PI / 2;
    for (int q = 0; q < 4; ++q) {
        const qreal step = 2 * M_PI / tips;
        qreal off = std::fmod(angle - q * quarter, step);
        if (off > step / 2)
            off -= step;
        if (off < -step / 2)
            off += step;
        if (std::abs(off) < 10 * M_PI / 180 && (tips == 3 || q % 2)) {
            angle -= off;
            break;
        }
    }
    if (tips == 5)
        inner = radius * 0.382;
    shape.kind = Pen;
    shape.sharp = true;
    shape.points = figureOf(centre, radius, angle, tips, inner);
    name = tips == 3 ? QStringLiteral("triangle") : QStringLiteral("star");
    return true;
}

// What the pen stroke was meant as, if it was drawn like one of these:
//   a line     it never strays far from the straight run between its ends
//   an arrow   a straight shaft out to its farthest point, then a short
//              scribble back round that point (the head)
//   a bent     the same with the shaft one even bend: a curved arrow,
//   arrow      through the shaft's middle
//   a loop     it ends near where it began. With three corners it is a
//              triangle and with five sharp ones (or the ten of a star's
//              outline) a five-pointed star, both made regular; otherwise
//              an ellipse if its points keep to the ellipse in its box, a
//              rectangle if they keep to the box's sides
// The stroke is replaced by the clean shape (the stroke's colour and
// weight; never filled). Anything else stays as drawn.
bool Retouch::recognise(bool aloud)
{
    const QList<QPointF> &pts = m_live.points;
    if (pts.size() < 6)
        return false;
    qreal length = 0;
    // (QRectF::united takes no notice of a rectangle without a size)
    qreal left = pts.first().x(), right = left, top = pts.first().y(), bottom = top;
    for (qsizetype i = 1; i < pts.size(); ++i) {
        length += QLineF(pts[i - 1], pts[i]).length();
        left = std::min(left, pts[i].x());
        right = std::max(right, pts[i].x());
        top = std::min(top, pts[i].y());
        bottom = std::max(bottom, pts[i].y());
    }
    const QRectF box(QPointF(left, top), QPointF(right, bottom));
    const qreal diagonal = std::hypot(box.width(), box.height());
    // too small to mean anything
    if (length < 24 * m_density || diagonal < 16 * m_density)
        return false;
    const QPointF a = pts.first(), b = pts.last();
    const qreal chord = QLineF(a, b).length();
    const auto strays = [&pts](qsizetype from, qsizetype to, const QPointF &p, const QPointF &q) {
        qreal most = 0;
        for (qsizetype i = from; i <= to; ++i)
            most = std::max(most, distanceTo(pts[i], p, q));
        return most;
    };
    // level or plumb when it is nearly so
    const auto squared = [](const QPointF &p, QPointF q) {
        const QLineF line(p, q);
        const qreal off = std::fmod(line.angle(), 90.0);
        if (std::min(off, 90.0 - off) < 4.0) {
            if (std::abs(q.x() - p.x()) > std::abs(q.y() - p.y()))
                q.setY(p.y());
            else
                q.setX(p.x());
        }
        return q;
    };
    Mark shape = m_live;
    shape.fill = false;
    QString name;

    if (chord > 0 && length <= chord * 1.15 && strays(0, pts.size() - 1, a, b) <= std::max(chord * 0.06, 3 * m_density)) {
        shape.kind = Line;
        shape.points = {a, squared(a, b)};
        name = QStringLiteral("line");
    } else {
        // an arrow: out to the farthest point, then the head
        qsizetype tip = 0;
        qreal reach = 0, walked = 0, toTip = 0;
        for (qsizetype i = 1; i < pts.size(); ++i) {
            walked += QLineF(pts[i - 1], pts[i]).length();
            const qreal d = QLineF(a, pts[i]).length();
            if (d > reach) {
                reach = d;
                tip = i;
                toTip = walked;
            }
        }
        // (the head may come back to the tip, a hair farther out: the tip
        // is where the line first got there)
        walked = 0;
        for (qsizetype i = 1; i < tip; ++i) {
            walked += QLineF(pts[i - 1], pts[i]).length();
            if (QLineF(a, pts[i]).length() >= reach - std::max(reach * 0.02, 2 * m_density)) {
                tip = i;
                toTip = walked;
                break;
            }
        }
        const qreal after = length - toTip;
        bool head = tip >= 3 && tip < pts.size() - 2 && toTip <= reach * 1.12 && after >= reach * 0.12 && after <= reach * 1.1
            && strays(0, tip, a, pts[tip]) <= std::max(reach * 0.07, 3 * m_density);
        // the head stays round the tip
        for (qsizetype i = tip + 1; head && i < pts.size(); ++i)
            head = QLineF(pts[tip], pts[i]).length() <= reach * 0.5;
        // a bent shaft: one even curve out to where the line first doubles
        // back (the head), which need not be its farthest point
        bool bent = false;
        QPointF through;
        if (!head && chord > diagonal * 0.3) {
            QList<qreal> along(pts.size(), 0);
            for (qsizetype i = 1; i < pts.size(); ++i)
                along[i] = along[i - 1] + QLineF(pts[i - 1], pts[i]).length();
            const qreal span = std::max(5 * m_density, length * 0.04);
            qsizetype end = -1;
            qreal sharpest = 0;
            for (qsizetype i = 1, from = 0, to = 0; i < pts.size() - 1; ++i) {
                while (along[i] - along[from + 1] >= span)
                    ++from;
                while (to < pts.size() - 1 && along[to] - along[i] < span)
                    ++to;
                if (along[i] < length * 0.4 || along[i] - along[from] < span * 0.5 || along[to] - along[i] < span * 0.5)
                    continue;
                const QPointF in = pts[i] - pts[from], out = pts[to] - pts[i];
                const qreal turn = std::abs(std::atan2(in.x() * out.y() - in.y() * out.x(), QPointF::dotProduct(in, out))) * 180 / M_PI;
                if (turn >= 110 && turn > sharpest) {
                    sharpest = turn;
                    end = i;
                } else if (end >= 0 && turn < 110) {
                    break;
                }
            }
            const qreal shaft = end >= 0 ? along[end] : 0, rest = length - shaft;
            if (end >= 5 && rest >= shaft * 0.08 && rest <= shaft * 0.9) {
                qsizetype mid = 1;
                while (mid < end && along[mid] < shaft / 2)
                    ++mid;
                through = pts[mid];
                const QPainterPath bow = bowOf(a, through, pts[end]);
                QList<QPointF> curve;
                for (int i = 0; i <= 24; ++i)
                    curve.append(bow.pointAtPercent(i / 24.0));
                qreal off = 0;
                for (qsizetype i = 0; i <= end; ++i) {
                    qreal nearest = 1e9;
                    for (qsizetype k = 1; k < curve.size(); ++k)
                        nearest = std::min(nearest, distanceTo(pts[i], curve[k - 1], curve[k]));
                    off = std::max(off, nearest);
                }
                bent = distanceTo(through, a, pts[end]) >= shaft * 0.06 && off <= std::max(shaft * 0.07, 3 * m_density);
                // the head stays round the tip
                for (qsizetype i = end + 1; bent && i < pts.size(); ++i)
                    bent = QLineF(pts[end], pts[i]).length() <= shaft * 0.4;
                tip = end;
            }
        }
        if (head) {
            shape.kind = Arrow;
            shape.points = {a, a + (squared(a, pts[tip]) - a)};
            name = QStringLiteral("arrow");
        } else if (bent) {
            shape.kind = Arrow;
            shape.points = {a, through, pts[tip]};
            name = QStringLiteral("curved arrow");
        } else if (chord <= diagonal * 0.3 && length >= diagonal * 1.8 && figure(shape, name)) {
            // a triangle or a star
        } else if (chord <= diagonal * 0.3 && length >= diagonal * 1.8 && box.width() > 6 * m_density && box.height() > 6 * m_density) {
            // a loop: which outline its points keep to
            const QPointF c = box.center();
            const qreal rx = box.width() / 2, ry = box.height() / 2;
            qreal round = 0, square = 0;
            for (const QPointF &p : pts) {
                const qreal nx = (p.x() - c.x()) / rx, ny = (p.y() - c.y()) / ry;
                round += std::abs(std::hypot(nx, ny) - 1);
                square += 1 - std::max(std::abs(nx), std::abs(ny));
            }
            round /= pts.size();
            square /= pts.size();
            if (std::min(round, square) > 0.2)
                return false;
            QRectF out = box;
            // nearly a square or a circle: one
            if (std::abs(out.width() - out.height()) <= 0.12 * std::max(out.width(), out.height())) {
                const qreal side = (out.width() + out.height()) / 2;
                out = QRectF(c.x() - side / 2, c.y() - side / 2, side, side);
            }
            shape.kind = round < square ? Ellipse : Rect;
            shape.points = {out.topLeft(), out.bottomRight()};
            name = shape.kind == Ellipse ? QStringLiteral("ellipse") : QStringLiteral("rect");
        } else {
            return false;
        }
    }
    m_live = shape;
    m_snapped = true;
    if (aloud)
        Q_EMIT shapeSnapped(name);
    return true;
}

namespace {
int dashOf(const QString &tool)
{
    return tool == QLatin1String("dashed") ? 1 : tool == QLatin1String("dotted") ? 2 : 0;
}

bool measures(const QString &tool)
{
    return tool == QLatin1String("measure");
}

int sidesOf(const QString &tool)
{
    return tool == QLatin1String("triangle") ? 3 : tool == QLatin1String("pentagon") ? 5 : tool == QLatin1String("hexagon") ? 6 : 0;
}

// how tall a regular polygon's box is for its width, one corner up
qreal aspectOf(int sides)
{
    qreal l = 0, r = 0, t = 0, b = 0;
    for (int i = 0; i < sides; ++i) {
        const qreal at = -M_PI / 2 + 2 * M_PI * i / sides;
        l = std::min(l, std::cos(at));
        r = std::max(r, std::cos(at));
        t = std::min(t, std::sin(at));
        b = std::max(b, std::sin(at));
    }
    return (b - t) / (r - l);
}

// a regular polygon, one corner up, stretched to fill the box
QPolygonF polygonIn(const QRectF &box, int sides)
{
    QPolygonF unit;
    for (int i = 0; i < sides; ++i) {
        const qreal t = -M_PI / 2 + 2 * M_PI * i / sides;
        unit << QPointF(std::cos(t), std::sin(t));
    }
    const QRectF from = unit.boundingRect();
    QPolygonF out;
    for (const QPointF &u : unit)
        out << QPointF(box.left() + (u.x() - from.left()) / from.width() * box.width(), box.top() + (u.y() - from.top()) / from.height() * box.height());
    return out;
}
} // namespace

Retouch::Kind Retouch::kindOf(const QString &tool)
{
    static const char *const names[] = {"pen", "line", "arrow", "rect", "ellipse", "highlight", "blur", "text", "marker", "crop", "select", "pixelate", "spotlight", "picker", "eraser", "textbox", "zoom", "pixeleraser"};
    for (int i = 0; i < int(std::size(names)); ++i)
        if (tool == QLatin1String(names[i]))
            return Kind(i);
    // a line with another stroke, a rect with other corners
    if (dashOf(tool) > 0 || measures(tool))
        return Line;
    if (sidesOf(tool) > 0)
        return Rect;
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
    // a new picture is shown whole (rebuild() does it only for a new size)
    m_zoom = 1;
    rebuild();
    Q_EMIT viewChanged();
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
    m_hold.stop();
    m_drawing = m_moving = m_picking = m_erasing = m_panning = false;
    m_resizing = NoHandle;
    select(-1);
    m_tool = tool;
    const Kind kind = kindOf(tool);
    setAcceptedMouseButtons(kind == None ? Qt::NoButton : Qt::LeftButton);
    m_cursor = -1;
    if (kind == None)
        unsetCursor();
    else
        setCursor(QCursor(kind == Text ? Qt::IBeamCursor : kind == Select ? Qt::ArrowCursor : kind == Picker ? Qt::BlankCursor : Qt::CrossCursor));
    Q_EMIT toolChanged();
    update();
}

void Retouch::setColour(const QColor &colour)
{
    if (colour == m_colour)
        return;
    m_colour = colour;
    // the mark picked up takes it
    tint();
    Q_EMIT colourChanged();
}

void Retouch::setTinting(bool tinting)
{
    if (tinting == m_tinting)
        return;
    m_tinting = tinting;
    // a turn begun or ended: the next colour is a change of its own
    m_tinted = -1;
    Q_EMIT tintingChanged();
}

void Retouch::tint()
{
    // A text being typed keeps the colour it was begun in: with a text tool
    // in hand a colour is for the next one. With the select tool (a text
    // double-clicked) it is the text in hand that is meant.
    if (m_typing) {
        if (kindOf(m_tool) == Select && m_live.colour != m_colour) {
            m_live.colour = m_colour;
            update();
        }
        return;
    }
    // (not one with no colour to it: that would be a change to undo
    // with nothing to see)
    if (m_selected < 0 || m_marks[m_selected].colour == m_colour)
        return;
    const Kind kind = m_marks[m_selected].kind;
    if (kind == Blur || kind == Pixelate || kind == Spotlight || kind == Crop)
        return;
    // (a turn of the colour wheel is many colours, one after the other:
    // one change to undo, not hundreds)
    if (!m_tinting || m_tinted != m_selected)
        checkpoint();
    m_tinted = m_tinting ? m_selected : -1;
    m_marks[m_selected].colour = m_colour;
    rebuild();
    bump();
}

void Retouch::weigh()
{
    if (m_selected < 0)
        return;
    const Mark &m = m_marks.at(m_selected);
    // (a highlight and the covers are blocks: no line to weigh)
    if (m.kind == Highlight || m.kind == Blur || m.kind == Pixelate || m.kind == Spotlight || m.kind == Crop)
        return;
    const qreal width = m.kind == Text || m.kind == Box ? textHeight() : m.kind == Marker ? textHeight() * 0.72 : lineWidth();
    if (qFuzzyCompare(m.width, width))
        return;
    checkpoint();
    m_marks[m_selected].width = width;
    grow(m_marks[m_selected], NoHandle);
    rebuild();
    bump();
}

void Retouch::refill()
{
    if (typingBox()) {
        m_live.fill = m_fill;
        update();
        return;
    }
    if (m_selected < 0)
        return;
    const Mark &m = m_marks.at(m_selected);
    if ((m.kind != Rect && m.kind != Ellipse && m.kind != Box) || m.fill == m_fill)
        return;
    checkpoint();
    m_marks[m_selected].fill = m_fill;
    rebuild();
    bump();
}

int Retouch::markFill() const
{
    if (typingBox())
        return m_live.fill ? 1 : 0;
    if (m_selected < 0)
        return -1;
    const Mark &m = m_marks.at(m_selected);
    if (m.kind != Rect && m.kind != Ellipse && m.kind != Box)
        return -1;
    return m.fill ? 1 : 0;
}

void Retouch::setWeight(int weight)
{
    weight = std::clamp(weight, 1, 3);
    if (weight == m_weight)
        return;
    m_weight = weight;
    if (m_typing) {
        m_live.width = textHeight();
        fitLive();
        update();
    }
    weigh();
    Q_EMIT weightChanged();
}

void Retouch::setFill(bool fill)
{
    if (fill == m_fill)
        return;
    m_fill = fill;
    refill();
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
    const QRectF v = view();
    return QPointF(v.x() + x * v.width() / width(), v.y() + y * v.height() / height());
}

QRectF Retouch::view() const
{
    if (m_crop.isEmpty())
        return {};
    const QRectF all(m_crop);
    const qreal w = all.width() / m_zoom, h = all.height() / m_zoom;
    // (max of min, not std::clamp: at zoom 1 the two ends meet and
    // rounding can cross them)
    const qreal cx = std::max(all.left() + w / 2, std::min(all.right() - w / 2, m_centre.x()));
    const qreal cy = std::max(all.top() + h / 2, std::min(all.bottom() - h / 2, m_centre.y()));
    return QRectF(cx - w / 2, cy - h / 2, w, h);
}

qreal Retouch::actualZoom() const
{
    const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1;
    if (m_crop.isEmpty() || width() <= 0)
        return 1;
    return m_crop.width() / (width() * dpr);
}

void Retouch::zoomAt(qreal zoom, qreal x, qreal y)
{
    if (m_crop.isEmpty() || width() <= 0 || height() <= 0)
        return;
    const QPointF at = toImage(x, y);
    m_zoom = std::clamp(zoom, 1.0, maxZoom());
    const qreal w = m_crop.width() / m_zoom, h = m_crop.height() / m_zoom;
    m_centre = QPointF(at.x() - x / width() * w + w / 2, at.y() - y / height() * h + h / 2);
    // held inside the picture now, so a pan back starts from where it shows
    m_centre = view().center();
    Q_EMIT viewChanged();
    update();
}

void Retouch::panBy(qreal dx, qreal dy)
{
    if (m_crop.isEmpty() || width() <= 0 || height() <= 0 || m_zoom <= 1)
        return;
    const QRectF v = view();
    m_centre = v.center() - QPointF(dx * v.width() / width(), dy * v.height() / height());
    m_centre = view().center();
    Q_EMIT viewChanged();
    update();
}

void Retouch::reframe(const QRect &before)
{
    if (m_crop == before)
        return;
    m_zoom = 1;
    m_centre = QRectF(m_crop).center();
    if (m_crop.size() != before.size())
        Q_EMIT imageSizeChanged();
    Q_EMIT viewChanged();
}

void Retouch::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickPaintedItem::geometryChange(now, before);
    if (now.size() != before.size()) {
        // (the zoom is the same, but 1:1 and the most are not)
        m_zoom = std::min(m_zoom, maxZoom());
        Q_EMIT viewChanged();
    }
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

qreal Retouch::rubWidth() const
{
    static const qreal widths[] = {8, 18, 36};
    return widths[m_weight - 1] * m_density;
}

qreal Retouch::rubSize() const
{
    const QRectF v = view();
    return v.width() > 0 ? rubWidth() * width() / v.width() : 0;
}

void Retouch::pointAt(qreal x, qreal y)
{
    if (m_pointer == QPointF(x, y))
        return;
    m_pointer = QPointF(x, y);
    Q_EMIT pointerMoved();
}

int Retouch::nextNumber() const
{
    int n = 0;
    for (const Mark &m : m_marks)
        if (m.kind == Marker)
            n = std::max(n, m.number);
    return n + 1;
}

QString Retouch::lengthOf(const Mark &m)
{
    return QString::number(qRound(QLineF(m.points.first(), m.points.last()).length())) + QStringLiteral(" px");
}

qreal Retouch::lengthHeight(const Mark &m) const
{
    // (about a text's, for each of the three weights)
    return 9 * m_density + m.width * 2.7;
}

QRectF Retouch::lengthBox(const Mark &m) const
{
    QFont font(m_fontFamily);
    font.setPixelSize(std::max(6, qRound(lengthHeight(m))));
    font.setWeight(QFont::DemiBold);
    const QFontMetricsF fm(font);
    const qreal w = fm.horizontalAdvance(lengthOf(m)) + fm.height() * 0.6, h = fm.height() * 1.1;
    const QPointF a = m.points.first(), b = m.points.last();
    const QLineF line(a, b);
    const qreal len = line.length();
    QPointF mid = (a + b) / 2;
    // the way along the line, and how much of it the figure would take
    const QPointF way = len > 0 ? (b - a) / len : QPointF(1, 0);
    const qreal along = std::min(std::abs(way.x()) > 1e-6 ? w / std::abs(way.x()) : 1e9, std::abs(way.y()) > 1e-6 ? h / std::abs(way.y()) : 1e9);
    if (len < along + 4 * stopOf(m)) {
        // too short to hold it: beside it, above or to the right
        QPointF off(way.y(), -way.x());
        if (off.y() > 1e-6 || (std::abs(off.y()) <= 1e-6 && off.x() < 0))
            off = -off;
        const qreal clear = stopOf(m) + 3 * m_density + (std::abs(off.x()) * w + std::abs(off.y()) * h) / 2;
        // (the other side, where this one has no room)
        const QRectF there(mid + off * clear - QPointF(w, h) / 2, QSizeF(w, h));
        mid += m.keep.isEmpty() || m.keep.contains(there) ? off * clear : -off * clear;
    }
    QRectF box(mid - QPointF(w, h) / 2, QSizeF(w, h));
    if (!m.keep.isEmpty()) {
        box.moveLeft(std::max(m.keep.left(), std::min(box.left(), m.keep.right() - w)));
        box.moveTop(std::max(m.keep.top(), std::min(box.top(), m.keep.bottom() - h)));
    }
    return box;
}

QString Retouch::measured() const
{
    if (m_live.measure && m_live.points.size() > 1)
        return lengthOf(m_live);
    if (m_selected >= 0 && m_selected < m_marks.size() && m_marks[m_selected].measure)
        return lengthOf(m_marks[m_selected]);
    for (auto m = m_marks.crbegin(); m != m_marks.crend(); ++m)
        if (m->measure)
            return lengthOf(*m);
    return {};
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
        if (m.sharp) {
            pen.setJoinStyle(Qt::MiterJoin);
            pen.setMiterLimit(4);
            p.setPen(pen);
            p.drawPolygon(QPolygonF(m.points.mid(0, m.points.size() - 1)));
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
        if (m.measure) {
            // flat ends, so that it is as long as it says; a stop across
            // each, and the figure on a plate of its colour
            pen.setCapStyle(Qt::FlatCap);
            p.setPen(pen);
            const QLineF line(a, b);
            p.drawLine(line);
            if (line.length() > 0) {
                const QPointF across = QPointF(-(b - a).y(), (b - a).x()) / line.length() * stopOf(m);
                p.drawLine(a - across, a + across);
                p.drawLine(b - across, b + across);
            }
            const QRectF box = lengthBox(m);
            QFont font(m_fontFamily);
            font.setPixelSize(std::max(6, qRound(lengthHeight(m))));
            font.setWeight(QFont::DemiBold);
            p.setPen(Qt::NoPen);
            p.setBrush(m.colour);
            p.drawRect(box);
            p.setFont(font);
            p.setPen(inkOn(m.colour));
            p.drawText(box, Qt::AlignCenter, lengthOf(m));
            break;
        }
        if (m.dash == 1) {
            pen.setCapStyle(Qt::FlatCap);
            pen.setDashPattern({3, 2.2});
        } else if (m.dash == 2) {
            // round dots: no length to a dash, its caps the dot
            pen.setDashPattern({0.01, 2.2});
        }
        p.setPen(pen);
        p.drawLine(a, b);
        break;
    case Arrow: {
        // a bent one's head lies along the curve's own end
        const bool bent = m.points.size() == 3;
        const QPainterPath bow = bent ? bowOf(a, m.points[1], b) : QPainterPath();
        const QLineF shaft(bent ? m.points[1] * 2 - (a + b) / 2 : a, b);
        const qreal head = std::min(shaft.length(), m.width * 4.2 + 6);
        if (shaft.length() < 1)
            break;
        if (bent) {
            // (the head covers the shaft's round end, the line being thin
            // beside it)
            p.drawPath(bow);
            QLineF left(b, shaft.p1()), right(b, shaft.p1());
            left.setLength(head);
            right.setLength(head);
            left.setAngle(left.angle() + 24);
            right.setAngle(right.angle() - 24);
            p.setPen(QPen(m.colour, 1, Qt::SolidLine, Qt::RoundCap, Qt::MiterJoin));
            p.setBrush(m.colour);
            p.drawPolygon(QPolygonF({b, left.p2(), right.p2()}));
            break;
        }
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
        if (m.kind == Rect && m.sides > 0)
            p.drawPolygon(polygonIn(box, m.sides));
        else if (m.kind == Rect)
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
    case Box:
        TextBox::draw(p, {m.text, m_fontFamily, m.width}, QRectF(a, b).normalized(), m.colour, m.fill, live && m_typing ? m_caret : -1, live && m_typing ? m_anchor : -1);
        break;
    // (a spotlight is not drawn over the picture: see apply())
    case Spotlight:
    case Crop:
    case Select:
    case Picker:
    case Eraser:
    case Zoom:
    case Rubber:
    case None:
        break;
    }
}

QRect Retouch::reachOf(const Mark &m) const
{
    QRectF all = boundsOf(m);
    if (m.kind == Arrow && m.points.size() == 3)
        all |= bowOf(m.points[0], m.points[1], m.points[2]).boundingRect();
    // round ends, sharp corners, a text's dark edge and its tails
    const qreal room = m.width * 2 + 4;
    return all.adjusted(-room, -room, room, room).toAlignedRect() & m_base.rect();
}

QImage Retouch::layerOf(const Mark &m, const QImage &under, const QRect &box) const
{
    if (box.isEmpty())
        return {};
    QImage layer(box.size(), QImage::Format_ARGB32_Premultiplied);
    layer.fill(Qt::transparent);
    QPainter p(&layer);
    p.setRenderHint(QPainter::Antialiasing);
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    p.translate(-box.topLeft());
    draw(p, m, under, false);
    p.setCompositionMode(QPainter::CompositionMode_DestinationOut);
    p.setBrush(Qt::NoBrush);
    for (const Rub &r : m.rubs) {
        p.setPen(QPen(Qt::black, r.width, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        if (r.points.size() == 1)
            p.drawPoint(r.points.first());
        else
            p.drawPolyline(QPolygonF(r.points));
    }
    return layer;
}

bool Retouch::rubbedAt(const Mark &m, const QPointF &at)
{
    for (const Rub &r : m.rubs)
        for (qsizetype i = 0; i < r.points.size(); ++i)
            if (distanceTo(at, r.points[std::max<qsizetype>(0, i - 1)], r.points[i]) <= r.width / 2)
                return true;
    return false;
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
    if (m.measure) {
        const qreal stop = stopOf(m);
        return coreOf(m).adjusted(-stop, -stop, stop, stop) | lengthBox(m);
    }
    // a line's own thickness (and an arrow's head) round its points
    const bool flat = m.kind == Highlight || m.kind == Blur || m.kind == Pixelate || m.kind == Spotlight || m.kind == Box || ((m.kind == Rect || m.kind == Ellipse) && m.fill);
    const qreal half = flat ? 0 : m.kind == Arrow ? m.width * 2 + 3 : m.sharp ? m.width * 1.7 : m.width / 2;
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
    // (through a hole in it, what is under it is reached)
    if (rubbedAt(m, at))
        return false;
    const qreal reach = room + m.width / 2;
    switch (m.kind) {
    case Pen:
    case Line:
    case Arrow: {
        const qreal near = reach + (m.kind == Arrow ? m.width : 0);
        if (m.measure && lengthBox(m).contains(at))
            return true;
        if (m.kind == Arrow && m.points.size() == 3) {
            const QPainterPath bow = bowOf(m.points[0], m.points[1], m.points[2]);
            QPointF last = m.points[0];
            for (int i = 1; i <= 16; ++i) {
                const QPointF next = bow.pointAtPercent(i / 16.0);
                if (distanceTo(at, last, next) <= near)
                    return true;
                last = next;
            }
            return false;
        }
        for (qsizetype i = 1; i < m.points.size(); ++i)
            if (distanceTo(at, m.points[i - 1], m.points[i]) <= near)
                return true;
        return m.points.size() == 1;
    }
    case Rect:
    case Spotlight: {
        if (m.kind == Rect && m.fill)
            return true;
        if (m.kind == Rect && m.sides > 0) {
            const QPolygonF shape = polygonIn(QRectF(m.points.first(), m.points.last()).normalized(), m.sides);
            for (qsizetype i = 0; i < shape.size(); ++i)
                if (distanceTo(at, shape[i], shape[(i + 1) % shape.size()]) <= reach + 3 * m_density)
                    return true;
            return false;
        }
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
    const QRectF v = view();
    return QPointF((p.x() - v.x()) * width() / v.width(), (p.y() - v.y()) * height() / v.height());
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
    return m_selected < 0 || m_selected >= m_marks.size() ? NoHandle : handleOn(m_marks[m_selected], x, y);
}

int Retouch::handleOn(const Mark &m, qreal x, qreal y) const
{
    const QList<Grip> grips = gripsOf(m);
    for (const Grip &g : grips)
        if (std::abs(g.at.x() - x) <= 9 && std::abs(g.at.y() - y) <= 9)
            return g.handle;
    return NoHandle;
}

void Retouch::grow(Mark &m, int handle) const
{
    if (m.kind != Box || m.points.size() < 2)
        return;
    QRectF box = QRectF(m.points.first(), m.points.last()).normalized();
    const qreal wide = TextBox::leastWidth(m.width);
    if (box.width() < wide)
        handle & Left ? box.setLeft(box.right() - wide) : box.setRight(box.left() + wide);
    const qreal tall = TextBox::heightFor({m.text, m_fontFamily, m.width}, box.width());
    if (box.height() < tall) {
        handle & Top ? box.setTop(box.bottom() - tall) : box.setBottom(box.top() + tall);
        // (kept in the picture while there is room on its other side: a
        // line past the edge is neither seen nor saved)
        const QRectF keep(m_crop);
        if (box.bottom() > keep.bottom())
            box.translate(0, -std::min(box.bottom() - keep.bottom(), std::max<qreal>(0, box.top() - keep.top())));
        else if (box.top() < keep.top())
            box.translate(0, std::min(keep.top() - box.top(), keep.bottom() - box.bottom()));
    }
    m.points = {box.topLeft(), box.bottomRight()};
}

void Retouch::fitLive()
{
    if (m_live.kind != Box)
        return;
    m_live.points = {m_boxDrawn.topLeft(), m_boxDrawn.bottomRight()};
    grow(m_live, NoHandle);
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
        QPointF &end = first ? m.points.first() : m.points.last();
        const QPointF was = end;
        end = constrain ? snapped(other, at) : from.measure ? QPointF(at.toPoint()) : at;
        // a bent arrow keeps its bend: the middle goes half as far
        if (m.points.size() == 3)
            m.points[1] += (end - was) / 2;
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
    for (Rub &r : m.rubs) {
        for (QPointF &p : r.points)
            p = QPointF(to.left() + (p.x() - box.left()) * sx, to.top() + (p.y() - box.top()) * sy);
        r.width *= std::sqrt(sx * sy);
    }
    if (sized)
        m.width = from.width * sx;
    // (a text box's letters keep their size: they wrap anew, and it is
    // never too small for them)
    grow(m, handle);
    return m;
}

QColor Retouch::colourAt(const QPointF &at) const
{
    const QPoint px(qFloor(at.x()), qFloor(at.y()));
    if (!m_crop.contains(px) || !m_flat.rect().contains(px))
        return {};
    QColor c = m_flat.pixelColor(px);
    c.setAlpha(255);
    return c;
}

QImage Retouch::patchUnder(int reach) const
{
    if (m_flat.isNull() || m_crop.isEmpty())
        return {};
    const QPointF at = toImage(m_pointer.x(), m_pointer.y());
    const QRect want(qFloor(at.x()) - reach, qFloor(at.y()) - reach, reach * 2 + 1, reach * 2 + 1);
    QImage patch(want.size(), QImage::Format_ARGB32_Premultiplied);
    patch.fill(QColor(10, 10, 10));
    const QRect there = want & m_crop;
    if (!there.isEmpty()) {
        QPainter p(&patch);
        p.drawImage(there.topLeft() - want.topLeft(), m_flat, there);
    }
    return patch;
}

void Retouch::pickAt(const QPointF &at)
{
    if (const QColor c = colourAt(at); c.isValid())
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

void Retouch::eraseAt(const QPointF &at)
{
    // as much room as the select tool gives, and the eraser's own width
    const qreal room = 5 * m_density + lineWidth();
    for (int i = int(m_marks.size()) - 1; i >= 0; --i) {
        if (m_marks[i].kind == Crop || !hits(m_marks[i], at, room))
            continue;
        // the whole drag goes back with one undo
        if (!m_erased)
            checkpoint();
        m_erased = true;
        m_marks.removeAt(i);
        rebuild();
        update();
        return;
    }
}

void Retouch::rubAt(const QPointF &at)
{
    QList<QPointF> &pts = m_rub.points;
    if (!pts.isEmpty() && QLineF(pts.last(), at).length() < 0.75)
        return;
    pts.append(at);
    const qreal room = m_rub.width / 2 + 1;
    const QRect path = QPolygonF(pts).boundingRect().adjusted(-room, -room, room, room).toAlignedRect();
    // the stroke so far through every mark it can have met (which of them
    // it really took something from is told as it ends)
    QList<Mark> marks = m_rubFrom;
    bool met = false;
    for (Mark &m : marks) {
        if (m.kind == Crop || m.kind == Spotlight || !reachOf(m).intersects(path))
            continue;
        m.rubs.append(m_rub);
        met = true;
    }
    if (!met)
        return;
    m_marks = marks;
    rebuild();
}

void Retouch::endRub()
{
    if (!m_rubbing)
        return;
    m_rubbing = false;
    // whether anything of it can be seen (the faint edge a stroke along
    // its side leaves is nothing)
    const auto blank = [](const QImage &layer) {
        for (int y = 0; y < layer.height(); ++y) {
            const QRgb *line = reinterpret_cast<const QRgb *>(layer.constScanLine(y));
            for (int x = 0; x < layer.width(); ++x)
                if (qAlpha(line[x]) > 24)
                    return false;
        }
        return true;
    };
    bool cut = false;
    QList<Mark> marks;
    for (qsizetype i = 0; i < m_marks.size(); ++i) {
        const Mark &now = m_marks.at(i), &was = m_rubFrom.at(i);
        if (now.rubs.size() == was.rubs.size()) {
            marks.append(was);
            continue;
        }
        const QRect box = reachOf(was);
        const QImage left = layerOf(now, m_base, box);
        // (inside an outline, between letters: a hole there would only
        // show once the mark is filled or typed on)
        if (left == layerOf(was, m_base, box)) {
            marks.append(was);
            continue;
        }
        cut = true;
        if (!blank(left))
            marks.append(now);
    }
    if (cut) {
        m_marks = m_rubFrom;
        checkpoint();
    }
    m_marks = marks;
    m_rubFrom.clear();
    m_rub = {};
    rebuild();
    if (cut)
        bump();
}

Retouch::Mark Retouch::s_held;
bool Retouch::s_holding = false;

int Retouch::markAt(const QPointF &at) const
{
    const qreal room = 5 * m_density;
    for (int i = int(m_marks.size()) - 1; i >= 0; --i)
        if (hits(m_marks[i], at, room))
            return i;
    if (m_selected >= 0 && m_selected < m_marks.size() && boundsOf(m_marks[m_selected]).adjusted(-room, -room, room, room).contains(at))
        return m_selected;
    return -1;
}

bool Retouch::pickUp(qreal x, qreal y)
{
    if (m_flat.isNull())
        return false;
    commit();
    const int hit = markAt(toImage(x, y));
    select(hit);
    return hit >= 0;
}

Retouch::Mark Retouch::shifted(Mark m, const QPointF &by)
{
    for (QPointF &p : m.points)
        p += by;
    for (Rub &r : m.rubs)
        for (QPointF &p : r.points)
            p += by;
    return m;
}

// a new mark on, picked up, as one change
void Retouch::place(const Mark &m)
{
    Mark it = m;
    if (it.kind == Marker)
        it.number = nextNumber();
    add(it);
    select(int(m_marks.size()) - 1);
}

void Retouch::duplicate()
{
    if (m_selected < 0 || m_selected >= m_marks.size() || m_marks[m_selected].kind == Crop)
        return;
    const qreal step = 16 * m_density;
    place(shifted(m_marks[m_selected], QPointF(step, step)));
}

bool Retouch::copyMark()
{
    if (m_selected < 0 || m_selected >= m_marks.size() || m_marks[m_selected].kind == Crop)
        return false;
    s_held = m_marks[m_selected];
    s_holding = true;
    return true;
}

bool Retouch::paste(qreal x, qreal y)
{
    if (!s_holding || m_flat.isNull() || m_crop.isEmpty())
        return false;
    commit();
    QPointF by(16 * m_density, 16 * m_density);
    if (x >= 0 && y >= 0)
        by = toImage(x, y) - boundsOf(s_held).center();
    Mark m = shifted(s_held, by);
    m.keep = QRectF(m_crop);
    // (held from a bigger shot, it could land off this one: kept on it)
    const QRectF b = boundsOf(m), keep(m_crop);
    QPointF in;
    if (b.right() > keep.right())
        in.rx() = keep.right() - b.right();
    if (b.left() + in.x() < keep.left())
        in.rx() = keep.left() - b.left();
    if (b.bottom() > keep.bottom())
        in.ry() = keep.bottom() - b.bottom();
    if (b.top() + in.y() < keep.top())
        in.ry() = keep.top() - b.top();
    place(shifted(m, in));
    return true;
}

bool Retouch::shapeOf(Mark &shape, bool aloud)
{
    if (m_selected < 0 || m_selected >= m_marks.size())
        return false;
    const Mark &m = m_marks[m_selected];
    if (m.kind != Pen || m.sharp || m.points.size() < 6)
        return false;
    // the recogniser works on the stroke in hand: lend it this one
    const Mark live = m_live;
    const bool snapped = m_snapped;
    m_live = m;
    m_snapped = false;
    const bool ok = recognise(aloud);
    shape = m_live;
    m_live = live;
    m_snapped = snapped;
    return ok;
}

bool Retouch::canStraighten()
{
    Mark shape;
    return shapeOf(shape, false);
}

bool Retouch::straighten()
{
    Mark shape;
    if (!shapeOf(shape, true))
        return false;
    const int at = m_selected;
    checkpoint();
    m_marks[at] = shape;
    rebuild();
    bump();
    return true;
}

void Retouch::checkpoint(int picked)
{
    m_past.append({m_marks, picked});
    m_future.clear();
    m_tinted = -1;
}

void Retouch::remove()
{
    if (m_selected < 0)
        return;
    checkpoint(m_selected);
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
    const auto onto = [&](QImage &picture) {
        // (one with holes in it is drawn by itself first, so that what
        // shows through them is the picture as it was)
        const QRect box = m.rubs.isEmpty() ? QRect() : reachOf(m);
        const QImage layer = layerOf(m, picture, box);
        QPainter p(&picture);
        p.setRenderHint(QPainter::Antialiasing);
        p.setRenderHint(QPainter::SmoothPixmapTransform);
        if (m.rubs.isEmpty())
            draw(p, m, picture, false);
        else if (!layer.isNull())
            p.drawImage(box.topLeft(), layer);
    };
    onto(m_flat);
    // (and on the undimmed one, for a later spotlight to show)
    if (!m_lit.isNull())
        onto(m_lit);
}

void Retouch::rebuild()
{
    const QRect before = m_crop;
    m_flat = m_base;
    ++m_flatRevision;
    m_lit = {};
    m_crop = m_base.rect();
    for (const Mark &m : std::as_const(m_marks))
        apply(m);
    reframe(before);
    update();
}

void Retouch::add(const Mark &m)
{
    const QRect before = m_crop;
    checkpoint();
    m_marks.append(m);
    apply(m);
    reframe(before);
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
    m_anchor = -1;
    m_marking = false;
    m_typedPast.clear();
    m_typedFuture.clear();
    Q_EMIT typingChanged();
}

QString Retouch::typedSelection() const
{
    return picked() ? m_live.text.mid(std::min(m_caret, m_anchor), std::abs(m_caret - m_anchor)) : QString();
}

void Retouch::keepTyped()
{
    m_typedPast.append({m_live.text, m_caret});
    m_typedFuture.clear();
}

void Retouch::replaceSelection(const QString &text)
{
    if (picked()) {
        keepTyped();
        const int from = std::min(m_caret, m_anchor);
        m_live.text.remove(from, std::abs(m_caret - m_anchor));
        m_caret = from;
    }
    m_anchor = -1;
    m_live.text.insert(m_caret, text);
    m_caret += int(text.size());
}

bool Retouch::retype(QList<QPair<QString, int>> &from, QList<QPair<QString, int>> &to)
{
    if (!m_typing || from.isEmpty())
        return false;
    to.append({m_live.text, m_caret});
    const QPair<QString, int> back = from.takeLast();
    m_live.text = back.first;
    m_caret = back.second;
    m_anchor = -1;
    fitLive();
    update();
    return true;
}

void Retouch::caretTo(const QPointF &at)
{
    m_caret = TextBox::placeAt({m_live.text, m_fontFamily, m_live.width}, coreOf(m_live), at);
}

void Retouch::undo()
{
    endRub();
    if (retype(m_typedPast, m_typedFuture))
        return;
    if (m_typing) {
        // The text is kept first, as a change like any other, and that
        // taken back: redo has it still. With nothing typed there is no
        // change, and only the typing ends. (A text opened again has its
        // change on the list already.)
        const qsizetype before = m_past.size() - (m_reopened >= 0 ? 1 : 0);
        commit();
        if (m_past.size() <= before)
            return;
    }
    if (m_past.isEmpty())
        return;
    m_drawing = m_moving = false;
    m_resizing = NoHandle;
    const Step back = m_past.takeLast();
    m_future.append({m_marks, back.picked});
    m_marks = back.marks;
    keepSelection(m_future.last().marks);
    if (back.picked >= 0 && kindOf(m_tool) == Select)
        select(back.picked);
    rebuild();
    bump();
}

void Retouch::redo()
{
    endRub();
    if (retype(m_typedFuture, m_typedPast))
        return;
    if (m_typing) {
        // (keeping the text is a change of its own: nothing left to redo)
        commit();
        return;
    }
    if (m_future.isEmpty())
        return;
    m_drawing = m_moving = false;
    m_resizing = NoHandle;
    const Step on = m_future.takeLast();
    m_past.append({m_marks, on.picked});
    m_marks = on.marks;
    keepSelection(m_past.last().marks);
    rebuild();
    bump();
}

void Retouch::keepSelection(const QList<Mark> &before)
{
    // One change for undo is to one mark (moved, resized, restyled,
    // retyped) or to how many there are (one drawn, some erased, all
    // cleared): with as many as before, the mark picked up is where it
    // was and stays picked up.
    m_tinted = -1;
    const int i = m_selected;
    if (i < 0 || before.size() != m_marks.size() || i >= m_marks.size() || before[i].kind != m_marks[i].kind)
        select(-1);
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

bool Retouch::type(int key, const QString &text, int held)
{
    if (!m_typing)
        return false;
    const auto modifiers = Qt::KeyboardModifiers::fromInt(held);
    const QString was = m_live.text;
    if (key == Qt::Key_Escape) {
        cancel();
    } else if (key == Qt::Key_Return || key == Qt::Key_Enter) {
        if (modifiers & Qt::ShiftModifier)
            replaceSelection(QStringLiteral("\n"));
        else
            commit();
    } else if (picked() && (key == Qt::Key_Backspace || key == Qt::Key_Delete)) {
        replaceSelection({});
    } else if (key == Qt::Key_Backspace) {
        const int from = TextBox::hop({m_live.text, m_fontFamily, m_live.width}, m_caret, -1);
        m_live.text.remove(from, m_caret - from);
        m_caret = from;
        m_anchor = -1;
    } else if (typingBox() && modifiers.testFlag(Qt::ControlModifier) && clip(key)) {
        // (done)
    } else if (typingBox() && moveCaret(key, modifiers.testFlag(Qt::ShiftModifier))) {
        // (done)
    } else if (!(modifiers & (Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier)) && !text.isEmpty() && text.at(0).isPrint()) {
        replaceSelection(text);
    } else {
        // a key that isn't text (an arrow, a shortcut with Ctrl): not
        // taken, but not let through to the tool keys either
        return !(modifiers & Qt::ControlModifier);
    }
    if (m_typing) {
        // (typed on after an undo: what that took back is gone)
        if (m_live.text != was)
            m_typedFuture.clear();
        fitLive();
    }
    update();
    return true;
}

bool Retouch::clip(int key)
{
    switch (key) {
    case Qt::Key_A:
        m_anchor = 0;
        m_caret = int(m_live.text.size());
        return true;
    case Qt::Key_C:
    case Qt::Key_X:
        // (with nothing selected Ctrl+C is the shot's, as everywhere else
        // in the darkroom)
        if (!picked())
            return key == Qt::Key_X;
        QGuiApplication::clipboard()->setText(typedSelection());
        if (key == Qt::Key_X)
            replaceSelection({});
        return true;
    case Qt::Key_V: {
        // what is drawn in the box: lines, and in them nothing but signs
        // (a tab is a space). No more than a picture has room for: every
        // key lays all of it out again
        QString text = QGuiApplication::clipboard()->text().left(10000);
        text.replace(QLatin1String("\r\n"), QLatin1String("\n"));
        text.replace(QLatin1Char('\r'), QLatin1Char('\n'));
        text.replace(QLatin1Char('\t'), QLatin1Char(' '));
        text.removeIf([](QChar c) { return c != QLatin1Char('\n') && c.category() == QChar::Other_Control; });
        if (text.isEmpty())
            return true;
        // one paste is one undo, whether or not it took letters' place
        if (!picked())
            keepTyped();
        replaceSelection(text);
        return true;
    }
    default:
        return false;
    }
}

// the keys that go about in a text box; false if it is none of them. With
// Shift they select on the way
bool Retouch::moveCaret(int key, bool shift)
{
    const bool goes = key == Qt::Key_Left || key == Qt::Key_Right || key == Qt::Key_Up || key == Qt::Key_Down || key == Qt::Key_Home || key == Qt::Key_End;
    if (goes && shift) {
        if (m_anchor < 0)
            m_anchor = m_caret;
    } else if (goes && picked()) {
        // out of what was selected: an arrow to that end of it
        const int first = std::min(m_caret, m_anchor), last = std::max(m_caret, m_anchor);
        m_anchor = -1;
        if (key == Qt::Key_Left || key == Qt::Key_Right) {
            m_caret = key == Qt::Key_Left ? first : last;
            return true;
        }
    } else if (goes) {
        m_anchor = -1;
    }
    const TextBox::Look look{m_live.text, m_fontFamily, m_live.width};
    const QRectF box = coreOf(m_live);
    switch (key) {
    case Qt::Key_Left:
        m_caret = TextBox::hop(look, m_caret, -1);
        return true;
    case Qt::Key_Right:
        m_caret = TextBox::hop(look, m_caret, 1);
        return true;
    case Qt::Key_Up:
        m_caret = TextBox::step(look, box, m_caret, -1);
        return true;
    case Qt::Key_Down:
        m_caret = TextBox::step(look, box, m_caret, 1);
        return true;
    case Qt::Key_Home:
        m_caret = TextBox::step(look, box, m_caret, -2);
        return true;
    case Qt::Key_End:
        m_caret = TextBox::step(look, box, m_caret, 2);
        return true;
    case Qt::Key_Delete:
        m_live.text.remove(m_caret, TextBox::hop(look, m_caret, 1) - m_caret);
        m_anchor = -1;
        return true;
    default:
        return false;
    }
}

int Retouch::textAt(const QPointF &at) const
{
    const qreal room = 5 * m_density;
    for (int i = int(m_marks.size()) - 1; i >= 0; --i)
        if ((m_marks[i].kind == Text || m_marks[i].kind == Box) && hits(m_marks[i], at, room))
            return i;
    return -1;
}

bool Retouch::reopen(int index)
{
    if (index < 0 || index >= m_marks.size() || (m_marks[index].kind != Text && m_marks[index].kind != Box))
        return false;
    m_hold.stop();
    m_drawing = m_moving = m_moved = false;
    m_resizing = NoHandle;
    select(-1);
    // the marks as they were: what undo goes back to once it is kept
    checkpoint();
    m_reopened = index;
    m_reopenedFrom = m_marks[index];
    m_live = m_marks.takeAt(index);
    m_caret = int(m_live.text.size());
    m_boxDrawn = coreOf(m_live);
    rebuild();
    bump();
    setTyping(true);
    update();
    return true;
}

bool Retouch::edit(qreal x, qreal y)
{
    if (m_flat.isNull())
        return false;
    commit();
    const int index = x >= 0 && y >= 0 ? textAt(toImage(x, y)) : m_selected;
    return reopen(index);
}

void Retouch::commit()
{
    endRub();
    if (!m_typing)
        return;
    setTyping(false);
    m_live.text = m_live.text.trimmed();
    fitLive();
    if (m_reopened >= 0) {
        // back where it stood (emptied: gone), one change for undo,
        // or none if it came out as it went in
        const int at = std::min<int>(m_reopened, m_marks.size());
        const Mark &was = m_reopenedFrom;
        const bool same = m_live.text == was.text && m_live.colour == was.colour && m_live.width == was.width && m_live.fill == was.fill && m_live.points == was.points;
        // (the holes rubbed in it were in those letters, where they stood)
        if (m_live.text != was.text || m_live.width != was.width || m_live.points != was.points)
            m_live.rubs.clear();
        if (!m_live.text.isEmpty())
            m_marks.insert(at, m_live);
        if (same && !m_past.isEmpty())
            m_past.removeLast();
        m_reopened = -1;
        m_reopenedFrom = {};
        m_live = {};
        rebuild();
        bump();
        return;
    }
    if (!m_live.text.isEmpty())
        add(m_live);
    m_live = {};
    update();
}

void Retouch::cancel()
{
    endRub();
    m_hold.stop();
    m_drawing = false;
    if (m_reopened >= 0 && m_typing) {
        // a placed text put back as it was, and the change it would have
        // been forgotten
        m_marks.insert(std::min<int>(m_reopened, m_marks.size()), m_reopenedFrom);
        if (!m_past.isEmpty())
            m_past.removeLast();
        m_reopened = -1;
        m_reopenedFrom = {};
        m_live = {};
        setTyping(false);
        rebuild();
        bump();
        return;
    }
    m_live = {};
    setTyping(false);
    update();
}

bool Retouch::save(const QString &path, bool replace)
{
    commit();
    if (m_flat.isNull() || m_crop.isEmpty() || path.isEmpty())
        return false;
    const QFileInfo there(path);
    if (there.isDir() || (there.exists() && !replace))
        return false;
    if (!QDir().mkpath(there.absolutePath()))
        return false;
    // (beside it first, then renamed over it: a disk that fills up half way
    // leaves the file that was there as it was)
    QSaveFile out(there.absoluteFilePath());
    return out.open(QIODevice::WriteOnly) && m_flat.copy(m_crop).save(&out, "PNG") && out.commit();
}

void Retouch::press(qreal x, qreal y, bool constrain)
{
    pointAt(x, y);
    const Kind kind = kindOf(m_tool);
    if (kind == None || m_flat.isNull())
        return;
    const QPointF at = toImage(x, y);
    // the text box being typed in: its handles resize it, and a press in
    // it puts the caret there
    if (typingBox() && (kind == Text || kind == Box || kind == Select)) {
        if (const int handle = handleOn(m_live, x, y)) {
            m_resizing = handle;
            m_moved = false;
            m_grip = at;
            m_origin = m_live;
            m_originBox = coreOf(m_live);
            return;
        }
        if (coreOf(m_live).contains(at)) {
            // (Shift: what is selected goes on to there)
            const int from = !constrain ? -1 : m_anchor >= 0 ? m_anchor : m_caret;
            caretTo(at);
            m_anchor = from >= 0 ? from : m_caret;
            m_marking = true;
            update();
            return;
        }
    }
    commit();
    if (kind == Zoom) {
        m_panning = true;
        m_panned = false;
        m_panAt = QPointF(x, y);
        return;
    }
    if (kind == Picker) {
        m_picking = true;
        pickAt(at);
        return;
    }
    if (kind == Eraser) {
        select(-1);
        m_erasing = true;
        m_erased = false;
        eraseAt(at);
        return;
    }
    if (kind == Rubber) {
        select(-1);
        m_rubbing = true;
        m_rubFrom = m_marks;
        m_rub = {{}, rubWidth()};
        rubAt(at);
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
        // then the mark under the pointer
        const int hit = markAt(at);
        select(hit);
        m_moving = hit >= 0;
        return;
    }
    // either text tool on a placed text or text box: that one, to type on
    // (a box from where it was pressed)
    if ((kind == Text || kind == Box) && reopen(textAt(at))) {
        if (m_live.kind == Box) {
            caretTo(at);
            m_anchor = m_caret;
            m_marking = true;
        }
        return;
    }
    m_live = {};
    m_snapped = false;
    m_holdAt = at;
    m_live.kind = kind;
    m_live.colour = m_colour;
    m_live.fill = m_fill;
    m_live.sides = sidesOf(m_tool);
    m_live.dash = dashOf(m_tool);
    m_live.measure = measures(m_tool);
    m_live.keep = QRectF(m_crop);
    // (a length is told from one pixel's edge to another's)
    m_live.points = {m_live.measure ? QPointF(at.toPoint()) : at};
    if (kind == Text) {
        m_live.width = textHeight();
        m_caret = 0;
        setTyping(true);
    } else if (kind == Marker) {
        m_live.width = textHeight() * 0.72;
        m_live.number = nextNumber();
        m_drawing = true;
    } else {
        m_live.width = kind == Box ? textHeight() : lineWidth();
        m_live.points.append(m_live.points.first());
        m_drawing = true;
    }
    update();
}

void Retouch::drag(qreal x, qreal y, bool constrain)
{
    pointAt(x, y);
    if (m_rubbing) {
        rubAt(toImage(x, y));
        return;
    }
    if (m_panning) {
        // (a hand that clicks moves a little: a drag is more than that,
        // and then the picture goes all the way it was pulled)
        const QPointF by = QPointF(x, y) - m_panAt;
        if (!m_panned && std::hypot(by.x(), by.y()) < 5)
            return;
        if (!m_panned)
            setCursor(QCursor(Qt::ClosedHandCursor));
        m_panned = true;
        m_panAt = QPointF(x, y);
        panBy(by.x(), by.y());
        return;
    }
    if (m_picking) {
        pickAt(toImage(x, y));
        return;
    }
    if (m_erasing) {
        eraseAt(toImage(x, y));
        return;
    }
    if (m_marking && typingBox()) {
        const int was = m_caret;
        caretTo(toImage(x, y));
        if (m_caret != was)
            update();
        return;
    }
    if (m_resizing != NoHandle && typingBox()) {
        const QPointF at = toImage(x, y);
        m_live.points = resized(m_origin, m_originBox, m_resizing, at - m_grip, at, constrain).points;
        m_boxDrawn = coreOf(m_live);
        update();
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
        m_marks[m_selected] = shifted(m_marks[m_selected], by);
        rebuild();
        return;
    }
    if (!m_drawing)
        return;
    const QPointF at = toImage(x, y);
    const QPointF from = m_live.points.first();
    if (m_snapped) {
        // a stroke made a shape: a line's end still follows the pointer
        // (once it moves on from where it rested), the others are as
        // they were recognised
        if (m_live.kind == Line && QLineF(m_holdAt, at).length() > 4 * m_density) {
            m_holdAt = QPointF(-1e9, -1e9);
            m_live.points.last() = constrain ? snapped(from, at) : at;
            update();
        }
        return;
    }
    switch (m_live.kind) {
    case Pen:
        // (the second point was a copy of the first, to make it a line)
        if (QLineF(m_live.points.last(), at).length() >= 0.75)
            m_live.points.append(at);
        // held still at the end: the shape it was drawn as. A hand at
        // rest still trembles, so only a real move starts the wait again
        if (m_smart && (QLineF(m_holdAt, at).length() > 3 * m_density || !m_hold.isActive())) {
            m_holdAt = at;
            m_hold.start();
        }
        break;
    case Line:
    case Arrow:
        m_live.points.last() = constrain ? snapped(from, at) : m_live.measure ? QPointF(at.toPoint()) : at;
        break;
    case Rect:
    case Box:
    case Ellipse: {
        QRectF box = boxOf(from, at, constrain);
        if (constrain && m_live.kind == Rect && m_live.sides > 0) {
            // regular, not stretched to a square: the short side gives way
            const qreal aspect = aspectOf(m_live.sides);
            const qreal w = aspect > 1 ? box.width() / aspect : box.width();
            const qreal h = aspect > 1 ? box.height() : box.height() * aspect;
            box = QRectF(at.x() < from.x() ? box.right() - w : box.left(), at.y() < from.y() ? box.bottom() - h : box.top(), w, h);
        }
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
    if (m_rubbing) {
        drag(x, y, constrain);
        endRub();
        return;
    }
    if (m_panning) {
        drag(x, y, constrain);
        m_panning = false;
        if (m_panned)
            setCursor(QCursor(Qt::CrossCursor));
        else
            zoomAt(m_zoom * 1.5, x, y);
        return;
    }
    if (m_picking) {
        m_picking = false;
        Q_EMIT pickEnded();
        return;
    }
    if (m_erasing) {
        eraseAt(toImage(x, y));
        m_erasing = false;
        if (m_erased)
            bump();
        return;
    }
    if (m_marking) {
        drag(x, y, constrain);
        m_marking = false;
        if (m_anchor == m_caret)
            m_anchor = -1;
        return;
    }
    if (m_resizing != NoHandle) {
        drag(x, y, constrain);
        m_resizing = NoHandle;
        if (m_moved && !m_typing)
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
    m_hold.stop();
    m_drawing = false;
    m_snapped = false;
    if (m_live.kind == Box) {
        // drawn: now it is typed in. (A click is a box of one line, as
        // wide as there is room for)
        m_boxDrawn = coreOf(m_live);
        // (dragged out past the picture's edge, it ends at it)
        if (const QRectF seen = m_boxDrawn & QRectF(m_crop); !seen.isEmpty())
            m_boxDrawn = seen;
        if (std::max(m_boxDrawn.width(), m_boxDrawn.height()) < 4 * m_density)
            m_boxDrawn.setWidth(std::min(14 * m_live.width, m_crop.right() + 1 - m_boxDrawn.left()));
        m_caret = 0;
        fitLive();
        setTyping(true);
        update();
        return;
    }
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

// The left button only. An item with a pointer handler on it (the desk has
// them, for the mark menu and the pan) is sent every button, whatever it
// says it accepts: a right click would leave a dot of the pen, and a
// middle drag start a text.
void Retouch::mousePressEvent(QMouseEvent *event)
{
    if (event->button() != Qt::LeftButton) {
        event->ignore();
        return;
    }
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
    // (another button let go while the left one draws: not the stroke's end)
    if (event->button() != Qt::LeftButton) {
        event->ignore();
        return;
    }
    release(event->position().x(), event->position().y(), event->modifiers().testFlag(Qt::ShiftModifier));
    event->accept();
}

void Retouch::mouseDoubleClickEvent(QMouseEvent *event)
{
    if (event->button() != Qt::LeftButton) {
        event->ignore();
        return;
    }
    // in the text box being typed in, a word
    if (typingBox() && handleOn(m_live, event->position().x(), event->position().y()) == NoHandle) {
        const QPointF at = toImage(event->position().x(), event->position().y());
        if (coreOf(m_live).contains(at)) {
            caretTo(at);
            const auto [from, to] = TextBox::wordAt({m_live.text, m_fontFamily, m_live.width}, m_caret);
            m_anchor = from;
            m_caret = to;
            // (Qt sent this press as one too: letting go is not the end of
            // a drag from there)
            m_marking = false;
            update();
            event->accept();
            return;
        }
    }
    if (kindOf(m_tool) == Select && edit(event->position().x(), event->position().y())) {
        event->accept();
        return;
    }
    // otherwise a second press, as Qt would have sent without this
    mousePressEvent(event);
}

void Retouch::hoverEnterEvent(QHoverEvent *event)
{
    hoverMoveEvent(event);
}

// the select tool's pointer, and the text tools': what a press here would do
void Retouch::hoverMoveEvent(QHoverEvent *event)
{
    pointAt(event->position().x(), event->position().y());
    const Kind kind = kindOf(m_tool);
    if ((kind != Select && kind != Text && kind != Box) || m_flat.isNull())
        return;
    const QPointF pos = event->position();
    int shape = kind == Select ? Qt::ArrowCursor : kind == Text ? Qt::IBeamCursor : Qt::CrossCursor;
    const int handle = typingBox() ? handleOn(m_live, pos.x(), pos.y()) : kind == Select ? handleAt(pos.x(), pos.y()) : int(NoHandle);
    if (handle & (First | Last)) {
        shape = Qt::CrossCursor;
    } else if (handle) {
        shape = cursorOver(handle & Left, handle & Right, handle & Top, handle & Bottom);
    } else if (typingBox() && coreOf(m_live).contains(toImage(pos.x(), pos.y()))) {
        shape = Qt::IBeamCursor;
    } else if (kind != Select) {
        if (textAt(toImage(pos.x(), pos.y())) >= 0)
            shape = Qt::IBeamCursor;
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
    const QRectF v = view();
    if (m_fitRevision != m_flatRevision || m_fitView != v || m_fit.size() != shown) {
        if (v == QRectF(m_crop)) {
            m_fit = m_flat.copy(m_crop).scaled(shown, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        } else {
            // zoomed: the whole pixels round the view, scaled as one
            // (smoothed going down, kept square going up past 1:1 so
            // each pixel can be seen), placed so the view fills the item
            const QRect whole = v.toAlignedRect() & m_flat.rect();
            const qreal k = shown.width() / v.width();
            const QSize to = (QSizeF(whole.size()) * k).toSize().expandedTo(QSize(1, 1));
            const QImage part = m_flat.copy(whole).scaled(to, Qt::IgnoreAspectRatio, k < 1.5 ? Qt::SmoothTransformation : Qt::FastTransformation);
            m_fit = QImage(shown, QImage::Format_ARGB32_Premultiplied);
            m_fit.fill(Qt::transparent);
            QPainter fp(&m_fit);
            fp.drawImage((QPointF(whole.topLeft()) - v.topLeft()) * k, part);
        }
        m_fitRevision = m_flatRevision;
        m_fitView = v;
    }
    painter->drawImage(QRectF(0, 0, width(), height()), m_fit);
    if (m_selected >= 0 && m_selected < m_marks.size())
        drawPicked(*painter, m_marks[m_selected], true);
    if (m_live.kind == None)
        return;

    // the mark in hand, in the picture's pixels
    painter->save();
    painter->scale(width() / v.width(), height() / v.height());
    painter->translate(-v.topLeft());
    if (m_live.kind == Crop) {
        // what would go is dimmed; what would stay is outlined
        const QRectF keep = QRectF(m_live.points.first(), m_live.points.last()).normalized() & QRectF(m_crop);
        QPainterPath gone;
        gone.addRect(QRectF(m_crop));
        gone.addRect(keep);
        painter->fillPath(gone, QColor(0, 0, 0, 150));
        const qreal px = v.width() / width();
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
    // a text box being drawn or typed in shows where it is, filled or not
    if (m_live.kind == Box)
        drawPicked(*painter, m_live, m_typing);
}

// a mark in hand: boxed, in dashes that show on anything (a line is its
// own box), with its handles
void Retouch::drawPicked(QPainter &p, const Mark &m, bool handles) const
{
    if (m.kind != Line && m.kind != Arrow) {
        const QRectF b = boundsOf(m);
        const QRectF box = QRectF(toItem(b.topLeft()), toItem(b.bottomRight())).adjusted(-4, -4, 4, 4);
        p.setBrush(Qt::NoBrush);
        p.setPen(QPen(QColor(0, 0, 0, 200), 1.5));
        p.drawRect(box);
        p.setPen(QPen(Qt::white, 1.5, Qt::DashLine));
        p.drawRect(box);
    }
    if (!handles)
        return;
    p.setPen(QPen(QColor(0, 0, 0, 220), 1.5));
    p.setBrush(Qt::white);
    const QList<Grip> grips = gripsOf(m);
    for (const Grip &g : grips)
        p.drawRect(QRectF(g.at.x() - 4, g.at.y() - 4, 8, 8));
}
