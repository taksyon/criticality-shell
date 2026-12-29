// plugin/src/shotstore.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "shotstore.h"

#include <QBuffer>
#include <QColorSpace>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QImageWriter>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QProcess>
#include <QRandomGenerator>
#include <QThreadPool>

#include <algorithm>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>

namespace {

const QString kTemporary = QStringLiteral(".shiftlog-sync.");
constexpr qint64 kLargest = 256LL * 1024 * 1024;

QThreadPool *shotPool()
{
    static QThreadPool *p = [] {
        auto *made = new QThreadPool(qApp);
        // one at a time: a first run may have a few years of pictures
        // before it (and it steps back for the rest: stepBack())
        made->setMaxThreadCount(1);
        made->setExpiryTimeout(10000);
        QObject::connect(qApp, &QCoreApplication::aboutToQuit, qApp, [made] {
            made->clear();
            made->waitForDone(1500);
        });
        return made;
    }();
    return p;
}

// The thread it is called on behind everything else the machine does. (Of a
// QThread's own priorities Linux takes no notice.)
void stepBack()
{
    ::setpriority(PRIO_PROCESS, id_t(::gettid()), 15);
}

// (never through a link, and never a pipe: whatever opens one hangs)
bool isPlain(const QString &path, struct stat *st = nullptr)
{
    struct stat own;
    if (!st)
        st = &own;
    return ::lstat(QFile::encodeName(path).constData(), st) == 0 && S_ISREG(st->st_mode);
}

// a name an order may give: no path in it, not hidden
bool isShotName(const QString &name)
{
    if (name.isEmpty() || !(name[0].isLetterOrNumber() && name[0].unicode() < 128))
        return false;
    for (const QChar c : name) {
        const bool fine = c.unicode() < 128 && (c.isLetterOrNumber() || c == u'_' || c == u'.' || c == u'-');
        if (!fine)
            return false;
    }
    return true;
}

QString webpName(const QString &name)
{
    const qsizetype dot = name.lastIndexOf(u'.');
    return (dot > 0 ? name.left(dot) : name) + QStringLiteral(".webp");
}

bool readWhole(const QString &path, QByteArray *out)
{
    if (!isPlain(path))
        return false;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly) || f.size() > kLargest)
        return false;
    *out = f.readAll();
    return f.error() == QFileDevice::NoError && out->size() == f.size();
}

bool syncPath(const QString &path, int flags)
{
    const int fd = ::open(QFile::encodeName(path).constData(), flags | O_CLOEXEC);
    if (fd < 0)
        return false;
    const bool fine = ::fsync(fd) == 0;
    ::close(fd);
    return fine;
}

// ---- WebP -------------------------------------------------------------------

QImage decoded(const QByteArray &bytes)
{
    QBuffer b;
    b.setData(bytes);
    b.open(QIODevice::ReadOnly);
    QImageReader reader(&b);
    // (a photograph taken on its side)
    reader.setAutoTransform(true);
    return reader.read();
}

QByteArray encoded(const QImage &image, int quality)
{
    QByteArray out;
    QBuffer b(&out);
    b.open(QIODevice::WriteOnly);
    QImageWriter writer(&b, "webp");
    writer.setQuality(quality);
    return writer.write(image) ? out : QByteArray();
}

// The same picture: to the pixel, or (`near`) as close as a lossy one comes.
// What is wholly transparent has no colour to keep.
bool samePicture(const QImage &a, const QImage &b, bool near)
{
    if (a.isNull() || a.size() != b.size())
        return false;
    const QImage x = a.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    const QImage y = b.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    quint64 off = 0;
    for (int row = 0; row < x.height(); ++row) {
        const auto *p = reinterpret_cast<const QRgb *>(x.constScanLine(row));
        const auto *q = reinterpret_cast<const QRgb *>(y.constScanLine(row));
        for (int i = 0; i < x.width(); ++i) {
            if (p[i] == q[i])
                continue;
            if (!near)
                return false;
            off += quint64(std::abs(qRed(p[i]) - qRed(q[i])) + std::abs(qGreen(p[i]) - qGreen(q[i]))
                           + std::abs(qBlue(p[i]) - qBlue(q[i])) + std::abs(qAlpha(p[i]) - qAlpha(q[i])));
        }
    }
    // (12 levels a channel on the average: quality 80 is off by 2 to 4)
    return off <= quint64(x.width()) * quint64(x.height()) * 4 * 12;
}

