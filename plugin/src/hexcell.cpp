// plugin/src/hexcell.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "hexcell.h"

#include "glow.h"

#include <QPainter>
#include <QPainterPath>
#include <QQuickWindow>
#include <QtMath>

namespace {

QPainterPath hexagon(QPointF c, qreal r, bool pointy)
{
    QPainterPath path;
    for (int i = 0; i < 6; ++i) {
        const qreal a = qDegreesToRadians(60.0 * i + (pointy ? -90.0 : 0.0));
        const QPointF p(c.x() + r * qCos(a), c.y() + r * qSin(a));
        if (i == 0)
            path.moveTo(p);
        else
            path.lineTo(p);
    }
    path.closeSubpath();
    return path;
}

} // namespace

HexCell::HexCell(QQuickItem *parent)
    : LazyPaintedItem(parent)
{
    setAntialiasing(true);
    connect(this, &HexCell::changed, this, [this] { refresh(); });
    setImplicitWidth(24);
    setImplicitHeight(24);
}

#define SETTER(Name, member, Type)                                                                                     \
    void HexCell::Name(Type v)                                                                                         \
    {                                                                                                                  \
        if (member == v)                                                                                               \
            return;                                                                                                    \
        member = v;                                                                                                    \
        Q_EMIT changed();                                                                                              \
    }

SETTER(setColor, m_color, const QColor &)
SETTER(setBorderColor, m_border, const QColor &)
SETTER(setBorderWidth, m_borderWidth, qreal)
SETTER(setInnerColor, m_inner, const QColor &)
SETTER(setInnerScale, m_innerScale, qreal)
SETTER(setHexScale, m_scale, qreal)
SETTER(setPointy, m_pointy, bool)
SETTER(setGlowColor, m_glowColor, const QColor &)
SETTER(setGlow, m_glow, qreal)
SETTER(setGlowStrength, m_glowStrength, qreal)
#undef SETTER

void HexCell::paint(QPainter *painter)
{
    const qreal side = std::min(width(), height());
    if (side <= 0)
        return;

    const QPointF c(width() / 2, height() / 2);
    const qreal r = side / 2 * std::clamp(m_scale, 0.0, 1.0);
    const QPainterPath hex = hexagon(c, r, m_pointy);
    // stroke inside the hex so the outline doesn't change its size
    const bool hasRing = m_borderWidth > 0 && m_border.alpha() > 0;
    const QPainterPath ring = hasRing
        ? hex.subtracted(hexagon(c, r - m_borderWidth / qCos(qDegreesToRadians(30.0)), m_pointy))
        : QPainterPath();

    painter->setRenderHint(QPainter::Antialiasing);

    const QColor glowColour = m_glowColor.isValid() ? m_glowColor
                              : m_border.alpha() > 0 ? m_border
                                                     : m_color;
    if (m_glow > 0 && glowColour.alpha() > 0) {
        const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1.0;
        criticality::paintGlow(painter, size(), dpr, m_glow, glowColour, m_glowStrength,
                               // a lit ring glows; the cell's face doesn't, or it reads as a solid blob
                               [&](QPainter &p) { p.fillPath(hasRing ? ring : hex, Qt::white); });
    }

    painter->fillPath(hex, m_color);

    if (hasRing)
        painter->fillPath(ring, m_border);

    if (m_innerScale > 0 && m_inner.alpha() > 0)
        painter->fillPath(hexagon(c, r * m_innerScale, m_pointy), m_inner);
}
