// plugin/src/maptiles.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "maptiles.h"

#include "fileutil.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QDataStream>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QHttp1Configuration>
#include <QImageReader>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QThreadPool>
#include <QUrl>

#include <algorithm>
#include <array>
#include <cmath>

namespace {

constexpr int kConnections = 2;
constexpr int kWorkers = 3;
constexpr int kHoldMs = 160;
constexpr int kInMemory = 220;
constexpr qint64 kLargest = 4 * 1024 * 1024; // of one tile
constexpr qint64 kOnDisk = 200LL * 1024 * 1024;
constexpr qint64 kUnsaid = 7 * 24 * 3600; // kept where the server says nothing
constexpr qint64 kLongest = 366LL * 24 * 3600;
constexpr quint32 kMagic = 0x43544c31; // a kept tile's first word

qint64 nowSecs()
{
    return QDateTime::currentSecsSinceEpoch();
}

// until when an answer holds, by its own words
qint64 holdsUntil(const QNetworkReply *reply, bool *keep)
{
    const qint64 now = nowSecs();
    *keep = true;
    const QByteArray said = reply->rawHeader("Cache-Control").toLower();
    qint64 age = -1;
    for (const QByteArray &part : said.split(',')) {
        const QByteArray word = part.trimmed();
        if (word == "no-store")
            *keep = false;
        else if (word == "no-cache")
            age = 0;
        else if (word.startsWith("max-age=") && age != 0) {
            bool ok = false;
            const qint64 n = word.mid(8).toLongLong(&ok);
            if (ok)
                age = std::clamp<qint64>(n - std::max<qint64>(0, reply->rawHeader("Age").toLongLong()), 0, kLongest);
        }
    }
    if (age >= 0)
        return now + age;
    if (const QByteArray expires = reply->rawHeader("Expires"); !expires.isEmpty()) {
        // (by the server's own clock; one that is no date is one gone by)
        const QDateTime until = QDateTime::fromString(QString::fromLatin1(expires), Qt::RFC2822Date);
        const QDateTime date = QDateTime::fromString(QString::fromLatin1(reply->rawHeader("Date")), Qt::RFC2822Date);
        if (!until.isValid())
            return now;
        return now + std::clamp<qint64>(until.toSecsSinceEpoch() - (date.isValid() ? date.toSecsSinceEpoch() : now), 0, kLongest);
    }
    return now + kUnsaid;
}

} // namespace

MapTiles::MapTiles(QObject *parent)
    : QObject(parent)
    , m_root(QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + QStringLiteral("/criticality/maps"))
    , m_limit(kOnDisk)
{
    m_hold.setSingleShot(true);
    m_hold.setInterval(kHoldMs);
    connect(&m_hold, &QTimer::timeout, this, &MapTiles::pump);
    m_again.setSingleShot(true);
    connect(&m_again, &QTimer::timeout, this, &MapTiles::pump);
    // (what an earlier run left over the limit)
    kept(m_limit);
}

MapTiles::~MapTiles()
{
    dropAll();
}

void MapTiles::setSource(const QString &source)
{
    if (source == m_source)
        return;
    m_source = source;
    forget();
    const QUrl url(QString(source).replace(QLatin1String("{z}"), QLatin1String("0")).replace(QLatin1String("{x}"), QLatin1String("0")).replace(QLatin1String("{y}"), QLatin1String("0")));
    const bool good = source.contains(QLatin1String("{z}")) && source.contains(QLatin1String("{x}")) && source.contains(QLatin1String("{y}"))
        && url.isValid() && !url.host().isEmpty() && (url.scheme() == QLatin1String("https") || url.scheme() == QLatin1String("http"));
    // (a folder a server: another's tiles are other pictures)
    m_folder = good ? m_root + QLatin1Char('/') + QString::fromLatin1(QCryptographicHash::hash(source.toUtf8(), QCryptographicHash::Sha1).toHex().left(12)) : QString();
    setTrouble(good ? QString() : QStringLiteral("address"));
}

void MapTiles::setInks(const QColor &paper, const QColor &ink, bool plain)
{
    if (m_look.plain == plain && (plain || (m_look.paper == paper && m_look.ink == ink)))
        return;
    m_look = {paper, ink, plain};
    ++m_inks;
    // Those in view are shown as they were until they come in the new
    // colours; the rest are coloured again when they are wanted.
    const QSet<TileKey> wanted(m_wanted.cbegin(), m_wanted.cend());
    for (auto it = m_tiles.begin(); it != m_tiles.end(); ++it) {
        if (!wanted.contains(it.key()))
            it->image = {};
    }
    pump();
}