// what the picture is, by its first bytes
QByteArray formatOf(const QByteArray &bytes)
{
    QBuffer b;
    b.setData(bytes);
    b.open(QIODevice::ReadOnly);
    return QImageReader(&b).format();
}

// more than the 8 bits a colour that a WebP has room for
bool isDeep(const QImage &image)
{
    return image.format() == QImage::Format_Grayscale16 || image.pixelFormat().redSize() > 8;
}

// a picture's bytes as WebP, proven to hold it; empty when they are better
// left as they are
QByteArray asWebp(const QByteArray &bytes)
{
    // (asked before it is decoded: with no shared folder every start comes
    // by all the WebPs there are)
    const QByteArray format = formatOf(bytes);
    if (format.isEmpty() || format == "gif" || format == "webp")
        return {};
    // (an animated PNG, of which only the first picture would be left)
    if (format == "png" && bytes.first(std::max<qsizetype>(bytes.indexOf("IDAT"), 0)).contains("acTL"))
        return {};
    QImage image = decoded(bytes);
    if (image.isNull() || isDeep(image))
        return {};
    // (a profile that says nothing is a few hundred bytes in each file)
    if (image.colorSpace() == QColorSpace(QColorSpace::SRgb))
        image.setColorSpace({});
    image = image.convertToFormat(image.hasAlphaChannel() ? QImage::Format_ARGB32 : QImage::Format_RGB32);

    const bool lostSome = format == "jpeg";
    QByteArray best = lostSome ? QByteArray() : encoded(image, 100);
    bool lossy = false;
    const QByteArray smaller = encoded(image, 80);
    if (!smaller.isEmpty() && (best.isEmpty() || smaller.size() * 2 < best.size())) {
        best = smaller;
        lossy = true;
    }
    if (best.isEmpty() || best.size() >= (lostSome ? bytes.size() / 2 : bytes.size()))
        return {};
    if (!samePicture(image, decoded(best), lossy))
        return {};
    return best;
}

// ---- a file put in its place ------------------------------------------------

enum class Put { Done, Before, Taken, Failed };

// `bytes` as `folder`/`name`, never over a file that is there: Done when it
// is there whole, Before when it was already, Taken when another is
Put put(const QByteArray &bytes, const QString &top, const QString &folder, const QString &name, QString *why)
{
    const QString to = folder + u'/' + name;
    const auto there = [&] {
        QByteArray has;
        return readWhole(to, &has) && has == bytes;
    };
    if (QFileInfo(to).isSymLink() || QFileInfo::exists(to))
        return there() ? Put::Before : Put::Taken;

    // (one name for each picture: a run cut off leaves one file to be
    // written over by the next, not one more each time)
    const QString temp = top + u'/' + kTemporary + name;
    QFile f(temp);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        *why = QStringLiteral("can't write in %1: %2").arg(top, f.errorString());
        return Put::Failed;
    }
    const bool wrote = f.write(bytes) == bytes.size() && f.flush() && ::fsync(f.handle()) == 0;
    *why = wrote ? QString() : QStringLiteral("can't write in %1: %2").arg(top, f.errorString());
    f.close();
    QByteArray back;
    if (wrote && (!readWhole(temp, &back) || back != bytes))
        *why = QStringLiteral("what was written in %1 reads back differently").arg(top);
    if (!why->isEmpty()) {
        QFile::remove(temp);
        return Put::Failed;
    }
    const QByteArray a = QFile::encodeName(temp), b = QFile::encodeName(to);
    int err = ::renameat2(AT_FDCWD, a.constData(), AT_FDCWD, b.constData(), RENAME_NOREPLACE) == 0 ? 0 : errno;
    // (a filesystem that has no such rename: looked at again, then moved)
    if ((err == EINVAL || err == ENOSYS) && !QFileInfo::exists(to))
        err = ::rename(a.constData(), b.constData()) == 0 ? 0 : errno;
    if (err != 0) {
        QFile::remove(temp);
        if (err == EEXIST)
            return there() ? Put::Before : Put::Taken;
        *why = QStringLiteral("can't put %1 in %2: %3").arg(name, folder, qt_error_string(err));
        return Put::Failed;
    }
    syncPath(folder, O_RDONLY | O_DIRECTORY);
    return there() ? Put::Done : Put::Failed;
}

