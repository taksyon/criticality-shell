// plugin/src/compiledqml.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "compiledqml.h"

#include <QCryptographicHash>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QList>
#include <QLoggingCategory>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QQmlEngine>
#include <QQmlNetworkAccessManagerFactory>
#include <QThreadStorage>
#include <QUrl>
#include <QtQml/qqmlprivate.h>

#include <dlfcn.h>

#include <algorithm>
#include <cstring>
#include <map>
#include <memory>

// written by qmltyperegistrar: the module's types
extern void qml_register_types_Criticality();

Q_LOGGING_CATEGORY(lcCompiled, "criticality.compiled", QtWarningMsg)

namespace {

struct Units
{
    QMutex lock;
    // The engines running the shell (two while it reloads), each with what
    // Quickshell has it read its files through. A factory outlives its
    // engine: Quickshell's generation has both, and ends the engine first
    struct Reader
    {
        quint64 id;
        const QObject *engine;
        QQmlNetworkAccessManagerFactory *files;
    };
    QList<Reader> readers;
    quint64 lastReader = 0;
    // where the units are, with its slash
    QString dir;
    // by the text's hash. Never let go of: Qt keeps pointers into them
    QHash<QByteArray, const QQmlPrivate::CachedQmlUnit *> loaded;
};

Units &units()
{
    static Units *u = new Units; // outlives every engine
    return *u;
}

const QQmlPrivate::CachedQmlUnit *readUnit(const QString &path)
{
    auto *file = new QFile(path);
    const uchar *data = nullptr;
    if (file->open(QIODevice::ReadOnly) && file->size() > 64)
        data = file->map(0, file->size());
    if (!data || std::memcmp(data, "qv4cdata", 8) != 0) {
        delete file;
        return nullptr;
    }
    // (the mapping lasts as long as `file`, which is for good)
    return new QQmlPrivate::CachedQmlUnit { reinterpret_cast<const QV4::CompiledData::Unit *>(data), nullptr, nullptr };
}

// What this thread reads a reader's files with: one made for each file took
// most of a lookup's time. (By the reader's own number: an engine may come to
// lie where one before it did.) They go with the thread, as they must.
QNetworkAccessManager *managerOf(const Units::Reader &reader, const QList<Units::Reader> &readers)
{
    using Managers = std::map<quint64, std::unique_ptr<QNetworkAccessManager>>;
    static auto *all = new QThreadStorage<Managers>; // outlives every thread
    Managers &own = all->localData();
    auto it = own.find(reader.id);
    if (it == own.end()) {
        std::erase_if(own, [&readers](const auto &m) {
            return std::ranges::none_of(readers, [&m](const Units::Reader &r) { return r.id == m.first; });
        });
        it = own.emplace(reader.id, reader.files->create(nullptr)).first;
    }
    return it->second.get();
}

// The hash of what an engine would be given to read for that URL, or nothing.
// It is asked of Quickshell as Qt itself asks: not every file is given as it
// is on the disk (`//@ if` lines), and only Quickshell knows how it reads.
// (A file is there to be read as the request is made: nothing is waited for)
QByteArray hashOf(const QUrl &url, QNetworkAccessManager *manager)
{
    if (!manager)
        return {};
    const std::unique_ptr<QNetworkReply> reply(manager->get(QNetworkRequest(url)));
    if (!reply->isFinished() || reply->error() != QNetworkReply::NoError)
        return {};
    const QByteArray text = reply->readAll();
    // (one that is empty says nothing: it may be one that was not read)
    return text.isEmpty() ? QByteArray() : QCryptographicHash::hash(text, QCryptographicHash::Sha256).toHex();
}

// Called on the QML loader's thread, with Qt's registry of types locked:
// nothing here may ask the engine for anything
const QQmlPrivate::CachedQmlUnit *lookup(const QUrl &url)
{
    if (url.scheme() != QLatin1String("qs"))
        return nullptr;
    const QString path = url.path();
    if (!path.startsWith(QLatin1String("@/qs/")))
        return nullptr;
    Units &u = units();
    const QMutexLocker held(&u.lock);
    if (u.dir.isEmpty() || u.readers.isEmpty())
        return nullptr;
    // Which engine is asking is not said: while the shell reloads there are
    // two, and where they would read two texts neither gets a unit
    QByteArray key;
    for (const Units::Reader &reader : std::as_const(u.readers)) {
        const QByteArray hash = hashOf(url, managerOf(reader, u.readers));
        if (hash.isEmpty() || (!key.isEmpty() && hash != key)) {
            qCDebug(lcCompiled) << "source" << path;
            return nullptr;
        }
        key = hash;
    }
    auto it = u.loaded.constFind(key);
    if (it == u.loaded.constEnd())
        it = u.loaded.insert(key, readUnit(u.dir + QString::fromLatin1(key) + QLatin1String(".qmlc")));
    qCDebug(lcCompiled) << (*it ? "compiled" : "source") << path;
    return *it;
}

} // namespace

CriticalityPlugin::CriticalityPlugin(QObject *parent)
    : QQmlEngineExtensionPlugin(parent)
{
    volatile auto registration = &qml_register_types_Criticality;
    Dl_info self;
    if (!dladdr(reinterpret_cast<const void *>(registration), &self) || !self.dli_fname)
        return;
    // the version that is running, not the one this was built with
    const QString dir = QFileInfo(QFile::decodeName(self.dli_fname)).absolutePath() + QLatin1String("/compiled/")
        + QLatin1String(qVersion()) + QLatin1Char('/');
    if (!QFileInfo(dir).isDir())
        return;
    units().dir = dir;
    static QQmlPrivate::RegisterQmlUnitCacheHook hook { 0, &lookup };
    QQmlPrivate::qmlregister(QQmlPrivate::QmlUnitCacheHookRegistration, &hook);
}

void CriticalityPlugin::initializeEngine(QQmlEngine *engine, const char *uri)
{
    Q_UNUSED(uri)
    // (an engine that is not Quickshell's has none, and reads no qs: URL)
    QQmlNetworkAccessManagerFactory *files = engine->networkAccessManagerFactory();
    Units &u = units();
    const QMutexLocker held(&u.lock);
    if (!files || std::ranges::any_of(u.readers, [engine](const Units::Reader &r) { return r.engine == engine; }))
        return;
    u.readers.append({ ++u.lastReader, engine, files });
    QObject::connect(engine, &QObject::destroyed, [engine] {
        Units &u = units();
        const QMutexLocker held(&u.lock);
        u.readers.removeIf([engine](const Units::Reader &r) { return r.engine == engine; });
    });
}
