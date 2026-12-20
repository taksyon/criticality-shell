// plugin/src/stripchart.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "stripchart.h"

#include "glow.h"

#include <QPainter>
#include <QPainterPath>
#include <QQuickWindow>

StripChart::StripChart(QQuickItem *parent)
    : LazyPaintedItem(parent)
{
    setAntialiasing(true);
    connect(this, &StripChart::styleChanged, this, [this] { refresh(); });
    connect(this, &StripChart::samplesChanged, this, [this] { refresh(); });
    setImplicitWidth(240);
    setImplicitHeight(80);
}

#define SETTER(Name, member, Type)                                                                                     \
    void StripChart::Name(Type v)                                                                                      \
    {                                                                                                                  \
        if (member == v)                                                                                               \
            return;                                                                                                    \
        member = v;                                                                                                    \
        Q_EMIT styleChanged();                                                                                         \
    }

SETTER(setLo, m_lo, qreal)
SETTER(setHi, m_hi, qreal)
SETTER(setFilled, m_filled, bool)
SETTER(setColor, m_color, const QColor &)
SETTER(setPenColor, m_pen, const QColor &)
SETTER(setNominalColor, m_nominalColor, const QColor &)
SETTER(setGridColor, m_grid, const QColor &)
SETTER(setBackgroundColor, m_bg, const QColor &)
SETTER(setBorderColor, m_border, const QColor &)
SETTER(setGridColumns, m_cols, int)
SETTER(setGridRows, m_rows, int)
SETTER(setLineWidth, m_lineWidth, qreal)
SETTER(setGlow, m_glow, qreal)
#undef SETTER

void StripChart::setNominal(qreal v)
{
    // NaN != NaN, so compare explicitly
    if ((qIsNaN(v) && qIsNaN(m_nominal)) || v == m_nominal)
        return;
    m_nominal = v;
    Q_EMIT styleChanged();
}

void StripChart::setCapacity(int v)
{
    v = std::max(2, v);
    if (v == m_capacity)
        return;
    m_capacity = v;
    if (m_samples.size() > m_capacity) {
        m_samples.remove(0, m_samples.size() - m_capacity);
        Q_EMIT samplesChanged();
    }
    Q_EMIT styleChanged();
}

void StripChart::setSamples(const QList<qreal> &v)
{
    m_samples = v.size() > m_capacity ? v.mid(v.size() - m_capacity) : v;
    Q_EMIT samplesChanged();
}

void StripChart::push(qreal value)
{
    m_samples.append(value);
    if (m_samples.size() > m_capacity)
        m_samples.removeFirst();
    Q_EMIT samplesChanged();
}

void StripChart::clear()
{
    if (m_samples.isEmpty())
        return;
    m_samples.clear();
    Q_EMIT samplesChanged();
}

void StripChart::paint(QPainter *painter)
{
    const qreal w = width(), h = height();
    if (w <= 0 || h <= 0)
        return;

    painter->setRenderHint(QPainter::Antialiasing);
    painter->fillRect(QRectF(0, 0, w, h), m_bg);

    // graph paper (crisp: no antialiasing on the grid)
    painter->save();
    painter->setRenderHint(QPainter::Antialiasing, false);
    painter->setPen(QPen(m_grid, 1));
    for (int i = 1; i < m_cols; ++i)
        painter->drawLine(QPointF(i * w / m_cols, 0), QPointF(i * w / m_cols, h));
    for (int i = 1; i < m_rows; ++i)
        painter->drawLine(QPointF(0, i * h / m_rows), QPointF(w, i * h / m_rows));
    painter->restore();

    const qreal range = m_hi - m_lo;
    auto yOf = [&](qreal v) {
        const qreal f = range != 0 ? (v - m_lo) / range : 0.5;
        // keep the trace off the very edges so the glow shows
        return h - 2 - std::clamp(f, 0.0, 1.0) * (h - 4);
    };

    if (!qIsNaN(m_nominal)) {
        painter->setPen(QPen(m_nominalColor, 1, Qt::DashLine));
        painter->drawLine(QPointF(0, yOf(m_nominal)), QPointF(w, yOf(m_nominal)));
    }

    const int n = m_samples.size();
    if (n >= 2) {
        const qreal step = w / (m_capacity - 1);
        const qreal x0 = w - (n - 1) * step;
        QPainterPath trace;
        trace.moveTo(x0, yOf(m_samples[0]));
        for (int i = 1; i < n; ++i)
            trace.lineTo(x0 + i * step, yOf(m_samples[i]));

        if (m_filled) {
            QPainterPath area = trace;
            area.lineTo(w, h);
            area.lineTo(x0, h);
            area.closeSubpath();
            QLinearGradient grad(0, 0, 0, h);
            QColor top = m_color, bottom = m_color;
            top.setAlphaF(0.28);
            bottom.setAlphaF(0.0);
            grad.setColorAt(0, top);
            grad.setColorAt(1, bottom);
            painter->fillPath(area, grad);
        }

        const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1.0;
        criticality::paintGlow(painter, size(), dpr, m_glow, m_color, 0.85, [&](QPainter &p) {
            p.strokePath(trace, QPen(Qt::white, m_lineWidth * 1.5));
        });
        painter->strokePath(trace, QPen(m_color, m_lineWidth, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));

        // the pen
        painter->setPen(Qt::NoPen);
        painter->setBrush(m_pen);
        painter->drawEllipse(QPointF(w - 2.5, yOf(m_samples.last())), 2.5, 2.5);
    }

    painter->setPen(QPen(m_border, 1));
    painter->setBrush(Qt::NoBrush);
    painter->drawRect(QRectF(0.5, 0.5, w - 1, h - 1));
}
