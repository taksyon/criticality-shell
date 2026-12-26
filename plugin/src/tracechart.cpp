// plugin/src/tracechart.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "tracechart.h"

#include <QImage>
#include <QPainter>
#include <QPainterPath>

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

// a round number at or over v: 1, 2 or 5 of a power of ten, or of 1024 for
// bytes
static double roundUp(double v, const QString &unit)
{
    double step = 1;
    if (unit.startsWith(QLatin1Char('B')))
        while (v > 1000 * step)
            step *= 1024;
    const double ten = std::pow(10, std::floor(std::log10(std::max(v / step, 1e-3))));
    for (double m : {1.0, 2.0, 5.0, 10.0})
        if (v <= m * ten * step * 1.0000001)
            return m * ten * step;
    return v;
}

// the least a chart shows, so that a still machine's murmur is a low line
// and not a storm
static double least(const QString &unit)
{
    return unit == QLatin1String("B/s") ? 64 * 1024 : unit == QLatin1String("/s") ? 10 : unit == QLatin1String("MHz") ? 1000 : unit == QLatin1String("W") ? 5 : 1;
}

TraceChart::TraceChart(QQuickItem *parent)
    : LazyPaintedItem(parent)
{
    setAntialiasing(true);
    connect(this, &TraceChart::styleChanged, this, &TraceChart::look);
}

void TraceChart::setMonitor(SystemMonitor *monitor)
{
    if (m_monitor == monitor)
        return;
    if (m_monitor)
        m_monitor->disconnect(this);
    m_monitor = monitor;
    if (monitor) {
        connect(monitor, &SystemMonitor::sampled, this, &TraceChart::look);
        connect(monitor, &SystemMonitor::spanChanged, this, &TraceChart::look);
        connect(monitor, &SystemMonitor::treeChanged, this, &TraceChart::look);
    }
    Q_EMIT styleChanged();
}

#define SETTER(Name, member, Type)                                                                                     \
    void TraceChart::Name(Type v)                                                                                      \
    {                                                                                                                  \
        if (member == v)                                                                                               \
            return;                                                                                                    \
        member = v;                                                                                                    \
        Q_EMIT styleChanged();                                                                                         \
    }

SETTER(setTraces, m_traces, const QStringList &)
SETTER(setTones, m_tones, const QVariantList &)
SETTER(setUnit, m_unit, const QString &)
SETTER(setLimit, m_limit, double)
SETTER(setHeat, m_heat, bool)
SETTER(setLineWidth, m_lineWidth, double)
SETTER(setGridColor, m_grid, const QColor &)
SETTER(setBackgroundColor, m_background, const QColor &)
SETTER(setBorderColor, m_border, const QColor &)
SETTER(setMarkColor, m_markColor, const QColor &)
#undef SETTER

void TraceChart::setMark(double x)
{
    if (x == m_mark)
        return;
    m_mark = x;
    readMark();
    refresh();
}

QColor TraceChart::tone(qsizetype i) const
{
    return m_tones.isEmpty() ? QColor(Qt::white) : m_tones[i % m_tones.size()].value<QColor>();
}

void TraceChart::itemChange(ItemChange change, const ItemChangeData &value)
{
    LazyPaintedItem::itemChange(change, value);
    if (change == ItemVisibleHasChanged && value.boolValue)
        look();
}

// a read came in (or the look changed): find the ceiling, and paint
void TraceChart::look()
{
    if (!m_monitor || !isVisible()) {
        refresh();
        return;
    }
    double scale = m_limit;
    if (!(scale > 0)) {
        double most = least(m_unit);
        const double from = m_monitor->at() - m_monitor->span();
        for (const QString &key : std::as_const(m_traces))
            for (const QPointF &p : m_monitor->history(key))
                if (p.x() >= from && p.y() > most)
                    most = p.y();
        scale = roundUp(most, m_unit);
    }
    const QString said = sysread::say(scale, m_unit);
    if (scale != m_scale || said != m_ceiling) {
        m_scale = scale;
        m_ceiling = said;
        Q_EMIT ceilingChanged();
    }
    if (m_mark >= 0)
        readMark();
    refresh();
}

void TraceChart::readMark()
{
    QStringList out;
    double age = 0;
    if (m_mark >= 0 && m_monitor && width() > 0) {
        const double at = m_monitor->at() - (1 - m_mark / width()) * m_monitor->span();
        double nearest = qInf();
        for (const QString &key : std::as_const(m_traces)) {
            const auto &h = m_monitor->history(key);
            double gap = qInf(), v = qQNaN();
            for (const QPointF &p : h) {
                if (std::isnan(p.y()) || std::abs(p.x() - at) >= gap)
                    continue;
                gap = std::abs(p.x() - at);
                v = p.y();
                if (gap < nearest) {
                    nearest = gap;
                    age = m_monitor->at() - p.x();
                }
            }
            // (nothing near the pointer: before the first, or in a gap)
            out.append(std::isnan(v) || gap > std::max(6.0, m_monitor->interval() / 1000.0) ? QStringLiteral("nothing read") : sysread::say(v, m_unit));
        }
    }
    if (out == m_marked && age == m_age)
        return;
    m_marked = out;
    m_age = age;
    Q_EMIT markChanged();
}