// ---- who names what ---------------------------------------------------------

struct Names
{
    bool ok = false;
    bool missing = false;
    // it says what its archive holds as well
    bool whole = false;
    // when it was written, ms
    qint64 at = 0;
    QSet<QString> names;
};

// the pictures a log (or an archive) names
Names namesIn(const QString &path)
{
    Names out;
    out.missing = !QFileInfo(path).isSymLink() && !QFileInfo::exists(path);
    QFile f(path);
    struct stat st;
    if (out.missing || ::stat(QFile::encodeName(path).constData(), &st) != 0 || !S_ISREG(st.st_mode) || !f.open(QIODevice::ReadOnly))
        return out;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject() || !doc.object().value(u"orders").isArray())
        return out;
    out.ok = true;
    out.at = qint64(st.st_mtim.tv_sec) * 1000 + st.st_mtim.tv_nsec / 1000000;
    const auto take = [&](const QJsonValue &list) {
        for (const QJsonValue &n : list.toArray())
            if (n.isString())
                out.names.insert(n.toString());
    };
    for (const QJsonValue &o : doc.object().value(u"orders").toArray())
        take(o.toObject().value(u"shots"));
    const QJsonValue kept = doc.object().value(u"pictures");
    out.whole = kept.isArray();
    take(kept);
    return out;
}

bool toTrash(const QString &path)
{
    QProcess p;
    p.setStandardOutputFile(QProcess::nullDevice());
    p.setStandardErrorFile(QProcess::nullDevice());
    p.start(QStringLiteral("gio"), {QStringLiteral("trash"), QStringLiteral("--"), path});
    return p.waitForFinished(20000) && p.exitStatus() == QProcess::NormalExit && p.exitCode() == 0;
}

struct Run
{
    QVariantMap job;
    QSet<QString> settled;
    std::shared_ptr<std::atomic<bool>> stop;

    QString dir, folder, shots;
    QSet<QString> named;
    Names archive;
    QStringList mine, gone, faults;
    QVariantMap going;
    int stored = 0;

    void fault(const QString &why)
    {
        if (!why.isEmpty() && !faults.contains(why))
            faults << why;
    }

    // no archive here, and nothing that would be in one
    bool archiveNeverWas() const
    {
        return archive.missing && !job.value(QStringLiteral("scrapped")).toBool();
    }

    // one named picture, from the file it is in to where it belongs
    void store(const QString &from, const QString &name, bool move)
    {
        struct stat st;
        if (!isPlain(from, &st))
            return;
        const QString file = QFileInfo(from).fileName();
        const bool shared = !shots.isEmpty();
        const QString to = shared ? shots : dir;
        const QString mark = from + u'|' + to + u'|' + QString::number(st.st_mtime) + u'|' + QString::number(st.st_size);
        if (settled.contains(mark))
            return;
        QByteArray bytes;
        if (!readWhole(from, &bytes) || bytes.isEmpty()) {
            settled.insert(mark);
            return fault(QStringLiteral("can't read %1").arg(from));
        }
        const bool plain = job.value(QStringLiteral("plain")).toBool() || !QImageWriter::supportedImageFormats().contains("webp");
        const QByteArray webp = plain ? QByteArray() : asWebp(bytes);
        QString as = webp.isEmpty() ? file : webpName(file);
        if (move && !shared && as == file) {
            // (where it belongs, and as small as it gets)
            settled.insert(mark);
            return;
        }
        QString why;
        Put how = put(webp.isEmpty() ? bytes : webp, shared ? folder : dir, to, as, &why);
        if (how == Put::Taken && as != file) {
            // (another picture by the WebP's name: this one keeps its own)
            as = file;
            how = shared || !move ? put(bytes, shared ? folder : dir, to, as, &why) : Put::Taken;
        }
        if (how == Put::Failed)
            return fault(why);
        if (how == Put::Taken) {
            settled.insert(mark);
            return fault(QStringLiteral("%1 is another picture in %2: this one stays in %3").arg(name, to, QFileInfo(from).path()));
        }
        ++stored;
        // (one found there already may be another machine's doing)
        if (shared && how == Put::Done && !mine.contains(as))
            mine << as;
        if (move)
            QFile::remove(from);
    }

