// plugin/src/stripchart.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include <QList>
#include "lazypainted.h"
#include <QtQml/qqmlregistration.h>

// Chart recorder: push() samples and the trace scrolls left, on graph paper
// with a nominal line and an amber pen at the newest sample.
class StripChart : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int capacity READ capacity WRITE setCapacity NOTIFY styleChanged)
    Q_PROPERTY(qreal lo READ lo WRITE setLo NOTIFY styleChanged)
    Q_PROPERTY(qreal hi READ hi WRITE setHi NOTIFY styleChanged)
    // NaN (the default): no nominal line
    Q_PROPERTY(qreal nominal READ nominal WRITE setNominal NOTIFY styleChanged)
    Q_PROPERTY(bool filled READ filled WRITE setFilled NOTIFY styleChanged)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY styleChanged)
    Q_PROPERTY(QColor penColor READ penColor WRITE setPenColor NOTIFY styleChanged)
    Q_PROPERTY(QColor nominalColor READ nominalColor WRITE setNominalColor NOTIFY styleChanged)
    Q_PROPERTY(QColor gridColor READ gridColor WRITE setGridColor NOTIFY styleChanged)
    Q_PROPERTY(QColor backgroundColor READ backgroundColor WRITE setBackgroundColor NOTIFY styleChanged)
    Q_PROPERTY(QColor borderColor READ borderColor WRITE setBorderColor NOTIFY styleChanged)
    Q_PROPERTY(int gridColumns READ gridColumns WRITE setGridColumns NOTIFY styleChanged)
    Q_PROPERTY(int gridRows READ gridRows WRITE setGridRows NOTIFY styleChanged)
    Q_PROPERTY(qreal lineWidth READ lineWidth WRITE setLineWidth NOTIFY styleChanged)
    Q_PROPERTY(qreal glow READ glow WRITE setGlow NOTIFY styleChanged)

    Q_PROPERTY(int count READ count NOTIFY samplesChanged)
    Q_PROPERTY(qreal last READ last NOTIFY samplesChanged)
    Q_PROPERTY(QList<qreal> samples READ samples WRITE setSamples NOTIFY samplesChanged)

public:
    explicit StripChart(QQuickItem *parent = nullptr);

    void paint(QPainter *painter) override;

    Q_INVOKABLE void push(qreal value);
    Q_INVOKABLE void clear();

    int capacity() const { return m_capacity; }
    void setCapacity(int v);
    qreal lo() const { return m_lo; }
    void setLo(qreal v);
    qreal hi() const { return m_hi; }
    void setHi(qreal v);
    qreal nominal() const { return m_nominal; }
    void setNominal(qreal v);
    bool filled() const { return m_filled; }
    void setFilled(bool v);
    QColor color() const { return m_color; }
    void setColor(const QColor &v);
    QColor penColor() const { return m_pen; }
    void setPenColor(const QColor &v);
    QColor nominalColor() const { return m_nominalColor; }
    void setNominalColor(const QColor &v);
    QColor gridColor() const { return m_grid; }
    void setGridColor(const QColor &v);
    QColor backgroundColor() const { return m_bg; }
    void setBackgroundColor(const QColor &v);
    QColor borderColor() const { return m_border; }
    void setBorderColor(const QColor &v);
    int gridColumns() const { return m_cols; }
    void setGridColumns(int v);
    int gridRows() const { return m_rows; }
    void setGridRows(int v);
    qreal lineWidth() const { return m_lineWidth; }
    void setLineWidth(qreal v);
    qreal glow() const { return m_glow; }
    void setGlow(qreal v);

    int count() const { return m_samples.size(); }
    qreal last() const { return m_samples.isEmpty() ? 0 : m_samples.last(); }
    QList<qreal> samples() const { return m_samples; }
    void setSamples(const QList<qreal> &v);

Q_SIGNALS:
    void styleChanged();
    void samplesChanged();

private:
    int m_capacity = 120;
    qreal m_lo = 0;
    qreal m_hi = 1;
    qreal m_nominal = qQNaN();
    bool m_filled = false;
    QColor m_color = QColor(0x4f, 0xd8, 0xc4);
    QColor m_pen = QColor(0xff, 0xb5, 0x47);
    QColor m_nominalColor = QColor(0xff, 0x47, 0x4c, 0x5a);
    QColor m_grid = QColor(0x14, 0x14, 0x14);
    QColor m_bg = QColor(0x05, 0x05, 0x05);
    QColor m_border = QColor(0x21, 0x26, 0x2d);
    int m_cols = 10;
    int m_rows = 4;
    qreal m_lineWidth = 1.5;
    qreal m_glow = 5;
    QList<qreal> m_samples;
};
