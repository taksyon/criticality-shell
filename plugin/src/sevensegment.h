// plugin/src/sevensegment.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include <QPainterPath>
#include "lazypainted.h"
#include <QtQml/qqmlregistration.h>

// A row of slanted 7-segment LED digits, like the SDDM shift clock, with the
// unlit segments faintly visible and a blurred bloom around the lit ones.
// Width follows height: set `height` and read `implicitWidth`.
//
// Understands 0-9, space, '-', '_', ':', '.', '°' and the letters that a
// 7-segment display can show (A b C c d E F H h J L n o P r S t U u y).
class SevenSegment : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString text READ text WRITE setText NOTIFY textChanged)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY styleChanged)
    // invalid (the default): the lit colour at ~9% over black
    Q_PROPERTY(QColor unlitColor READ unlitColor WRITE setUnlitColor NOTIFY styleChanged)
    Q_PROPERTY(qreal glow READ glow WRITE setGlow NOTIFY styleChanged)                 // px
    Q_PROPERTY(qreal glowStrength READ glowStrength WRITE setGlowStrength NOTIFY styleChanged)
    Q_PROPERTY(qreal skew READ skew WRITE setSkew NOTIFY geometryStyleChanged)
    Q_PROPERTY(qreal thickness READ thickness WRITE setThickness NOTIFY geometryStyleChanged) // of digit width
    Q_PROPERTY(qreal digitAspect READ digitAspect WRITE setDigitAspect NOTIFY geometryStyleChanged)
    Q_PROPERTY(qreal spacing READ spacing WRITE setSpacing NOTIFY geometryStyleChanged) // of digit width
    // room kept around the digits for the bloom; negative: half the glow
    Q_PROPERTY(qreal padding READ padding WRITE setPadding NOTIFY geometryStyleChanged)

public:
    explicit SevenSegment(QQuickItem *parent = nullptr);

    void paint(QPainter *painter) override;

    QString text() const { return m_text; }
    void setText(const QString &text);
    QColor color() const { return m_color; }
    void setColor(const QColor &c);
    QColor unlitColor() const { return m_unlit; }
    void setUnlitColor(const QColor &c);
    qreal glow() const { return m_glow; }
    void setGlow(qreal g);
    qreal glowStrength() const { return m_glowStrength; }
    void setGlowStrength(qreal s);
    qreal skew() const { return m_skew; }
    void setSkew(qreal s);
    qreal thickness() const { return m_thickness; }
    void setThickness(qreal t);
    qreal digitAspect() const { return m_aspect; }
    void setDigitAspect(qreal a);
    qreal spacing() const { return m_spacing; }
    void setSpacing(qreal s);
    qreal padding() const { return m_padding; }
    void setPadding(qreal p);

Q_SIGNALS:
    void textChanged();
    void styleChanged();
    void geometryStyleChanged();

protected:
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;

private:
    qreal pad() const { return m_padding < 0 ? m_glow * 0.5 : m_padding; }
    qreal digitWidth() const;
    void updateImplicitWidth();
    void buildPaths(QPainterPath &lit, QPainterPath &unlit) const;

    QString m_text = QStringLiteral("88");
    QColor m_color = QColor(0xff, 0x47, 0x4c);
    QColor m_unlit;
    qreal m_glow = 6;
    qreal m_glowStrength = 0.9;
    qreal m_skew = 0.08;
    qreal m_thickness = 0.17;
    qreal m_aspect = 0.56;
    qreal m_spacing = 0.2;
    qreal m_padding = -1;
};
