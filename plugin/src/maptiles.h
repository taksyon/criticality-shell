// plugin/src/maptiles.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QByteArray>
#include <QColor>
#include <QHash>
#include <QImage>
#include <QList>
#include <QNetworkAccessManager>
#include <QObject>
#include <QString>
#include <QTimer>

class QNetworkReply;

// One tile of the slippy map: the zoom level, and which across and down.
struct TileKey
{
    int z = 0, x = 0, y = 0;
    bool operator==(const TileKey &) const = default;
};
inline size_t qHash(const TileKey &k, size_t seed = 0)
{
    return qHashMulti(seed, k.z, k.x, k.y);
}

// The tiles of the map (internal to MapView): kept in memory while they are
// near the view, on disk under $XDG_CACHE_HOME/criticality/maps, and asked
// of the tile server when neither has them.
//
// The server is somebody else's, given away for nothing, and its rules are
// kept here (operations.osmfoundation.org/policies/tiles): a name of the
// program's own in the User-Agent, two connections at most, only what the
// view wants (what it wants no more is dropped, on its way or not), and what
// came is kept as long as the server says, seven days where it does not,
// and then asked for with "has it changed". Not live, nothing is asked at
// all. A server that refuses, or no network, is left alone for a while,
// longer each time.
//
// Reading, writing, decoding and colouring are done on a worker thread.
class MapTiles : public QObject
{
    Q_OBJECT

public:
    explicit MapTiles(QObject *parent = nullptr);
    ~MapTiles() override;

    // https://host/{z}/{x}/{y}.png; one without the three is no address
    void setSource(const QString &source);
    // the tiles' white and black, or their own colours
    void setInks(const QColor &paper, const QColor &ink, bool plain);
    // the network may be asked
    void setLive(bool live);
    // What the view wants, the first first. The rest is let go.
    void want(const QList<TileKey> &keys);
    // the view is on its way to another level: ask for nothing until it is
    // there
    void hold();
    // bytes the disk may keep (0: the usual)
    void setLimit(qint64 bytes);

    // null: not here (yet)
    const QImage *image(const TileKey &key);
    // it is not to be had: the server has none there
    bool none(const TileKey &key) const;
    // "": all is well; "address": not a tile server's; "offline": no answer;
    // or the number the server refused with
    QString trouble() const { return m_trouble; }
    // asked for and not here yet
    int asking() const { return int(m_replies.size()); }

Q_SIGNALS:
    // a tile came, or came in other colours
    void came();
    void troubleChanged();

private:
    struct Paper
    {
        QByteArray bytes; // the picture as the server sent it
        QByteArray etag;
        QByteArray modified;
        qint64 expires = 0; // s since the epoch
    };
    struct Tile
    {
        Paper paper;
        QImage image;
        int inked = -1;     // the colours it is in (m_inks)
        bool looked = false; // for on disk
        bool busy = false;  // a worker has it
        bool none = false;
        qint64 used = 0;    // when it was last wanted or drawn (m_beat)
        qint64 rest = 0;    // not to be asked for before this (s)
    };
    struct Look
    {
        QColor paper{Qt::black}, ink{Qt::white};
        bool plain = false;
    };

    static QImage picture(const QByteArray &bytes, const Look &look);
    static bool read(const QString &path, Paper *paper);
    static void write(const QString &path, const Paper &paper);
    static void trim(const QString &root, qint64 limit);

    void pump();
    void work(const TileKey &key);
    void worked(const TileKey &key, int turn, int inks, const Paper &paper, const QImage &image);
    void ask(const TileKey &key);
    void answered(const TileKey &key, QNetworkReply *reply);
    void drop(const TileKey &key);
    void dropAll();
    void setTrouble(const QString &trouble);
    void leaveAlone(int seconds);
    void forget();
    void kept(qint64 bytes);
    QString pathOf(const TileKey &key) const;
    bool due(const Tile &tile, qint64 now) const;

    QNetworkAccessManager m_net;
    QHash<TileKey, Tile> m_tiles;
    QHash<TileKey, QNetworkReply *> m_replies;
    QList<TileKey> m_wanted;
    QString m_source, m_root, m_folder;
    QString m_trouble;
    Look m_look;
    int m_inks = 0;
    int m_turn = 0; // the source it is all of
    int m_working = 0;
    qint64 m_beat = 0;
    qint64 m_limit;
    qint64 m_written = 0;
    bool m_live = false;
    QTimer m_hold;  // running: on the way to another level
    QTimer m_again; // running: the server is left alone
    int m_wait = 0;
};
