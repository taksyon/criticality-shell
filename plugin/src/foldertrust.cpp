// plugin/src/foldertrust.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "foldertrust.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJSEngine>
#include <QVariantMap>

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

namespace {

bool statOf(const QString &path, struct stat *st)
{
    const QByteArray name = QFile::encodeName(path);
    return !name.isEmpty() && ::stat(name.constData(), st) == 0;
}

// a folder's inode and birth time in nanoseconds (0 where the filesystem
// keeps none); false when it is no folder
bool folderId(const QString &path, quint64 *inode, quint64 *born)
{
    const QByteArray name = QFile::encodeName(path);
    struct statx sx {};
    if (name.isEmpty() || ::statx(AT_FDCWD, name.constData(), 0, STATX_TYPE | STATX_INO | STATX_BTIME, &sx) != 0 || !S_ISDIR(sx.stx_mode))
        return false;
    *inode = sx.stx_ino;
    *born = (sx.stx_mask & STATX_BTIME) ? quint64(sx.stx_btime.tv_sec) * 1000000000ULL + sx.stx_btime.tv_nsec : 0;
    return true;
}

// files the servers and formatters read in the folders above their own
const QStringList &strayNames()
{
    static const QStringList names = {
        QStringLiteral(".cargo/config.toml"), QStringLiteral(".cargo/config"), QStringLiteral("rust-toolchain"),
        QStringLiteral("rust-toolchain.toml"), QStringLiteral("go.work"), QStringLiteral(".luarc.json"),
        QStringLiteral(".luarc.jsonc"), QStringLiteral(".clangd"), QStringLiteral(".clang-tidy"),
        QStringLiteral("compile_commands.json"), QStringLiteral("node_modules"), QStringLiteral("package.json"),
        QStringLiteral(".prettierrc"), QStringLiteral(".prettierrc.json"), QStringLiteral(".prettierrc.js"),
        QStringLiteral(".prettierrc.cjs"), QStringLiteral(".prettierrc.mjs"), QStringLiteral(".prettierrc.yaml"),
        QStringLiteral(".prettierrc.yml"), QStringLiteral(".prettierrc.toml"), QStringLiteral("prettier.config.js"),
        QStringLiteral("prettier.config.cjs"), QStringLiteral("prettier.config.mjs"), QStringLiteral("deno.json"),
        QStringLiteral("deno.jsonc"), QStringLiteral("pyproject.toml"), QStringLiteral("setup.cfg"),
        QStringLiteral("flake.nix"), QStringLiteral(".envrc"),
        // cargo reads every Cargo.toml above a crate for its workspace, and
        // a workspace's members' build scripts run: what names one is not
        // always a plain [workspace] line, so any of them holds
        QStringLiteral("Cargo.toml"),
        // clangd looks in build/ of every folder above too
        QStringLiteral("build/compile_commands.json"),
        // maven looks for .mvn (its extensions, the JVM's options) and a
        // parent's pom.xml, gradle for its settings, which are code
        QStringLiteral(".mvn"), QStringLiteral("pom.xml"), QStringLiteral("settings.gradle"),
        QStringLiteral("settings.gradle.kts"),
        // MSBuild takes these from the nearest folder above a project that
        // has one, and they can run anything; NuGet's say where packages
        // come from, global.json which SDK runs
        QStringLiteral("Directory.Build.props"), QStringLiteral("Directory.Build.targets"),
        QStringLiteral("Directory.Build.rsp"), QStringLiteral("Directory.Packages.props"),
        QStringLiteral("NuGet.Config"), QStringLiteral("NuGet.config"), QStringLiteral("nuget.config"),
        QStringLiteral("global.json"),
        // prettier's configs in TypeScript run code as well
        QStringLiteral(".prettierrc.ts"), QStringLiteral(".prettierrc.mts"), QStringLiteral(".prettierrc.cts"),
        QStringLiteral("prettier.config.ts"), QStringLiteral("prettier.config.mts"), QStringLiteral("prettier.config.cts"),
    };
    return names;
}

// root's, also as a user namespace shows it: unmapped owners (root among
// them) read as the overflow uid there. Outside one the overflow uid is a
// real user's (nobody's, or anyone's on an NFS share that squashes), so
// it counts only inside one.
bool rootOwned(const struct stat &st)
{
    static const uid_t overflow = [] {
        // (the whole range mapped to itself: no user namespace)
        QFile map(QStringLiteral("/proc/self/uid_map"));
        const QStringList m = map.open(QIODevice::ReadOnly) ? QString::fromLatin1(map.readAll()).simplified().split(u' ') : QStringList();
        if (m == QStringList{QStringLiteral("0"), QStringLiteral("0"), QStringLiteral("4294967295")})
            return uid_t(0);
        QFile f(QStringLiteral("/proc/sys/kernel/overflowuid"));
        bool ok = false;
        const uint v = f.open(QIODevice::ReadOnly) ? f.readAll().trimmed().toUInt(&ok) : 0;
        return ok ? uid_t(v) : uid_t(65534);
    }();
    return st.st_uid == 0 || (overflow != 0 && st.st_uid == overflow && st.st_uid != ::getuid());
}

QString homeReal()
{
    const QString home = QDir::cleanPath(QDir::homePath());
    const QString real = QFileInfo(home).canonicalFilePath();
    return real.isEmpty() ? home : real;
}

} // namespace

FolderTrust::FolderTrust(QObject *parent) : QObject(parent) {}

FolderTrust *FolderTrust::instance()
{
    // (never deleted: the gates ask it until the process ends)
    static FolderTrust *one = new FolderTrust;
    return one;
}