void TraceChart::paint(QPainter *painter)
{
    ++m_paints;
    const double w = width(), h = height();
    if (w <= 0 || h <= 0)
        return;
    painter->fillRect(QRectF(0, 0, w, h), m_background);
    if (!m_monitor)
        return;
    const double span = m_monitor->span(), from = m_monitor->at() - span;
    const auto xOf = [&](double t) { return (t - from) / span * w; };

    painter->setRenderHint(QPainter::Antialiasing, false);
    if (!m_heat) {
        painter->setPen(QPen(m_grid, 1));
        for (int i = 1; i < 6; ++i)
            painter->drawLine(QPointF(i * w / 6, 0), QPointF(i * w / 6, h));
        for (int i = 1; i < 4; ++i)
            painter->drawLine(QPointF(0, i * h / 4), QPointF(w, i * h / 4));
    }

    if (m_heat && !m_traces.isEmpty()) {
        // A picture of a row a trace and a column a pixel of the screen's,
        // each row then stretched to its band: half an hour of readings
        // has several to a pixel, and a pixel is as hot as the hottest of
        // them, so that a short burst shows at any span.
        const int columns = std::max(1, int(std::ceil(w * std::abs(painter->deviceTransform().m11()))));
        const double band = h / m_traces.size(), perSecond = columns / span;
        std::array<QRgb, 256> shades;
        for (int a = 0; a < 256; ++a) {
            QColor c = tone(0);
            c.setAlpha(a);
            shades[a] = qPremultiply(c.rgba());
        }
        QImage picture(columns, int(m_traces.size()), QImage::Format_ARGB32_Premultiplied);
        picture.fill(Qt::transparent);
        std::vector<int> hot(columns);
        for (qsizetype i = 0; i < m_traces.size(); ++i) {
            const auto &pts = m_monitor->history(m_traces[i]);
            std::fill(hot.begin(), hot.end(), 0);
            for (qsizetype j = 1; j < pts.size(); ++j) {
                if (pts[j].x() < from || std::isnan(pts[j].y()) || std::isnan(pts[j - 1].y()))
                    continue;
                // a reading is of the time since the one before it
                const int first = int(std::max(0.0, (pts[j - 1].x() - from) * perSecond));
                const int end = std::min(columns, std::max(first + 1, int((pts[j].x() - from) * perSecond)));
                const int shade = int(std::lround(std::clamp(pts[j].y() / m_scale, 0.0, 1.0) * 255));
                for (int x = first; x < end; ++x)
                    hot[x] = std::max(hot[x], shade);
            }
            QRgb *row = reinterpret_cast<QRgb *>(picture.scanLine(int(i)));
            for (int x = 0; x < columns; ++x)
                row[x] = shades[hot[x]];
            const double y0 = std::floor(i * band), y1 = std::floor((i + 1) * band);
            painter->drawImage(QRectF(0, y0, w, y1 - y0 - (band > 5 ? 1 : 0)), picture, QRectF(0, i, columns, 1));
        }
    } else if (!m_heat) {
        painter->setRenderHint(QPainter::Antialiasing, true);
        const auto yOf = [&](double v) { return h - 1.5 - std::clamp(v / m_scale, 0.0, 1.0) * (h - 3); };
        // the last first, so that the first is on top
        for (qsizetype i = m_traces.size() - 1; i >= 0; --i) {
            const auto &pts = m_monitor->history(m_traces[i]);
            const QColor c = tone(i);
            QPainterPath line, area;
            double startX = 0, lastX = 0, column = -1, low = 0, high = 0;
            bool open = false;
            const auto shut = [&] {
                if (open && i == 0) {
                    QPainterPath a = line;
                    a.lineTo(lastX, h);
                    a.lineTo(startX, h);
                    a.closeSubpath();
                    area.addPath(a);
                }
                if (open)
                    painter->strokePath(line, QPen(c, m_lineWidth, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
                line = QPainterPath();
                open = false;
            };
            for (const QPointF &p : pts) {
                if (std::isnan(p.y())) {
                    shut();
                    continue;
                }
                const double x = xOf(p.x()), y = yOf(p.y());
                if (!open) {
                    line.moveTo(x, y);
                    startX = x;
                    open = true;
                    column = std::floor(x);
                    low = high = y;
                } else if (std::floor(x) == column) {
                    // more points than pixels: a column goes from its least
                    // to its most, once each
                    if (y >= low && y <= high)
                        continue;
                    low = std::min(low, y);
                    high = std::max(high, y);
                    line.lineTo(x, y);
                } else {
                    line.lineTo(x, y);
                    column = std::floor(x);
                    low = high = y;
                }
                lastX = x;
            }
            shut();
            if (!area.isEmpty()) {
                QColor wash = c;
                wash.setAlphaF(0.14f);
                painter->fillPath(area, wash);
            }
        }
        painter->setRenderHint(QPainter::Antialiasing, false);
    }

    if (m_mark >= 0) {
        painter->setPen(QPen(m_markColor, 1));
        painter->drawLine(QPointF(m_mark, 0), QPointF(m_mark, h));
    }
    painter->setPen(QPen(m_border, 1));
    painter->setBrush(Qt::NoBrush);
    painter->drawRect(QRectF(0.5, 0.5, w - 1, h - 1));
}
