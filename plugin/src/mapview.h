// plugin/src/mapview.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "maptiles.h"

#include <QColor>
#include <QPointF>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

// A slippy map: tiles of a map server (`source`, with {z}, {x} and {y})
// drawn round a place at a zoom, in the scheme's colours (`paper` for the
// map's white, `ink` for its black) or, `plain`, in their own. The tiles
// are MapTiles' (maptiles.h), which asks the server for them, and only
// while `live`.
//
// It draws, and does the sums of the projection (Web Mercator, 256 px to a
// tile, twice as many a level): pan() and zoomTo() move it, pointOf() and
// placeAt() go from a place to a point of the item and back. What follows
// the view in QML reads `step`, which changes with every move. A tile not
// here yet is drawn from the levels over or under it, and with none of
// those as an empty square of a grid.
class MapView : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool live READ live WRITE setLive NOTIFY liveChanged)
    Q_PROPERTY(bool plain READ plain WRITE setPlain NOTIFY looksChanged)
    Q_PROPERTY(QColor paper READ paper WRITE setPaper NOTIFY looksChanged)
    Q_PROPERTY(QColor ink READ ink WRITE setInk NOTIFY looksChanged)
    // the lines of the empty squares
    Q_PROPERTY(QColor line READ line WRITE setLine NOTIFY looksChanged)
    // MB the disk may keep (0: the usual 200)
    Q_PROPERTY(qreal keep READ keep WRITE setKeep NOTIFY keepChanged)

    // what is in the middle, and how near: moved by show(), pan() and zoomTo()
    Q_PROPERTY(qreal latitude READ latitude NOTIFY moved)
    Q_PROPERTY(qreal longitude READ longitude NOTIFY moved)
    Q_PROPERTY(qreal zoom READ zoom NOTIFY moved)
    Q_PROPERTY(int step READ step NOTIFY moved)
    // the farthest out that fills the item, and the nearest there are tiles for
    Q_PROPERTY(qreal least READ least NOTIFY moved)
    Q_PROPERTY(qreal most READ most CONSTANT)
    // on the ground, at the middle
    Q_PROPERTY(qreal metresPerPixel READ metresPerPixel NOTIFY moved)

    // tiles in view that are not here
    Q_PROPERTY(int missing READ missing NOTIFY missingChanged)
    // on the wire now
    Q_PROPERTY(int asking READ asking NOTIFY missingChanged)
    // "" | "address" | "offline" | the number the server refused with
    Q_PROPERTY(QString trouble READ trouble NOTIFY troubleChanged)

public:
    explicit MapView(QQuickItem *parent = nullptr);

    QString source() const { return m_source; }
    void setSource(const QString &source);
    bool live() const { return m_live; }
    void setLive(bool live);
    bool plain() const { return m_plain; }
    void setPlain(bool plain);
    QColor paper() const { return m_paper; }
    void setPaper(const QColor &paper);
    QColor ink() const { return m_ink; }
    void setInk(const QColor &ink);
    QColor line() const { return m_line; }
    void setLine(const QColor &line);
    qreal keep() const { return m_keep; }
    void setKeep(qreal megabytes);

    qreal latitude() const;
    qreal longitude() const;
    qreal zoom() const { return m_zoom; }
    int step() const { return m_step; }
    qreal least() const;
    qreal most() const { return 19; }
    qreal metresPerPixel() const;
    int missing() const { return m_missing; }
    int asking() const { return m_tiles.asking(); }
    QString trouble() const { return m_tiles.trouble(); }

    // that place in the middle, at that zoom
    Q_INVOKABLE void show(qreal latitude, qreal longitude, qreal zoom);
    // the map moved under the item by so many px, as a hand drags it
    Q_INVOKABLE void pan(qreal dx, qreal dy);
    // that zoom, the place at (x, y) staying there
    Q_INVOKABLE void zoomTo(qreal zoom, qreal x, qreal y);
    // where a place is on the item (the nearest, of a world repeated)
    Q_INVOKABLE QPointF pointOf(qreal latitude, qreal longitude) const;
    // the place at a point: x its longitude, y its latitude
    Q_INVOKABLE QPointF placeAt(qreal x, qreal y) const;

Q_SIGNALS:
    void sourceChanged();
    void liveChanged();
    void looksChanged();
    void keepChanged();
    void moved();
    void missingChanged();
    void troubleChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *data) override;
    void updatePolish() override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private:
    // The tiles in view at the level drawn, the left and top ones' numbers
    // (left of 0 and past the last the world is repeated), and where they are.
    struct Sheet
    {
        int z = 0, left = 0, top = 0, right = -1, bottom = -1;
        qreal side = 256, x = 0, y = 0; // a tile's, and tile 0,0's corner
    };
    Sheet sheet() const;
    static TileKey keyAt(int z, int column, int row);

    qreal world() const; // px round the world
    void settle();
    void change();
    void inks();

    MapTiles m_tiles;
    QString m_source;
    bool m_live = false;
    bool m_plain = false;
    QColor m_paper{Qt::black}, m_ink{Qt::white}, m_line{40, 40, 40};
    qreal m_keep = 0;
    // the middle, 0 to 1 across and down the world's square
    qreal m_x = 0.5, m_y = 0.5, m_zoom = 2;
    int m_step = 0;
    int m_missing = 0;
    int m_asking = 0;
};