void MapTiles::setLive(bool live)
{
    if (m_live == live)
        return;
    m_live = live;
    if (!live) {
        dropAll();
        return;
    }
    // (somebody looks: the network may be back. A server that refused is
    // left alone for its time all the same)
    if (m_trouble == QLatin1String("offline"))
        m_again.stop();
    m_wait = 0;
    pump();
}

void MapTiles::setLimit(qint64 bytes)
{
    m_limit = bytes > 0 ? bytes : kOnDisk;
    kept(m_limit);
}

void MapTiles::hold()
{
    m_hold.start();
}

const QImage *MapTiles::image(const TileKey &key)
{
    const auto it = m_tiles.find(key);
    if (it == m_tiles.end() || it->image.isNull())
        return nullptr;
    it->used = m_beat;
    return &it->image;
}

bool MapTiles::none(const TileKey &key) const
{
    const auto it = m_tiles.constFind(key);
    return it != m_tiles.cend() && it->none && it->image.isNull();
}

void MapTiles::want(const QList<TileKey> &keys)
{
    ++m_beat;
    if (keys != m_wanted) {
        m_wanted = keys;
        const QSet<TileKey> wanted(keys.cbegin(), keys.cend());
        const auto asked = m_replies.keys();
        for (const TileKey &key : asked) {
            if (!wanted.contains(key))
                drop(key);
        }
        for (const TileKey &key : keys) {
            if (const auto it = m_tiles.find(key); it != m_tiles.end())
                it->used = m_beat;
        }
        // what has not been wanted for longest goes first
        if (m_tiles.size() > kInMemory + keys.size()) {
            QList<std::pair<qint64, TileKey>> old;
            for (auto it = m_tiles.cbegin(); it != m_tiles.cend(); ++it) {
                if (!it->busy && !wanted.contains(it.key()))
                    old.append({it->used, it.key()});
            }
            std::sort(old.begin(), old.end(), [](const auto &a, const auto &b) { return a.first < b.first; });
            for (qsizetype i = 0; i < old.size() && m_tiles.size() > kInMemory; ++i)
                m_tiles.remove(old[i].second);
        }
    }
    pump();
}

// to be asked for: not here, or older than the server said it would hold
bool MapTiles::due(const Tile &tile, qint64 now) const
{
    return tile.looked && !tile.busy && tile.rest <= now && (tile.paper.bytes.isEmpty() || tile.paper.expires <= now);
}

void MapTiles::pump()
{
    if (m_folder.isEmpty())
        return;
    for (const TileKey &key : std::as_const(m_wanted)) {
        if (m_working >= kWorkers)
            break;
        Tile &tile = m_tiles[key];
        if (tile.used == 0)
            tile.used = m_beat;
        if (!tile.busy && (!tile.looked || (tile.inked != m_inks && !tile.paper.bytes.isEmpty())))
            work(key);
    }
    if (!m_live || m_hold.isActive() || m_again.isActive())
        return;
    const qint64 now = nowSecs();
    for (const TileKey &key : std::as_const(m_wanted)) {
        if (m_replies.size() >= kConnections)
            break;
        const auto it = m_tiles.constFind(key);
        if (it != m_tiles.cend() && !m_replies.contains(key) && due(*it, now))
            ask(key);
    }
}

// Have a worker read the tile from disk, or put the one here in the colours
// of now.
void MapTiles::work(const TileKey &key)
{
    Tile &tile = m_tiles[key];
    tile.busy = true;
    ++m_working;
    const QPointer<MapTiles> self(this);
    fileutil::pool()->start([self, key, path = pathOf(key), turn = m_turn, inks = m_inks, look = m_look, paper = tile.paper]() mutable {
        const bool there = !paper.bytes.isEmpty() || read(path, &paper);
        const QImage image = there ? picture(paper.bytes, look) : QImage();
        fileutil::post([self, key, turn, inks, paper, image] {
            if (self)
                self->worked(key, turn, inks, paper, image);
        });
    });
}

void MapTiles::worked(const TileKey &key, int turn, int inks, const Paper &paper, const QImage &image)
{
    --m_working;
    if (turn == m_turn) {
        Tile &tile = m_tiles[key];
        tile.busy = false;
        tile.looked = true;
        if (!image.isNull()) {
            tile.paper = paper;
            tile.image = image;
            tile.inked = inks;
            tile.none = false;
        } else if (!paper.bytes.isEmpty()) {
            // (no picture: one from the disk is asked for now, one the
            // server sent again after its rest)
            tile.paper = {};
        }
        if (!image.isNull())
            Q_EMIT came();
    }
    pump();
}

