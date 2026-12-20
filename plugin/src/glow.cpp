// plugin/src/glow.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "glow.h"

#include <algorithm>
#include <vector>

namespace criticality {

namespace {

// One box-blur pass along rows (horizontal) or columns, all four channels,
// with a running sum so the cost doesn't depend on the radius.
void boxPass(QImage &img, int r, bool horizontal)
{
    const int w = img.width();
    const int h = img.height();
    const int lines = horizontal ? h : w;
    const int len = horizontal ? w : h;
    const int stride = img.bytesPerLine() / 4;
    auto *bits = reinterpret_cast<QRgb *>(img.bits());
    std::vector<QRgb> line(len);
    const int window = 2 * r + 1;

    for (int l = 0; l < lines; ++l) {
        auto at = [&](int i) -> QRgb & {
            return horizontal ? bits[l * stride + i] : bits[i * stride + l];
        };
        for (int i = 0; i < len; ++i)
            line[i] = at(i);

        int sa = 0, sr = 0, sg = 0, sb = 0;
        auto add = [&](int i, int sign) {
            if (i < 0 || i >= len)
                return;
            const QRgb p = line[i];
            sa += sign * qAlpha(p);
            sr += sign * qRed(p);
            sg += sign * qGreen(p);
            sb += sign * qBlue(p);
        };
        for (int i = -r; i <= r; ++i)
            add(i, 1);
        for (int i = 0; i < len; ++i) {
            at(i) = qRgba(sr / window, sg / window, sb / window, sa / window);
            add(i - r, -1);
            add(i + r + 1, 1);
        }
    }
}

} // namespace

void blurImage(QImage &image, int radius)
{
    if (radius < 1 || image.isNull())
        return;
    if (image.format() != QImage::Format_ARGB32_Premultiplied)
        image = image.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    // three box passes of r/3 approximate a gaussian of roughly radius r
    const int r = std::max(1, radius / 3);
    for (int pass = 0; pass < 3; ++pass) {
        boxPass(image, r, true);
        boxPass(image, r, false);
    }
}

void paintGlow(QPainter *painter, const QSizeF &size, qreal dpr, qreal radius,
               const QColor &colour, qreal strength,
               const std::function<void(QPainter &)> &draw)
{
    if (radius <= 0 || strength <= 0 || size.isEmpty())
        return;

    const qreal pad = radius;
    const QSize px((size.width() + pad * 2) * dpr, (size.height() + pad * 2) * dpr);
    QImage layer(px, QImage::Format_ARGB32_Premultiplied);
    layer.fill(Qt::transparent);
    {
        QPainter p(&layer);
        p.setRenderHint(QPainter::Antialiasing);
        p.scale(dpr, dpr);
        p.translate(pad, pad);
        draw(p);
        // tint everything that was drawn
        p.resetTransform();
        p.setCompositionMode(QPainter::CompositionMode_SourceIn);
        p.fillRect(layer.rect(), colour);
    }
    blurImage(layer, static_cast<int>(radius * dpr));

    painter->save();
    painter->setOpacity(painter->opacity() * std::clamp(strength, 0.0, 1.0));
    // draw the padded layer back at logical size
    painter->drawImage(QRectF(-pad, -pad, size.width() + pad * 2, size.height() + pad * 2), layer);
    // a second, tighter pass makes the bloom read as "hot" near the source
    if (strength > 1.0) {
        painter->setOpacity(painter->opacity() * std::min(1.0, strength - 1.0));
        painter->drawImage(QRectF(-pad, -pad, size.width() + pad * 2, size.height() + pad * 2), layer);
    }
    painter->restore();
}

} // namespace criticality
