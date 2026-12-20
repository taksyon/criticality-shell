// plugin/src/glow.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QColor>
#include <QImage>
#include <QPainter>
#include <functional>

namespace criticality {

// In-place approximate gaussian blur: three passes of a separable box blur
// over a premultiplied ARGB image. Good enough for LED bloom and cheap at
// the sizes the bar draws (a few hundred pixels a side).
void blurImage(QImage &image, int radius);

// Paints `draw` (in item coordinates) into an offscreen layer, blurs it and
// composites it onto `painter` tinted with `colour` at `strength`. The layer
// is padded by `radius` so the halo isn't clipped at the item's edge.
// `dpr` is the window's device pixel ratio so the halo stays sharp on HiDPI.
void paintGlow(QPainter *painter, const QSizeF &size, qreal dpr, qreal radius,
               const QColor &colour, qreal strength,
               const std::function<void(QPainter &)> &draw);

} // namespace criticality
