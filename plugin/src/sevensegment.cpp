// plugin/src/sevensegment.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "sevensegment.h"

#include "glow.h"

#include <QHash>
#include <QPainter>
#include <QQuickWindow>

namespace {

// Which segments each character lights:
//    aaa
//   f   b
//    ggg
//   e   c
//    ddd
const QHash<QChar, QByteArray> &segmentMap()
{
    static const QHash<QChar, QByteArray> map{
        {u'0', "abcdef"}, {u'1', "bc"},     {u'2', "abged"},   {u'3', "abgcd"},  {u'4', "fgbc"},
        {u'5', "afgcd"},  {u'6', "afgedc"}, {u'7', "abc"},     {u'8', "abcdefg"}, {u'9', "abcdfg"},
        {u' ', ""},       {u'-', "g"},      {u'_', "d"},       {u'°', "abfg"},
        {u'A', "abcefg"}, {u'b', "cdefg"},  {u'C', "adef"},    {u'c', "deg"},    {u'd', "bcdeg"},
        {u'E', "adefg"},  {u'F', "aefg"},   {u'H', "bcefg"},   {u'h', "cefg"},   {u'J', "bcde"},
        {u'L', "def"},    {u'n', "ceg"},    {u'o', "cdeg"},    {u'P', "abefg"},  {u'r', "eg"},
        {u'S', "afgcd"},  {u't', "defg"},   {u'U', "bcdef"},   {u'u', "cde"},    {u'y', "bcdfg"},
    };
    return map;
}

bool isNarrow(QChar c)
{
    return c == u':' || c == u'.';
}

} // namespace

SevenSegment::SevenSegment(QQuickItem *parent)
    : LazyPaintedItem(parent)
{
    setAntialiasing(true);
    connect(this, &SevenSegment::styleChanged, this, [this] { refresh(); });
    connect(this, &SevenSegment::geometryStyleChanged, this, [this] {
        updateImplicitWidth();
        refresh();
    });
    setImplicitHeight(32);
    updateImplicitWidth();
}

#define SETTER(Name, member, signal)                                                                                   \
    void SevenSegment::Name(decltype(member) v)                                                                        \
    {                                                                                                                  \
        if (member == v)                                                                                               \
            return;                                                                                                    \
        member = v;                                                                                                    \
        Q_EMIT signal();                                                                                               \
    }

SETTER(setGlow, m_glow, styleChanged)
SETTER(setGlowStrength, m_glowStrength, styleChanged)
SETTER(setSkew, m_skew, geometryStyleChanged)
SETTER(setThickness, m_thickness, geometryStyleChanged)
SETTER(setDigitAspect, m_aspect, geometryStyleChanged)
SETTER(setSpacing, m_spacing, geometryStyleChanged)
SETTER(setPadding, m_padding, geometryStyleChanged)
#undef SETTER

void SevenSegment::setText(const QString &text)
{
    if (text == m_text)
        return;
    const bool resized = text.size() != m_text.size();
    m_text = text;
    if (resized)
        updateImplicitWidth();
    Q_EMIT textChanged();
    refresh();
}

void SevenSegment::setColor(const QColor &c)
{
    if (c == m_color)
        return;
    m_color = c;
    Q_EMIT styleChanged();
}

void SevenSegment::setUnlitColor(const QColor &c)
{
    if (c == m_unlit)
        return;
    m_unlit = c;
    Q_EMIT styleChanged();
}

void SevenSegment::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    LazyPaintedItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.height() != oldGeometry.height())
        updateImplicitWidth();
}

qreal SevenSegment::digitWidth() const
{
    const qreal h = (height() > 0 ? height() : implicitHeight()) - pad() * 2;
    return std::max(1.0, h * m_aspect);
}

void SevenSegment::updateImplicitWidth()
{
    const qreal dw = digitWidth();
    qreal w = pad() * 2;
    for (int i = 0; i < m_text.size(); ++i) {
        w += isNarrow(m_text[i]) ? dw * 0.36 : dw;
        if (i + 1 < m_text.size())
            w += dw * m_spacing;
    }
    setImplicitWidth(w);
}