void MapTiles::ask(const TileKey &key)
{
    const Tile &tile = m_tiles[key];
    QString address = m_source;
    address.replace(QLatin1String("{z}"), QString::number(key.z)).replace(QLatin1String("{x}"), QString::number(key.x)).replace(QLatin1String("{y}"), QString::number(key.y));
    QNetworkRequest request{QUrl(address)};
    // A name of its own, as the server's rules want (Qt's is turned away),
    // which says nothing of who or where you are.
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("desktop-map-viewer/1.0"));
    request.setRawHeader("Accept", "image/png,image/*;q=0.8");
    if (!tile.paper.bytes.isEmpty()) {
        if (!tile.paper.etag.isEmpty())
            request.setRawHeader("If-None-Match", tile.paper.etag);
        else if (!tile.paper.modified.isEmpty())
            request.setRawHeader("If-Modified-Since", tile.paper.modified);
    }
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    request.setTransferTimeout(20000);
    QHttp1Configuration wires;
    wires.setNumberOfConnectionsPerHost(kConnections);
    request.setHttp1Configuration(wires);

    QNetworkReply *reply = m_net.get(request);
    m_replies.insert(key, reply);
    connect(reply, &QNetworkReply::downloadProgress, this, [reply](qint64 got, qint64 all) {
        if (std::max(got, all) > kLargest)
            reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, key, reply] { answered(key, reply); });
}

void MapTiles::answered(const TileKey &key, QNetworkReply *reply)
{
    reply->deleteLater();
    m_replies.remove(key);
    Tile &tile = m_tiles[key];
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const qint64 now = nowSecs();
    bool keep = true;

    if (status == 0) {
        // no answer: not this tile's fault, so all of them wait
        setTrouble(QStringLiteral("offline"));
        leaveAlone(0);
        return;
    }
    if (status == 304 && !tile.paper.bytes.isEmpty()) {
        tile.paper.expires = holdsUntil(reply, &keep);
        // (one that holds for no time is good for now all the same)
        tile.rest = now + 600;
        if (keep) {
            fileutil::pool()->start([path = pathOf(key), paper = tile.paper] { write(path, paper); });
            kept(tile.paper.bytes.size());
        }
    } else if (status == 200 && reply->error() == QNetworkReply::NoError) {
        Paper paper;
        paper.bytes = reply->readAll();
        paper.etag = reply->rawHeader("ETag").left(256);
        paper.modified = reply->rawHeader("Last-Modified").left(64);
        paper.expires = holdsUntil(reply, &keep);
        tile.rest = now + 600;
        tile.busy = true;
        ++m_working;
        const QPointer<MapTiles> self(this);
        fileutil::pool()->start([self, key, path = keep ? pathOf(key) : QString(), turn = m_turn, inks = m_inks, look = m_look, paper] {
            const QImage image = picture(paper.bytes, look);
            fileutil::post([self, key, turn, inks, paper, image] {
                if (self)
                    self->worked(key, turn, inks, paper, image);
            });
            if (!image.isNull() && !path.isEmpty())
                write(path, paper);
        });
        if (keep)
            kept(paper.bytes.size());
    } else if (status == 404 || status == 410 || status == 204) {
        tile.none = tile.image.isNull();
        tile.rest = now + 24 * 3600;
        Q_EMIT came();
    } else if (status == 200) {
        // cut off on its way, or too large to be a tile
        tile.rest = now + 60;
    } else {
        // refused, too many, out of order: the server is left alone
        tile.rest = now + 60;
        setTrouble(QString::number(status));
        leaveAlone(int(std::clamp<qint64>(reply->rawHeader("Retry-After").toLongLong(), 60, 3600)));
        return;
    }
    m_wait = 0;
    setTrouble(QString());
    pump();
}

// Not wanted any more: off the wire.
void MapTiles::drop(const TileKey &key)
{
    QNetworkReply *reply = m_replies.take(key);
    if (!reply)
        return;
    disconnect(reply, nullptr, this, nullptr);
    reply->abort();
    reply->deleteLater();
}

void MapTiles::dropAll()
{
    const auto asked = m_replies.keys();
    for (const TileKey &key : asked)
        drop(key);
}

void MapTiles::setTrouble(const QString &trouble)
{
    if (trouble == m_trouble)
        return;
    m_trouble = trouble;
    Q_EMIT troubleChanged();
}

// Ask nothing for so long (0: twice as long as the last time, 5 s to 80 s).
void MapTiles::leaveAlone(int seconds)
{
    dropAll();
    m_wait = seconds > 0 ? 0 : std::clamp(m_wait * 2, 5, 80);
    m_again.start((seconds > 0 ? seconds : m_wait) * 1000);
}

void MapTiles::forget()
{
    dropAll();
    m_tiles.clear();
    m_again.stop();
    m_wait = 0;
    ++m_turn;
    Q_EMIT came();
}

