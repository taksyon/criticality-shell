// plugin/src/serversetup.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "serversetup.h"
#include "childprocess.h"
#include "plainfile.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QList>
#include <QPair>
#include <QRegularExpression>
#include <QStandardPaths>

namespace criticality {

namespace {

// clangd, or clangd-18; not clangd-indexer
bool isClangd(const QString &program)
{
    static const QRegularExpression name(QStringLiteral(R"(^clangd(-[0-9.]+)?$)"));
    return name.match(QFileInfo(program).fileName()).hasMatch();
}

bool hasArgument(const QStringList &argv, const QString &flag)
{
    for (const QString &a : argv) {
        if (a == flag || a.startsWith(flag + u'='))
            return true;
    }
    return false;
}

// the first megabyte of a small text file (a project's: a pipe named
// Cargo.toml must not block the shell on its open)
QString readHead(const QString &path)
{
    QByteArray head;
    criticality::readPlainHead(path, 1024 * 1024, &head);
    return QString::fromUtf8(head);
}

void clangdSetup(const QStringList &argv, const QString &root, ServerSetup &out)
{
    const QString inheritedCpath = qEnvironmentVariable("CPATH");
    const bool pointed = hasArgument(argv, QStringLiteral("--compile-commands-dir"));
    QString db;
    if (pointed) {
        for (const QString &a : argv) {
            if (a.startsWith(QLatin1String("--compile-commands-dir=")))
                db = a.mid(int(qstrlen("--compile-commands-dir=")));
        }
    } else {
        db = compileDatabaseDir(root);
    }
    const QDir rootDir(root);
    if (!db.isEmpty()) {
        const QString rel = rootDir.relativeFilePath(db);
        out.detail = QStringLiteral("compile_commands.json in %1").arg(rel == QLatin1String(".") ? QStringLiteral("the project folder") : rel);
        // clangd looks in the folder and its build/ by itself
        if (!pointed && rel != QLatin1String(".") && rel != QLatin1String("build"))
            out.arguments << QStringLiteral("--compile-commands-dir=") + db;
        // the database may be a link into the build folder
        const QString real = QFileInfo(db + QStringLiteral("/compile_commands.json")).canonicalPath();
        QStringList dirs = cmakeImplicitIncludes(real.isEmpty() ? db : real);
        // a --query-driver makes Nix's clangd wrapper leave the paths
        // alone, and clangd ask the compiler: not ours to add to then
        if (!dirs.isEmpty() && !hasArgument(argv, QStringLiteral("--query-driver"))) {
            if (!inheritedCpath.isEmpty())
                dirs.prepend(inheritedCpath);
            out.environment.insert(QStringLiteral("CPATH"), dirs.join(u':'));
            out.detail += QStringLiteral(", %1 include folders from its CMake cache").arg(dirs.size());
        }
        return;
    }
    if (QFileInfo::exists(rootDir.filePath(QStringLiteral("compile_flags.txt")))) {
        out.detail = QStringLiteral("compile_flags.txt");
        return;
    }
    out.note = QStringLiteral("No compile_commands.json in %1 or its build folder, so clangd is guessing the "
                              "compiler flags and the project's own include folders are unknown to it. "
                              "With CMake: cmake -B build -DCMAKE_EXPORT_COMPILE_COMMANDS=ON")
                   .arg(rootDir.dirName().isEmpty() ? root : rootDir.dirName());
}

void rustSetup(const QString &root, ServerSetup &out)
{
    const QDir dir(root);
    if (QFileInfo::exists(dir.filePath(QStringLiteral("Cargo.toml")))) {
        out.detail = QStringLiteral("Cargo.toml");
        return;
    }
    if (QFileInfo::exists(dir.filePath(QStringLiteral("rust-project.json")))
        || QFileInfo::exists(dir.filePath(QStringLiteral(".rust-project.json")))) {
        out.detail = QStringLiteral("rust-project.json");
        return;
    }
    // without a workspace it says nothing about a file it wasn't told of
    QJsonArray files;
    const QFileInfoList list = dir.entryInfoList({QStringLiteral("*.rs")}, QDir::Files, QDir::Name);
    for (const QFileInfo &f : list) {
        if (files.size() >= 200)
            break;
        files.append(f.absoluteFilePath());
    }
    out.options = QJsonObject{{QStringLiteral("detachedFiles"), files},
                              // cargo check has no manifest to run on
                              {QStringLiteral("checkOnSave"), false}};
    out.detail = QStringLiteral("%1 lone files").arg(files.size());
    out.note = QStringLiteral("No Cargo.toml above this file, so rust-analyzer reads each file of the folder on "
                              "its own: syntax faults and the standard library, no crates and no type errors. "
                              "cargo init makes it a project");
}

void qmllsSetup(const QStringList &argv, const QString &root, ServerSetup &out)
{
    if (hasArgument(argv, QStringLiteral("--bare")) || hasArgument(argv, QStringLiteral("--ignore-settings")))
        return;
    QStringList paths;
    QStringList found;
    if (QFileInfo::exists(root + QStringLiteral("/shell.qml"))) {
        QString cache = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation);
        if (cache.isEmpty())
            cache = QDir::homePath() + QStringLiteral("/.cache");
        const QString hash = QString::fromLatin1(
            QCryptographicHash::hash(root.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
        int modules = 0;
        const QString tree = writeQuickshellModules(root, cache + QStringLiteral("/criticality/qmlls/") + hash, &modules);
        if (!tree.isEmpty()) {
            paths << tree;
            found << QStringLiteral("a Quickshell configuration, %1 qs modules").arg(modules);
        }
    }
    qsizetype own = paths.size();
    for (const char *name : {"NIXPKGS_QT6_QML_IMPORT_PATH", "QML_IMPORT_PATH", "QML2_IMPORT_PATH"}) {
        const QStringList parts = qEnvironmentVariable(name).split(u':', Qt::SkipEmptyParts);
        for (const QString &part : parts) {
            // Qt 5's modules answer to the same names
            if (part.contains(QLatin1String("/qt-5")) || part.contains(QLatin1String("/qt5/")))
                continue;
            if (!paths.contains(part) && QFileInfo(part).isDir())
                paths << part;
        }
    }
    if (paths.size() > own)
        found << QStringLiteral("%1 import folders from the shell's environment").arg(paths.size() - own);
    if (!paths.isEmpty()) {
        out.environment.insert(QStringLiteral("QML_IMPORT_PATH"), paths.join(u':'));
        // qmlls looks at QML_IMPORT_PATH alone, and only when told to
        out.environment.insert(QStringLiteral("QML2_IMPORT_PATH"), QString());
        if (!argv.contains(QStringLiteral("-E")))
            out.arguments << QStringLiteral("-E");
    }
    if (!hasArgument(argv, QStringLiteral("--no-cmake-calls")))
        out.arguments << QStringLiteral("--no-cmake-calls");
    out.detail = found.join(QStringLiteral(", "));
}

void denoSetup(ServerSetup &out)
{
    const QJsonObject deno{{QStringLiteral("enable"), true}, {QStringLiteral("lint"), true}};
    out.options = deno;
    out.settings.insert(QStringLiteral("deno"), deno);
}

void jdtlsSetup(const QStringList &argv, const QString &root, ServerSetup &out)
{
    if (argv.contains(QStringLiteral("-data")))
        return;
    QString cache = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation);
    if (cache.isEmpty())
        cache = QDir::homePath() + QStringLiteral("/.cache");
    const QString hash =
        QString::fromLatin1(QCryptographicHash::hash(root.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
    out.arguments << QStringLiteral("-data") << cache + QStringLiteral("/criticality/jdtls/") + hash;
}

// pylsp looks names up (jedi) in the Python it runs in itself, which knows
// the standard library and not what the project installed: it is told
// which Python the project's is
void pylspSetup(const QString &root, ServerSetup &out)
{
    // (started from inside an environment: jedi finds that one by itself)
    if (!qEnvironmentVariableIsEmpty("VIRTUAL_ENV") || !qEnvironmentVariableIsEmpty("CONDA_PREFIX"))
        return;
    QString python;
    const QDir dir(root);
    for (const char *name : {".venv", "venv", "env", ".env"}) {
        const QString at = dir.filePath(QLatin1String(name));
        if (QFileInfo(at + QStringLiteral("/pyvenv.cfg")).isFile()) {
            python = at;
            out.detail = QLatin1String(name);
            break;
        }
    }
    // none of its own: the Python the user runs, with what is installed
    // for it (pylsp's own may be another: on Nix it always is)
    if (python.isEmpty()) {
        python = findProgram(QStringLiteral("python3"));
        if (!python.isEmpty())
            out.detail = QStringLiteral("python3 on PATH");
    }
    if (python.isEmpty())
        return;
    const QJsonObject jedi{{QStringLiteral("environment"), python}};
    const QJsonObject plugins{{QStringLiteral("jedi"), jedi}};
    const QJsonObject pylsp{{QStringLiteral("plugins"), plugins}};
    out.options = QJsonObject{{QStringLiteral("pylsp"), pylsp}};
    out.settings.insert(QStringLiteral("pylsp"), pylsp);
}

void csharpSetup(const QString &root, ServerSetup &out)
{
    const QDir dir(root);
    for (const char *kind : {"*.sln", "*.slnx", "*.csproj"}) {
        const QStringList found = dir.entryList({QLatin1String(kind)}, QDir::Files, QDir::Name);
        if (!found.isEmpty()) {
            out.detail = found.first();
            return;
        }
    }
    // (it looks in the folders below for one: a repository's root)
    if (QFileInfo::exists(dir.filePath(QStringLiteral(".git"))))
        return;
    out.note = QStringLiteral("No .csproj or .sln above this file, and csharp-ls knows only what a project holds. "
                              "dotnet new console makes one");
}

} // namespace

QString compileDatabaseDir(const QString &root)
{
    if (root.isEmpty())
        return QString();
    const QDir dir(root);
    const QString name = QStringLiteral("compile_commands.json");
    if (QFileInfo::exists(dir.filePath(name)))
        return dir.absolutePath();
    if (QFileInfo::exists(dir.filePath(QStringLiteral("build/") + name)))
        return dir.absoluteFilePath(QStringLiteral("build"));
    QString best;
    QDateTime newest;
    const QFileInfoList subs = dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::Hidden);
    for (const QFileInfo &sub : subs) {
        const QFileInfo db(sub.absoluteFilePath() + u'/' + name);
        if (!db.exists())
            continue;
        if (best.isEmpty() || db.lastModified() > newest) {
            best = sub.absoluteFilePath();
            newest = db.lastModified();
        }
    }
    return best;
}

QStringList cmakeImplicitIncludes(const QString &buildDir)
{
    QStringList out;
    if (buildDir.isEmpty())
        return out;
    static const QRegularExpression line(
        QStringLiteral(R"rx(set\(CMAKE_(?:C|CXX)_IMPLICIT_INCLUDE_DIRECTORIES\s+"([^"]*)"\))rx"));
    const QDir files(buildDir + QStringLiteral("/CMakeFiles"));
    const QFileInfoList versions = files.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QFileInfo &version : versions) {
        for (const char *lang : {"CXX", "C"}) {
            const QString text = readHead(version.absoluteFilePath()
                                          + QStringLiteral("/CMake%1Compiler.cmake").arg(QLatin1String(lang)));
            auto it = line.globalMatch(text);
            while (it.hasNext()) {
                const QStringList dirs = it.next().captured(1).split(u';', Qt::SkipEmptyParts);
                for (const QString &d : dirs) {
                    // gcc's own headers would shadow clang's, and the
                    // standard library's and libc's order is clangd's to
                    // set (libstdc++ does #include_next into libc)
                    if (d.contains(QLatin1String("/lib/gcc/")) || d.contains(QLatin1String("/lib/clang/"))
                        || d.contains(QLatin1String("/include/c++/")) || d == QLatin1String("/usr/include")
                        || d == QLatin1String("/usr/local/include")
                        || QFileInfo::exists(d + QStringLiteral("/features.h")))
                        continue;
                    if (!out.contains(d) && QFileInfo(d).isDir())
                        out << d;
                }
            }
        }
    }
    return out;
}

QString writeQuickshellModules(const QString &root, const QString &dir, int *modules)
{
    if (modules)
        *modules = 0;
    if (root.isEmpty() || dir.isEmpty())
        return QString();
    QDir(dir).removeRecursively();
    static const QRegularExpression singleton(QStringLiteral(R"(^\s*pragma\s+Singleton\b)"),
                                              QRegularExpression::MultilineOption);
    static const QStringList skipped = {QStringLiteral("build"), QStringLiteral("result"),
                                        QStringLiteral("node_modules")};
    int count = 0, files = 0;
    // (folder, depth); the configuration's own folder is module qs
    QList<QPair<QString, int>> todo{{QDir(root).absolutePath(), 0}};
    while (!todo.isEmpty() && files < 5000) {
        const auto [folder, depth] = todo.takeFirst();
        const QDir at(folder);
        if (depth < 8) {
            const QFileInfoList subs = at.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks, QDir::Name);
            for (const QFileInfo &sub : subs) {
                if (!skipped.contains(sub.fileName()))
                    todo.append({sub.absoluteFilePath(), depth + 1});
            }
        }
        const QFileInfoList types = at.entryInfoList({QStringLiteral("*.qml")}, QDir::Files, QDir::Name);
        QString lines;
        QString module = QStringLiteral("qs");
        const QString rel = QDir(root).relativeFilePath(folder);
        if (rel != QLatin1String("."))
            module += u'.' + QString(rel).replace(u'/', u'.');
        const QString where = dir + u'/' + QString(module).replace(u'.', u'/');
        for (const QFileInfo &type : types) {
            const QString name = type.completeBaseName();
            // a type's file starts with a capital
            if (name.isEmpty() || !name.at(0).isUpper())
                continue;
            QByteArray head;
            const bool single = criticality::readPlainHead(type.absoluteFilePath(), 4096, &head) == criticality::PlainRead::Ok
                                && singleton.match(QString::fromUtf8(head)).hasMatch();
            // qmldir takes paths from its own folder
            lines += QStringLiteral("%1%2 1.0 %3\n")
                         .arg(single ? QStringLiteral("singleton ") : QString(), name,
                              QDir(where).relativeFilePath(type.absoluteFilePath()));
            ++files;
        }
        if (lines.isEmpty())
            continue;
        if (!QDir().mkpath(where))
            continue;
        QFile qmldir(where + QStringLiteral("/qmldir"));
        if (!qmldir.open(QIODevice::WriteOnly | QIODevice::Truncate))
            continue;
        qmldir.write((QStringLiteral("module %1\n").arg(module) + lines).toUtf8());
        ++count;
    }
    if (modules)
        *modules = count;
    return count > 0 ? dir : QString();
}

QString cargoWorkspace(const QString &dir)
{
    // ([workspace], [ workspace.x ], or a workspace key at the top; a
    // manifest that names one some other way is still held, by
    // FolderTrust: a Cargo.toml above an untrusted folder holds it)
    static const QRegularExpression table(QStringLiteral(R"(^\s*\[\s*workspace\s*(\.[^\]]*)?\]|^\s*workspace\s*[.=])"),
                                          QRegularExpression::MultilineOption);
    QString found = dir;
    QDir at(dir);
    while (true) {
        const QString manifest = at.filePath(QStringLiteral("Cargo.toml"));
        if (QFileInfo::exists(manifest) && table.match(readHead(manifest)).hasMatch())
            found = at.absolutePath();
        if (at.isRoot() || !at.cdUp())
            break;
    }
    return found;
}

ServerSetup serverSetup(const QStringList &argv, const QString &root)
{
    ServerSetup out;
    if (argv.isEmpty() || root.isEmpty())
        return out;
    // a server run through something else (nix develop -c clangd, direnv
    // exec . clangd) gets its paths from that: only the note
    const QString program = QFileInfo(argv.first()).fileName();
    if (isClangd(program))
        clangdSetup(argv, root, out);
    else if (program == QLatin1String("rust-analyzer"))
        rustSetup(root, out);
    else if (program == QLatin1String("qmlls") || program == QLatin1String("qmlls6"))
        qmllsSetup(argv, root, out);
    else if (program == QLatin1String("deno") && argv.contains(QStringLiteral("lsp")))
        denoSetup(out);
    else if (program == QLatin1String("jdtls"))
        jdtlsSetup(argv, root, out);
    else if (program == QLatin1String("csharp-ls"))
        csharpSetup(root, out);
    else if (program == QLatin1String("pylsp"))
        pylspSetup(root, out);
    return out;
}

} // namespace criticality