void SevenSegment::buildPaths(QPainterPath &lit, QPainterPath &unlit) const
{
    const qreal p = pad();
    const qreal h = height() - p * 2;
    const qreal dw = digitWidth();
    const qreal t = dw * m_thickness; // segment thickness
    const qreal g = t * 0.2;          // gap between segments
    const auto &map = segmentMap();

    qreal x = p;
    for (const QChar c : m_text) {
        if (isNarrow(c)) {
            // colon / decimal point: square dots, slanted with the digits
            const qreal w = dw * 0.36;
            const qreal s = t * 1.05;
            const qreal cx = x + w / 2;
            auto dot = [&](qreal cy) {
                const qreal dx = m_skew * (p + h - cy); // follow the italic slant
                QPainterPath d;
                d.addRect(QRectF(cx - s / 2 + dx, cy - s / 2, s, s));
                return d;
            };
            if (c == u':') {
                lit.addPath(dot(p + h * 0.32));
                lit.addPath(dot(p + h * 0.68));
            } else {
                lit.addPath(dot(p + h - s / 2));
            }
            x += w + dw * m_spacing;
            continue;
        }

        const QByteArray on = map.value(c.isDigit() ? c : (map.contains(c) ? c : c.toUpper()));
        const qreal T = p + t / 2, B = p + h - t / 2, M = p + h / 2;
        // slant: x' = x + skew * (bottom - y); keep the right edge inside the cell
        const qreal L = x + t / 2, R = x + dw - t / 2 - m_skew * (B - T);
        auto sk = [&](qreal px, qreal py) { return QPointF(px + m_skew * (B + t / 2 - py), py); };

        auto hseg = [&](qreal x0, qreal x1, qreal y) {
            QPainterPath s;
            s.moveTo(sk(x0 + g, y));
            s.lineTo(sk(x0 + g + t / 2, y - t / 2));
            s.lineTo(sk(x1 - g - t / 2, y - t / 2));
            s.lineTo(sk(x1 - g, y));
            s.lineTo(sk(x1 - g - t / 2, y + t / 2));
            s.lineTo(sk(x0 + g + t / 2, y + t / 2));
            s.closeSubpath();
            return s;
        };
        auto vseg = [&](qreal sx, qreal y0, qreal y1) {
            QPainterPath s;
            s.moveTo(sk(sx, y0 + g));
            s.lineTo(sk(sx + t / 2, y0 + g + t / 2));
            s.lineTo(sk(sx + t / 2, y1 - g - t / 2));
            s.lineTo(sk(sx, y1 - g));
            s.lineTo(sk(sx - t / 2, y1 - g - t / 2));
            s.lineTo(sk(sx - t / 2, y0 + g + t / 2));
            s.closeSubpath();
            return s;
        };

        const std::pair<char, QPainterPath> segs[] = {
            {'a', hseg(L, R, T)}, {'b', vseg(R, T, M)}, {'c', vseg(R, M, B)}, {'d', hseg(L, R, B)},
            {'e', vseg(L, M, B)}, {'f', vseg(L, T, M)}, {'g', hseg(L, R, M)},
        };
        for (const auto &[name, path] : segs)
            (on.contains(name) ? lit : unlit).addPath(path);

        x += dw + dw * m_spacing;
    }
}

void SevenSegment::paint(QPainter *painter)
{
    if (width() <= 0 || height() <= 0)
        return;

    QPainterPath lit, unlit;
    lit.setFillRule(Qt::WindingFill);
    buildPaths(lit, unlit);

    painter->setRenderHint(QPainter::Antialiasing);
    painter->setPen(Qt::NoPen);

    QColor off = m_unlit;
    if (!off.isValid()) {
        // a faint wash of the lit colour, so it reads as a ghost on a dark
        // plate and a light one alike
        off = m_color;
        off.setAlphaF(m_color.alphaF() * 0.1);
    }
    painter->setBrush(off);
    painter->drawPath(unlit);

    const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1.0;
    criticality::paintGlow(painter, size(), dpr, m_glow, m_color, m_glowStrength,
                           [&](QPainter &p) { p.fillPath(lit, Qt::white); });

    painter->setBrush(m_color);
    painter->drawPath(lit);
}