FolderTrust *FolderTrust::create(QQmlEngine *, QJSEngine *)
{
    FolderTrust *one = instance();
    QJSEngine::setObjectOwnership(one, QJSEngine::CppOwnership);
    return one;
}

QVariantList FolderTrust::folders() const
{
    QVariantList out;
    for (const Entry &e : m_folders)
        out.append(QVariantMap{{QStringLiteral("path"), e.path}, {QStringLiteral("inode"), QString::number(e.inode)}, {QStringLiteral("born"), QString::number(e.born)}});
    return out;
}

void FolderTrust::setFolders(const QVariantList &v)
{
    QList<Entry> out;
    for (const QVariant &item : v) {
        // (a bare path, or one with no inode or birth time, is not the
        // folder that was trusted: dropped)
        if (item.typeId() != QMetaType::QVariantMap)
            continue;
        const QVariantMap m = item.toMap();
        const QString path = QDir::cleanPath(m.value(QStringLiteral("path")).toString());
        bool ok = false;
        const quint64 inode = m.value(QStringLiteral("inode")).toString().toULongLong(&ok);
        bool bornOk = false;
        const quint64 born = m.value(QStringLiteral("born")).toString().toULongLong(&bornOk);
        if (!ok || inode == 0 || !bornOk || !trustable(path))
            continue;
        bool seen = false;
        for (const Entry &e : std::as_const(out))
            seen = seen || (e.path == path && e.inode == inode && e.born == born);
        if (!seen)
            out.append({path, inode, born});
    }
    bool same = out.size() == m_folders.size();
    for (qsizetype i = 0; same && i < out.size(); ++i)
        same = out[i].path == m_folders[i].path && out[i].inode == m_folders[i].inode && out[i].born == m_folders[i].born;
    if (same)
        return;
    m_folders = out;
    Q_EMIT foldersChanged();
}

QString FolderTrust::realPath(const QString &path) const
{
    if (path.isEmpty())
        return QString();
    QString at = QDir::cleanPath(QFileInfo(path).absoluteFilePath());
    QString tail;
    // up to the nearest part that is there, resolved, and the rest put back
    while (true) {
        const QString real = QFileInfo(at).canonicalFilePath();
        if (!real.isEmpty())
            return tail.isEmpty() ? real : QDir::cleanPath(real + u'/' + tail);
        const int slash = at.lastIndexOf(u'/');
        if (slash <= 0)
            return QDir::cleanPath(path);
        const QString name = at.mid(slash + 1);
        tail = tail.isEmpty() ? name : name + u'/' + tail;
        at = at.left(slash);
    }
}

QString FolderTrust::inodeOf(const QString &folder) const
{
    quint64 inode = 0, born = 0;
    return folderId(folder, &inode, &born) ? QString::number(inode) : QString();
}

QString FolderTrust::bornOf(const QString &folder) const
{
    quint64 inode = 0, born = 0;
    return folderId(folder, &inode, &born) ? QString::number(born) : QString();
}

QString FolderTrust::whyNot(const QString &folder) const
{
    if (!folder.startsWith(u'/'))
        return QStringLiteral("relative");
    const QString f = QDir::cleanPath(folder);
    if (f == QLatin1String("/"))
        return QStringLiteral("root");
    const QString home = QDir::cleanPath(QDir::homePath());
    const QString real = homeReal();
    if (f == home || f == real)
        return QStringLiteral("home");
    if (home.startsWith(f + u'/') || real.startsWith(f + u'/'))
        return QStringLiteral("above-home");
    // (sticky or not: anyone can put a folder of their own there)
    struct stat st {};
    if (statOf(f, &st) && (st.st_mode & S_IWOTH))
        return QStringLiteral("shared");
    return QString();
}

bool FolderTrust::trustable(const QString &folder) const
{
    return whyNot(folder).isEmpty();
}

bool FolderTrust::covers(const QString &realFolder) const
{
    if (!realFolder.startsWith(u'/'))
        return false;
    const QString p = QDir::cleanPath(realFolder);
    for (const Entry &e : m_folders) {
        if (p != e.path && !p.startsWith(e.path + u'/'))
            continue;
        // still the folder that was trusted, not one made in its place
        quint64 inode = 0, born = 0;
        if (folderId(e.path, &inode, &born) && inode == e.inode && born == e.born)
            return true;
    }
    return false;
}

QStringList FolderTrust::strayAbove(const QString &realFolder) const
{
    QStringList hits;
    if (!realFolder.startsWith(u'/'))
        return hits;
    const QString home = QDir::cleanPath(QDir::homePath());
    const QString real = homeReal();
    QString at = QDir::cleanPath(realFolder);
    while (at != QLatin1String("/")) {
        const int slash = at.lastIndexOf(u'/');
        at = slash <= 0 ? QStringLiteral("/") : at.left(slash);
        // trusted itself, the user's own home, or only root can write there
        if (covers(at) || at == home || at == real)
            continue;
        struct stat st {};
        if (statOf(at, &st) && rootOwned(st) && !(st.st_mode & (S_IWGRP | S_IWOTH)))
            continue;
        for (const QString &name : strayNames()) {
            const QString path = (at == QLatin1String("/") ? QString() : at) + u'/' + name;
            struct stat any {};
            // (lstat: a dangling link is still something put there)
            if (::lstat(QFile::encodeName(path).constData(), &any) == 0)
                hits << path;
        }
    }
    return hits;
}

bool FolderTrust::allows(const QString &realFolder) const
{
    return covers(realFolder) && strayAbove(realFolder).isEmpty();
}
