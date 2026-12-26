// plugin/src/compiledqml.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "compiledqml.h"

#include <QCryptographicHash>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QLoggingCategory>
#include <QMutex>
#include <QQmlEngine>
#include <QUrl>
#include <QtQml/qqmlprivate.h>

#include <dlfcn.h>

#include <cstring>

// written by qmltyperegistrar: the module's types
extern void qml_register_types_Criticality();

Q_LOGGING_CATEGORY(lcCompiled, "criticality.compiled", QtWarningMsg)

namespace {

struct Units
{
    QMutex lock;
    // the shell's own directory, which qs:@/qs/ stands for
    QString root;
    // where the units are, with its slash (the root too)
    QString dir;
    // by source hash. Never let go of: Qt keeps pointers into them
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
    if (u.dir.isEmpty() || u.root.isEmpty())
        return nullptr;
    QFile source(u.root + path.mid(5));
    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (!source.open(QIODevice::ReadOnly) || !hash.addData(&source))
        return nullptr;
    const QByteArray key = hash.result().toHex();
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
    // Quickshell turns a qs: URL that is not a QML file into the file it
    // stands for: that says where the shell is
    const QUrl at = engine->interceptUrl(QUrl(QStringLiteral("qs:@/qs/shell")), QQmlAbstractUrlInterceptor::UrlString);
    Units &u = units();
    const QMutexLocker held(&u.lock);
    u.root = at.isLocalFile() ? QFileInfo(at.toLocalFile()).absolutePath() + QLatin1Char('/') : QString();
    qCDebug(lcCompiled) << "root" << u.root;
}
