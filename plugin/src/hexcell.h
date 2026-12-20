// plugin/src/hexcell.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include "lazypainted.h"
#include <QtQml/qqmlregistration.h>

// One hexagonal fuel assembly, as drawn in the reactor core: a filled hex,
// an optional border ring and an optional inner hex, with a bloom. The bar
// uses it for workspace cells.
class HexCell : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY changed)             // fill
    Q_PROPERTY(QColor borderColor READ borderColor WRITE setBorderColor NOTIFY changed)
    Q_PROPERTY(qreal borderWidth READ borderWidth WRITE setBorderWidth NOTIFY changed)
    Q_PROPERTY(QColor innerColor READ innerColor WRITE setInnerColor NOTIFY changed)
    Q_PROPERTY(qreal innerScale READ innerScale WRITE setInnerScale NOTIFY changed) // 0: none
    // the hex's size inside the item (0..1); the rest is room for the glow
    Q_PROPERTY(qreal hexSize READ hexScale WRITE setHexScale NOTIFY changed)
    Q_PROPERTY(bool pointy READ pointy WRITE setPointy NOTIFY changed)            // point up, or flat top
    Q_PROPERTY(QColor glowColor READ glowColor WRITE setGlowColor NOTIFY changed) // invalid: border colour
    Q_PROPERTY(qreal glow READ glow WRITE setGlow NOTIFY changed)
    Q_PROPERTY(qreal glowStrength READ glowStrength WRITE setGlowStrength NOTIFY changed)

public:
    explicit HexCell(QQuickItem *parent = nullptr);

    void paint(QPainter *painter) override;

    QColor color() const { return m_color; }
    void setColor(const QColor &v);
    QColor borderColor() const { return m_border; }
    void setBorderColor(const QColor &v);
    qreal borderWidth() const { return m_borderWidth; }
    void setBorderWidth(qreal v);
    QColor innerColor() const { return m_inner; }
    void setInnerColor(const QColor &v);
    qreal innerScale() const { return m_innerScale; }
    void setInnerScale(qreal v);
    qreal hexScale() const { return m_scale; }
    void setHexScale(qreal v);
    bool pointy() const { return m_pointy; }
    void setPointy(bool v);
    QColor glowColor() const { return m_glowColor; }
    void setGlowColor(const QColor &v);
    qreal glow() const { return m_glow; }
    void setGlow(qreal v);
    qreal glowStrength() const { return m_glowStrength; }
    void setGlowStrength(qreal v);

Q_SIGNALS:
    void changed();

private:
    QColor m_color = QColor(0x4f, 0xd8, 0xc4);
    QColor m_border = Qt::transparent;
    qreal m_borderWidth = 0;
    QColor m_inner = Qt::transparent;
    qreal m_innerScale = 0;
    qreal m_scale = 0.8;
    bool m_pointy = true;
    QColor m_glowColor;
    qreal m_glow = 0;
    qreal m_glowStrength = 0.8;
};
