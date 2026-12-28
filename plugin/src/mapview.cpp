// plugin/src/mapview.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "mapview.h"

#include <QHash>
#include <QQuickWindow>
#include <QSGImageNode>
#include <QSGRectangleNode>
#include <QSGTexture>
#include <QSet>

#include <algorithm>
#include <cmath>
#include <memory>
#include <numbers>

namespace {

constexpr qreal kTile = 256;
constexpr qreal kRound = 40075016.686; // m round the equator
constexpr int kFarthest = 5; // levels a tile is blown up to stand in for others

// The map's node: the tiles' textures outlive the nodes that show them,
// which are made anew for every frame (a few dozen).
class TileNode : public QSGNode
{
public:
    struct Print
    {
        qint64 picture = 0;
        std::unique_ptr<QSGTexture> texture;
        bool shown = false;
    };
    QHash<TileKey, std::shared_ptr<Print>> prints;

    void clear()
    {
        while (QSGNode *child = firstChild()) {
            removeChildNode(child);
            delete child;
        }
        for (const auto &print : std::as_const(prints))
            print->shown = false;
    }
    void sweep()
    {
        prints.removeIf([](const auto &it) { return !it.value()->shown; });
    }
};

qreal downOf(qreal latitude)
{
    const qreal s = std::sin(std::clamp(latitude, -85.0511, 85.0511) * std::numbers::pi / 180);
    return 0.5 - std::log((1 + s) / (1 - s)) / (4 * std::numbers::pi);
}

} // namespace

MapView::MapView(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    connect(&m_tiles, &MapTiles::came, this, [this] {
        polish();
        update();
    });
    connect(&m_tiles, &MapTiles::troubleChanged, this, [this] {
        polish();
        Q_EMIT troubleChanged();
    });
}

void MapView::setSource(const QString &source)
{
    if (source == m_source)
        return;
    m_source = source;
    m_tiles.setSource(source);
    polish();
    Q_EMIT sourceChanged();
}

void MapView::setLive(bool live)
{
    if (live == m_live)
        return;
    m_live = live;
    m_tiles.setLive(live);
    polish();
    Q_EMIT liveChanged();
}

void MapView::inks()
{
    m_tiles.setInks(m_paper, m_ink, m_plain);
    update();
    Q_EMIT looksChanged();
}

void MapView::setPlain(bool plain)
{
    if (plain == m_plain)
        return;
    m_plain = plain;
    inks();
}

void MapView::setPaper(const QColor &paper)
{
    if (paper == m_paper)
        return;
    m_paper = paper;
    inks();
}

void MapView::setInk(const QColor &ink)
{
    if (ink == m_ink)
        return;
    m_ink = ink;
    inks();
}

void MapView::setLine(const QColor &line)
{
    if (line == m_line)
        return;
    m_line = line;
    inks();
}

void MapView::setKeep(qreal megabytes)
{
    if (megabytes == m_keep)
        return;
    m_keep = megabytes;
    m_tiles.setLimit(qint64(megabytes * 1024 * 1024));
    Q_EMIT keepChanged();
}

// ---- where it is ---------------------------------------------------------

qreal MapView::world() const
{
    return kTile * std::exp2(m_zoom);
}

qreal MapView::latitude() const
{
    return std::atan(std::sinh(std::numbers::pi * (1 - 2 * m_y))) * 180 / std::numbers::pi;
}

qreal MapView::longitude() const
{
    return m_x * 360 - 180;
}

qreal MapView::least() const
{
    return std::clamp(std::log2(std::max<qreal>(1, height()) / kTile), 1.0, most());
}

qreal MapView::metresPerPixel() const
{
    return kRound * std::cos(latitude() * std::numbers::pi / 180) / world();
}

// Round the world sideways; the poles stay at the item's edges.
void MapView::settle()
{
    m_zoom = std::clamp(m_zoom, least(), most());
    m_x -= std::floor(m_x);
    const qreal half = std::min(0.5, height() / 2 / world());
    m_y = std::clamp(m_y, half, 1 - half);
}

void MapView::change()
{
    settle();
    ++m_step;
    polish();
    update();
    Q_EMIT moved();
}