    void storeAll()
    {
        QStringList names(named.cbegin(), named.cend());
        names.sort();
        QStringList before;
        for (const QString &d : job.value(QStringLiteral("earlier")).toStringList())
            if (d != folder && d.startsWith(u'/'))
                before << d + QStringLiteral("/shots");
        for (const QString &n : std::as_const(names)) {
            if (*stop)
                return;
            if (!isShotName(n))
                continue;
            // (each it may have: a run cut off leaves the picture and its
            // WebP both, and the picture is made again to be sure of it)
            bool here = false;
            for (const QString &f : ShotStore::fileNames(n)) {
                const QString from = dir + u'/' + f;
                if (!isPlain(from))
                    continue;
                here = true;
                store(from, n, true);
            }
            if (here || before.isEmpty() || (!shots.isEmpty() && !ShotStore::find(n, {shots}).isEmpty()))
                continue;
            const QString old = ShotStore::find(n, before);
            if (!old.isEmpty())
                store(old, n, false);
        }
    }

    void throwAway()
    {
        const qint64 now = job.value(QStringLiteral("now")).toLongLong();
        const qint64 grace = job.value(QStringLiteral("grace")).toLongLong();
        // the logs of every machine, and whether all could be read
        bool sure = archive.ok || archiveNeverWas();
        const Names own = namesIn(job.value(QStringLiteral("log")).toString());
        sure = sure && own.ok;
        QStringList logs;
        QSet<QString> theirs;
        // when the one that has been silent longest last said something
        qint64 heard = now;
        if (!folder.isEmpty()) {
            const QDir top(folder);
            logs = top.entryList({QStringLiteral("shiftlog-*.json")}, QDir::Files | QDir::System, QDir::Name);
            sure = sure && top.exists() && !shots.isEmpty() && !logs.isEmpty();
            for (const QString &l : std::as_const(logs)) {
                const Names n = namesIn(folder + u'/' + l);
                sure = sure && n.ok && n.whole;
                theirs += n.names;
                heard = std::min(heard, n.at);
            }
        }
        for (auto it = going.begin(); it != going.end();) {
            const QString name = it.key();
            // (on an order again, or kept with one in the archive)
            if (!isShotName(name) || named.contains(name) || own.names.contains(name)) {
                it = going.erase(it);
                continue;
            }
            QVariantMap entry = it.value().toMap();
            qint64 at = entry.value(QStringLiteral("at")).toLongLong();
            const QStringList seen = entry.value(QStringLiteral("logs")).toStringList();
            const bool lost = std::any_of(seen.cbegin(), seen.cend(), [&](const QString &l) { return !logs.contains(l); });
            if (!sure || lost || *stop) {
                ++it;
                continue;
            }
            if (theirs.contains(name) || at <= 0 || at > now) {
                // (counted from when nothing names it any more)
                entry[QStringLiteral("at")] = theirs.contains(name) ? qint64(0) : now;
                entry[QStringLiteral("logs")] = logs;
                it.value() = entry;
                ++it;
                continue;
            }
            // (days this machine was off count too, and what the others
            // did meanwhile may not have come yet: a log from before the
            // picture was let go of knows nothing of it either way)
            if (now - at < grace || (!logs.isEmpty() && heard <= at)) {
                ++it;
                continue;
            }
            bool left = false;
            for (const QString &f : ShotStore::fileNames(name)) {
                const QString here = dir + u'/' + f;
                if (isPlain(here) && !toTrash(here))
                    left = true;
                const QString there = shots + u'/' + f;
                const bool ours = job.value(QStringLiteral("mine")).toStringList().contains(f);
                if (shots.isEmpty() || !ours)
                    continue;
                if (isPlain(there) && !toTrash(there))
                    left = true;
                else
                    gone << f;
            }
            if (left)
                ++it;
            else
                it = going.erase(it);
        }
    }

