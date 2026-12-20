// plugin/src/arcgauge.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "arcgauge.h"

#include "glow.h"

#include <QPainter>
#include <QPainterPath>
#include <QQuickWindow>
#include <QtMath>

ArcGauge::ArcGauge(QQuickItem *parent)
    : LazyPaintedItem(parent)
{
    setAntialiasing(true);
    connect(this, &ArcGauge::changed, this, [this] { refresh(); });
    setImplicitWidth(120);
    setImplicitHeight(104);
}

#define SETTER(Name, member, Type)                                                                                     \
    void ArcGauge::Name(Type v)                                                                                        \
    {                                                                                                                  \
        if (member == v)                                                                                               \
            return;                                                                                                    \
        member = v;                                                                                                    \
        Q_EMIT changed();                                                                                              \
    }

SETTER(setValue, m_value, qreal)
SETTER(setFrom, m_from, qreal)
SETTER(setTo, m_to, qreal)
SETTER(setWarn, m_warn, qreal)
SETTER(setColor, m_color, const QColor &)
SETTER(setWarnColor, m_warnColor, const QColor &)
SETTER(setTrackColor, m_track, const QColor &)
SETTER(setTickColor, m_tick, const QColor &)
SETTER(setNeedleColor, m_needle, const QColor &)
SETTER(setHubColor, m_hub, const QColor &)
SETTER(setLineWidth, m_lineWidth, qreal)
SETTER(setTicks, m_ticks, int)
SETTER(setGlow, m_glow, qreal)
#undef SETTER

void ArcGauge::paint(QPainter *painter)
{
    const qreal w = width(), h = height();
    if (w <= 0 || h <= 0)
        return;

    painter->setRenderHint(QPainter::Antialiasing);

    // The 270° dial is 1 + sin(45°) radii tall; fit it to the item.
    const qreal r = std::min(w / 2.0 - m_glow * 0.5, (h - m_glow * 0.5) / (1.0 + M_SQRT1_2)) - m_lineWidth / 2;
    const QPointF c(w / 2, r + m_lineWidth / 2 + m_glow * 0.25);
    const QRectF box(c.x() - r, c.y() - r, r * 2, r * 2);

    // QPainter angles: 0° = 3 o'clock, counter-clockwise positive, 1/16th deg.
    // The dial starts at 225° (bottom left) and sweeps clockwise 270°.
    constexpr qreal start = 225.0, sweep = 270.0;
    const qreal span = m_to - m_from;
    const qreal f = span != 0 ? std::clamp((m_value - m_from) / span, 0.0, 1.0) : 0.0;
    const bool isHot = hot();
    const QColor arcColour = isHot ? m_warnColor : m_color;

    auto arcPath = [&](qreal from, qreal to) {
        QPainterPath p;
        p.arcMoveTo(box, start - sweep * from);
        p.arcTo(box, start - sweep * from, -sweep * (to - from));
        return p;
    };

    QPen pen(m_track, m_lineWidth, Qt::SolidLine, Qt::FlatCap);
    painter->strokePath(arcPath(0, 1), pen);

    if (m_warn < m_to && span != 0) {
        const qreal fw = std::clamp((m_warn - m_from) / span, 0.0, 1.0);
        QColor band = m_warnColor;
        band.setAlphaF(0.32);
        pen.setColor(band);
        painter->strokePath(arcPath(fw, 1), pen);
    }

    if (f > 0) {
        const QPainterPath value = arcPath(0, f);
        const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1.0;
        criticality::paintGlow(painter, size(), dpr, m_glow, arcColour, 0.9, [&](QPainter &p) {
            p.strokePath(value, QPen(Qt::white, m_lineWidth, Qt::SolidLine, Qt::FlatCap));
        });
        pen.setColor(arcColour);
        painter->strokePath(value, pen);
    }

    // ticks, inside the arc
    painter->setPen(Qt::NoPen);
    for (int i = 0; i <= m_ticks; ++i) {
        const qreal a = qDegreesToRadians(start - sweep * i / m_ticks);
        const bool major = m_ticks % 2 == 0 && (i == 0 || i == m_ticks || i == m_ticks / 2);
        const qreal r0 = r - m_lineWidth - (major ? r * 0.2 : r * 0.12);
        const qreal r1 = r - m_lineWidth - r * 0.04;
        painter->setPen(QPen(m_tick, major ? 1.6 : 1.0));
        painter->drawLine(QPointF(c.x() + r0 * qCos(a), c.y() - r0 * qSin(a)),
                          QPointF(c.x() + r1 * qCos(a), c.y() - r1 * qSin(a)));
    }

    // needle and hub
    const qreal an = qDegreesToRadians(start - sweep * f);
    const qreal tail = r * 0.12, len = r * 0.78;
    painter->setPen(QPen(m_needle, std::max(1.4, m_lineWidth * 0.4), Qt::SolidLine, Qt::RoundCap));
    painter->drawLine(QPointF(c.x() - tail * qCos(an), c.y() + tail * qSin(an)),
                      QPointF(c.x() + len * qCos(an), c.y() - len * qSin(an)));
    painter->setPen(Qt::NoPen);
    painter->setBrush(m_hub);
    painter->drawEllipse(c, r * 0.07 + 1, r * 0.07 + 1);
}