void MapView::show(qreal latitude, qreal longitude, qreal zoom)
{
    if (!std::isfinite(latitude) || !std::isfinite(longitude) || !std::isfinite(zoom))
        return;
    m_x = longitude / 360 + 0.5;
    m_y = downOf(latitude);
    m_zoom = zoom;
    change();
}

void MapView::pan(qreal dx, qreal dy)
{
    if (!std::isfinite(dx) || !std::isfinite(dy) || (dx == 0 && dy == 0))
        return;
    m_x -= dx / world();
    m_y -= dy / world();
    change();
}

void MapView::zoomTo(qreal zoom, qreal x, qreal y)
{
    zoom = std::clamp(zoom, least(), most());
    if (!std::isfinite(zoom) || !std::isfinite(x) || !std::isfinite(y) || zoom == m_zoom)
        return;
    x -= width() / 2;
    y -= height() / 2;
    const qreal before = world();
    if (std::lround(zoom) != std::lround(m_zoom))
        m_tiles.hold();
    m_zoom = zoom;
    m_x += x / before - x / world();
    m_y += y / before - y / world();
    change();
}

QPointF MapView::pointOf(qreal latitude, qreal longitude) const
{
    qreal across = longitude / 360 + 0.5 - m_x;
    across -= std::round(across);
    return {width() / 2 + across * world(), height() / 2 + (downOf(latitude) - m_y) * world()};
}

QPointF MapView::placeAt(qreal x, qreal y) const
{
    qreal across = m_x + (x - width() / 2) / world();
    across -= std::floor(across);
    const qreal down = std::clamp(m_y + (y - height() / 2) / world(), 0.0, 1.0);
    return {across * 360 - 180, std::atan(std::sinh(std::numbers::pi * (1 - 2 * down))) * 180 / std::numbers::pi};
}

void MapView::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickItem::geometryChange(now, before);
    if (now.size() != before.size())
        change();
}

void MapView::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickItem::itemChange(change, value);
    if (change == ItemVisibleHasChanged && value.boolValue)
        polish();
}

// ---- the tiles -----------------------------------------------------------

MapView::Sheet MapView::sheet() const
{
    Sheet s;
    s.z = std::clamp(int(std::lround(m_zoom)), 0, int(most()));
    const int n = 1 << s.z;
    s.side = world() / n;
    // (whole pixels at rest on a level, so that the tiles are as sharp as
    // they were drawn)
    const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1;
    const auto snapped = [&](qreal v) { return m_zoom == s.z ? std::round(v * dpr) / dpr : v; };
    s.x = snapped(width() / 2 - m_x * world());
    s.y = snapped(height() / 2 - m_y * world());
    if (width() <= 0 || height() <= 0)
        return s;
    s.left = int(std::floor(-s.x / s.side));
    s.right = int(std::ceil((width() - s.x) / s.side)) - 1;
    s.top = std::max(0, int(std::floor(-s.y / s.side)));
    s.bottom = std::min(n - 1, int(std::ceil((height() - s.y) / s.side)) - 1);
    return s;
}

TileKey MapView::keyAt(int z, int column, int row)
{
    const int n = 1 << z;
    return {z, ((column % n) + n) % n, row};
}

// Say which tiles are wanted: those in view, from the middle out, then the
// ring round them (never more: the server's rules).
void MapView::updatePolish()
{
    if (!isVisible())
        return;
    const Sheet s = sheet();
    const int n = 1 << s.z;
    struct Spot
    {
        bool ring;
        qreal far;
        TileKey key;
    };
    QList<Spot> spots;
    for (int row = std::max(0, s.top - 1); row <= std::min(n - 1, s.bottom + 1) && s.right >= s.left; ++row) {
        for (int column = s.left - 1; column <= s.right + 1; ++column) {
            const bool ring = row < s.top || row > s.bottom || column < s.left || column > s.right;
            const qreal dx = s.x + (column + 0.5) * s.side - width() / 2, dy = s.y + (row + 0.5) * s.side - height() / 2;
            spots.append({ring, dx * dx + dy * dy, keyAt(s.z, column, row)});
        }
    }
    std::stable_sort(spots.begin(), spots.end(), [](const Spot &a, const Spot &b) { return a.ring != b.ring ? b.ring : a.far < b.far; });
    QList<TileKey> keys;
    QSet<TileKey> seen;
    for (const Spot &spot : std::as_const(spots)) {
        if (!seen.contains(spot.key)) {
            seen.insert(spot.key);
            keys.append(spot.key);
        }
    }
    m_tiles.want(keys);

    int missing = 0;
    for (const Spot &spot : std::as_const(spots)) {
        if (!spot.ring && !m_tiles.image(spot.key) && !m_tiles.none(spot.key))
            ++missing;
    }
    if (missing != m_missing || m_tiles.asking() != m_asking) {
        m_missing = missing;
        m_asking = m_tiles.asking();
        Q_EMIT missingChanged();
    }
}