QString MapTiles::pathOf(const TileKey &key) const
{
    return m_folder + QStringLiteral("/%1/%2/%3.tile").arg(key.z).arg(key.x).arg(key.y);
}

// So much was written: look now and then whether it is too much.
void MapTiles::kept(qint64 bytes)
{
    m_written += bytes;
    if (m_written < m_limit / 10)
        return;
    m_written = 0;
    fileutil::pool()->start([root = m_root, limit = m_limit] { trim(root, limit); });
}

// ---- on a worker thread ------------------------------------------------

// The tile's picture, in the scheme's colours or its own.
//
// The map is printed on white: its lightness is laid on the way from the
// scheme's ground (white) to its text (black), and its colour goes on top as
// it was, a little less of it, so water stays blue and a motorway red.
QImage MapTiles::picture(const QByteArray &bytes, const Look &look)
{
    QBuffer from;
    from.setData(bytes);
    from.open(QIODevice::ReadOnly);
    QImageReader reader(&from);
    const QByteArray kind = reader.format();
    if (kind != "png" && kind != "jpeg" && kind != "webp")
        return {};
    const QSize size = reader.size();
    if (!size.isValid() || size.width() > 1024 || size.height() > 1024)
        return {};
    QImage image = reader.read().convertToFormat(QImage::Format_RGB32);
    if (image.isNull() || look.plain)
        return image;

    std::array<std::array<int, 3>, 256> ramp;
    const int paper[3] = {look.paper.red(), look.paper.green(), look.paper.blue()};
    const int ink[3] = {look.ink.red(), look.ink.green(), look.ink.blue()};
    for (int light = 0; light < 256; ++light) {
        const double t = std::min(1.0, 1.1 * std::pow(1 - light / 255.0, 0.95));
        for (int c = 0; c < 3; ++c)
            ramp[light][c] = int(std::lround(paper[c] + (ink[c] - paper[c]) * t));
    }
    for (int y = 0; y < image.height(); ++y) {
        QRgb *line = reinterpret_cast<QRgb *>(image.scanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            const int r = qRed(line[x]), g = qGreen(line[x]), b = qBlue(line[x]);
            const int light = (r * 54 + g * 183 + b * 19) >> 8;
            const auto &base = ramp[light];
            const auto tone = [&](int c, int own) { return std::clamp(base[c] + (own - light) * 7 / 10, 0, 255); };
            line[x] = qRgb(tone(0, r), tone(1, g), tone(2, b));
        }
    }
    return image;
}

bool MapTiles::read(const QString &path, Paper *paper)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly) || file.size() > kLargest + 4096)
        return false;
    QDataStream in(&file);
    in.setVersion(QDataStream::Qt_6_0);
    quint32 magic = 0;
    in >> magic;
    if (magic != kMagic)
        return false;
    Paper got;
    in >> got.expires >> got.etag >> got.modified >> got.bytes;
    if (in.status() != QDataStream::Ok || got.bytes.isEmpty())
        return false;
    *paper = got;
    // used today: the trim takes the oldest first
    const QDateTime now = QDateTime::currentDateTimeUtc();
    if (file.fileTime(QFileDevice::FileModificationTime).secsTo(now) > 24 * 3600) {
        QFile touched(path);
        if (touched.open(QIODevice::ReadWrite))
            touched.setFileTime(now, QFileDevice::FileModificationTime);
    }
    return true;
}

void MapTiles::write(const QString &path, const Paper &paper)
{
    QDir().mkpath(QFileInfo(path).path());
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly))
        return;
    QDataStream out(&file);
    out.setVersion(QDataStream::Qt_6_0);
    out << kMagic << paper.expires << paper.etag << paper.modified << paper.bytes;
    file.commit();
}

// Over the limit, the tiles longest unused go, down to four fifths of it.
void MapTiles::trim(const QString &root, qint64 limit)
{
    // (where you looked is nobody else's business)
    QDir().mkpath(root);
    QFile::setPermissions(root, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    struct Kept
    {
        qint64 used, size;
        QString path;
    };
    QList<Kept> all;
    qint64 sum = 0;
    QDirIterator it(root, {QStringLiteral("*.tile")}, QDir::Files | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QFileInfo info = it.nextFileInfo();
        all.append({info.lastModified().toMSecsSinceEpoch(), info.size(), info.filePath()});
        sum += info.size();
    }
    if (sum <= limit)
        return;
    std::sort(all.begin(), all.end(), [](const Kept &a, const Kept &b) { return a.used < b.used; });
    for (const Kept &one : std::as_const(all)) {
        if (sum <= limit / 5 * 4)
            break;
        if (QFile::remove(one.path))
            sum -= one.size;
    }
}
