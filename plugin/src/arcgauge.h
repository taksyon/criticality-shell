// plugin/src/arcgauge.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include "lazypainted.h"
#include <QtQml/qqmlregistration.h>

// 270° analogue gauge, as on the SDDM core monitor: a track, an amber warn
// band, a glowing value arc, ticks and a needle. Readouts are left to QML.
class ArcGauge : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(qreal value READ value WRITE setValue NOTIFY changed)
    Q_PROPERTY(qreal from READ from WRITE setFrom NOTIFY changed)
    Q_PROPERTY(qreal to READ to WRITE setTo NOTIFY changed)
    // above this the arc turns `warnColor`; the band from here to `to` is tinted
    Q_PROPERTY(qreal warn READ warn WRITE setWarn NOTIFY changed)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY changed)
    Q_PROPERTY(QColor warnColor READ warnColor WRITE setWarnColor NOTIFY changed)
    Q_PROPERTY(QColor trackColor READ trackColor WRITE setTrackColor NOTIFY changed)
    Q_PROPERTY(QColor tickColor READ tickColor WRITE setTickColor NOTIFY changed)
    Q_PROPERTY(QColor needleColor READ needleColor WRITE setNeedleColor NOTIFY changed)
    Q_PROPERTY(QColor hubColor READ hubColor WRITE setHubColor NOTIFY changed)
    Q_PROPERTY(qreal lineWidth READ lineWidth WRITE setLineWidth NOTIFY changed)
    Q_PROPERTY(int ticks READ ticks WRITE setTicks NOTIFY changed)
    Q_PROPERTY(qreal glow READ glow WRITE setGlow NOTIFY changed)
    Q_PROPERTY(bool hot READ hot NOTIFY changed)

public:
    explicit ArcGauge(QQuickItem *parent = nullptr);

    void paint(QPainter *painter) override;

    qreal value() const { return m_value; }
    void setValue(qreal v);
    qreal from() const { return m_from; }
    void setFrom(qreal v);
    qreal to() const { return m_to; }
    void setTo(qreal v);
    qreal warn() const { return m_warn; }
    void setWarn(qreal v);
    QColor color() const { return m_color; }
    void setColor(const QColor &v);
    QColor warnColor() const { return m_warnColor; }
    void setWarnColor(const QColor &v);
    QColor trackColor() const { return m_track; }
    void setTrackColor(const QColor &v);
    QColor tickColor() const { return m_tick; }
    void setTickColor(const QColor &v);
    QColor needleColor() const { return m_needle; }
    void setNeedleColor(const QColor &v);
    QColor hubColor() const { return m_hub; }
    void setHubColor(const QColor &v);
    qreal lineWidth() const { return m_lineWidth; }
    void setLineWidth(qreal v);
    int ticks() const { return m_ticks; }
    void setTicks(int v);
    qreal glow() const { return m_glow; }
    void setGlow(qreal v);
    bool hot() const { return m_value > m_warn; }

Q_SIGNALS:
    void changed();

private:
    qreal m_value = 0;
    qreal m_from = 0;
    qreal m_to = 100;
    qreal m_warn = 1e12;
    QColor m_color = QColor(0x4f, 0xd8, 0xc4);
    QColor m_warnColor = QColor(0xff, 0xb5, 0x47);
    QColor m_track = QColor(0x21, 0x26, 0x2d);
    QColor m_tick = QColor(0x48, 0x4f, 0x58);
    QColor m_needle = QColor(0xf9, 0xf9, 0xf7);
    QColor m_hub = QColor(0xff, 0x47, 0x4c);
    qreal m_lineWidth = 4;
    int m_ticks = 10;
    qreal m_glow = 6;
};