QSGNode *MapView::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<TileNode *>(old);
    if (!node)
        node = new TileNode;
    node->clear();

    const auto block = [&](const QRectF &rect, const QColor &colour) {
        QSGRectangleNode *it = window()->createRectangleNode();
        it->setRect(rect);
        it->setColor(colour);
        node->appendChildNode(it);
    };
    // `part` of a tile, on the item at `rect`
    const auto print = [&](const TileKey &key, const QImage &image, const QRectF &rect, const QRectF &part) {
        auto &held = node->prints[key];
        if (!held)
            held = std::make_shared<TileNode::Print>();
        if (!held->texture || held->picture != image.cacheKey()) {
            held->texture.reset(window()->createTextureFromImage(image, QQuickWindow::TextureIsOpaque));
            held->picture = image.cacheKey();
        }
        held->shown = true;
        QSGImageNode *it = window()->createImageNode();
        it->setTexture(held->texture.get());
        it->setOwnsTexture(false);
        it->setFiltering(QSGTexture::Linear);
        it->setRect(rect);
        it->setSourceRect(QRectF(part.x() * image.width(), part.y() * image.height(), part.width() * image.width(), part.height() * image.height()));
        node->appendChildNode(it);
    };

    block(QRectF(0, 0, width(), height()), m_plain ? QColor(0xdd, 0xdd, 0xdd) : m_paper);
    const Sheet s = sheet();
    const QRectF whole(0, 0, 1, 1);
    for (int row = s.top; row <= s.bottom; ++row) {
        for (int column = s.left; column <= s.right; ++column) {
            const qreal x0 = s.x + column * s.side, x1 = s.x + (column + 1) * s.side;
            const qreal y0 = s.y + row * s.side, y1 = s.y + (row + 1) * s.side;
            const TileKey key = keyAt(s.z, column, row);
            if (const QImage *image = m_tiles.image(key)) {
                print(key, *image, QRectF(QPointF(x0, y0), QPointF(x1, y1)), whole);
                continue;
            }
            // the square, the nearest level over it, and the one under
            const QColor line = m_plain ? QColor(0xc4, 0xc4, 0xc4) : m_line;
            block(QRectF(x0, y0, s.side, 1), line);
            block(QRectF(x0, y0, 1, s.side), line);
            for (int up = 1; up <= std::min(s.z, kFarthest); ++up) {
                const TileKey over{s.z - up, key.x >> up, key.y >> up};
                const QImage *image = m_tiles.image(over);
                if (!image)
                    continue;
                const qreal part = 1.0 / (1 << up);
                print(over, *image, QRectF(QPointF(x0, y0), QPointF(x1, y1)),
                      QRectF((key.x - (over.x << up)) * part, (key.y - (over.y << up)) * part, part, part));
                break;
            }
            if (s.z >= int(most()))
                continue;
            for (int i = 0; i < 4; ++i) {
                const TileKey under{s.z + 1, key.x * 2 + i % 2, key.y * 2 + i / 2};
                const QImage *image = m_tiles.image(under);
                if (!image)
                    continue;
                const qreal h = s.side / 2;
                print(under, *image, QRectF(x0 + (i % 2) * h, y0 + (i / 2) * h, h, h), whole);
            }
        }
    }
    node->sweep();
    return node;
}