    QVariantMap result() const
    {
        return {{QStringLiteral("stored"), stored},
                {QStringLiteral("mine"), mine},
                {QStringLiteral("going"), going},
                {QStringLiteral("gone"), gone},
                {QStringLiteral("faults"), faults}};
    }
};

} // namespace

ShotStore::ShotStore(QObject *parent)
    : QObject(parent)
    , m_stop(std::make_shared<std::atomic<bool>>(false))
{
}

ShotStore::~ShotStore()
{
    *m_stop = true;
}

QString ShotStore::newPath(const QString &dir, const QString &ending)
{
    const quint64 r = QRandomGenerator::system()->generate64() & 0xffffffffffffULL;
    return dir + QStringLiteral("/shot-") + QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss")) + u'-'
        + QStringLiteral("%1").arg(r, 12, 16, QLatin1Char('0')) + u'.' + ending;
}

QStringList ShotStore::fileNames(const QString &name)
{
    const QString webp = webpName(name);
    return webp == name ? QStringList{name} : QStringList{name, webp};
}

QString ShotStore::find(const QString &name, const QStringList &dirs)
{
    if (!isShotName(name))
        return {};
    for (const QString &d : dirs) {
        for (const QString &f : fileNames(name)) {
            const QString path = d + u'/' + f;
            struct stat st;
            if (!d.isEmpty() && ::stat(QFile::encodeName(path).constData(), &st) == 0 && S_ISREG(st.st_mode))
                return path;
        }
    }
    return {};
}

bool ShotStore::tidy(const QVariantMap &job)
{
    if (m_busy)
        return false;
    m_busy = true;
    Q_EMIT busyChanged();
    QPointer<ShotStore> self(this);
    auto run = std::make_shared<Run>();
    run->job = job;
    run->settled = m_settled;
    run->stop = m_stop;
    shotPool()->start([self, run] {
        stepBack();
        run->dir = run->job.value(QStringLiteral("dir")).toString();
        run->folder = run->job.value(QStringLiteral("folder")).toString();
        run->going = run->job.value(QStringLiteral("going")).toMap();
        const QStringList list = run->job.value(QStringLiteral("named")).toStringList();
        run->named = QSet<QString>(list.cbegin(), list.cend());
        run->archive = namesIn(run->job.value(QStringLiteral("archive")).toString());
        run->named += run->archive.names;

        QVariant kept;
        // (orders were scrapped and there is no archive: it is lost, or away
        // to be mended, and saying that it holds nothing would be a lie)
        if (run->archive.ok || run->archiveNeverWas()) {
            QStringList names(run->archive.names.cbegin(), run->archive.names.cend());
            names.removeIf([](const QString &n) { return !isShotName(n); });
            names.sort();
            kept = names;
        }
        QMetaObject::invokeMethod(qApp, [self, kept] {
            if (self)
                Q_EMIT self->surveyed(kept);
        }, Qt::QueuedConnection);

        QDir().mkpath(run->dir);
        bool ready = true;
        if (!run->folder.isEmpty()) {
            // (the folder itself is never made: one that is not there is a
            // sync that is not set up, or a disk that is not mounted. The
            // pictures wait in this machine's own until it is)
            const QString shots = run->folder + QStringLiteral("/shots");
            ready = QFileInfo(run->folder).isDir() && (QFileInfo(shots).isDir() || QDir().mkdir(shots));
            if (ready)
                run->shots = shots;
            else if (QFileInfo(run->folder).isDir())
                run->fault(QStringLiteral("can't make %1").arg(shots));
        }
        if (ready)
            run->storeAll();
        if (!run->going.isEmpty())
            run->throwAway();

        QMetaObject::invokeMethod(qApp, [self, run] {
            if (!self)
                return;
            self->m_settled = run->settled;
            self->m_busy = false;
            Q_EMIT self->busyChanged();
            Q_EMIT self->done(run->result());
        }, Qt::QueuedConnection);
    });
    return true;
}
