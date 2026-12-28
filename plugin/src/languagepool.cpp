// plugin/src/languagepool.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "languagepool.h"
#include "childprocess.h"
#include "foldertrust.h"
#include "languageclient.h"
#include "serversetup.h"

#include <QDir>
#include <QFileInfo>
#include <QQmlEngine>
#include <QSet>
#include <QTimer>

#include <algorithm>

namespace {

// A server's project folder is the nearest one above the file holding one
// of `markers` (what the server itself reads: its own project file); else
// the nearest with a .git; else the nearest with one of `loose` (files a
// project has several of, one per subfolder: the nearest CMakeLists.txt
// is rarely the project's top).
struct Server
{
    const char *command;
    QStringList markers;
    QStringList loose;
};

QStringList list(std::initializer_list<const char *> names)
{
    QStringList out;
    for (const char *n : names)
        out << QString::fromLatin1(n);
    return out;
}

const QHash<QString, Server> &serverTable()
{
    // where clangd looks by itself: the folder and its build/
    const QStringList clang = list({"compile_commands.json", "build/compile_commands.json", "compile_flags.txt", ".clangd"});
    const QStringList built = list({"CMakeLists.txt", "meson.build", "Makefile"});
    const QStringList js = list({"deno.json", "deno.jsonc", "package.json", "tsconfig.json"});
    static const QHash<QString, Server> table = {
        {QStringLiteral("nix"), {"nil", list({"flake.nix"}), {}}},
        {QStringLiteral("c"), {"clangd", clang, built}},
        {QStringLiteral("cpp"), {"clangd", clang, built}},
        {QStringLiteral("qml"), {"qmlls", list({".qmlls.ini", "shell.qml"}), list({"CMakeLists.txt"})}},
        {QStringLiteral("lua"), {"lua-language-server", list({".luarc.json", ".luarc.jsonc"}), {}}},
        {QStringLiteral("go"), {"gopls", list({"go.work", "go.mod"}), {}}},
        {QStringLiteral("rust"), {"rust-analyzer", list({"Cargo.toml", "rust-project.json", ".rust-project.json"}), {}}},
        {QStringLiteral("python"), {"pylsp", list({"pyproject.toml", "setup.py", "setup.cfg"}), list({"requirements.txt"})}},
        // (a project's top is where its wrapper or settings are: every
        // module has a pom.xml or a build.gradle)
        {QStringLiteral("java"), {"jdtls", list({"settings.gradle", "settings.gradle.kts", "gradlew", "mvnw", ".mvn"}),
                                  list({"pom.xml", "build.gradle", "build.gradle.kts", ".classpath"})}},
        {QStringLiteral("javascript"), {"deno lsp", js, {}}},
        {QStringLiteral("typescript"), {"deno lsp", js, {}}},
        {QStringLiteral("javascriptreact"), {"deno lsp", js, {}}},
        {QStringLiteral("typescriptreact"), {"deno lsp", js, {}}},
        {QStringLiteral("csharp"), {"csharp-ls", list({"*.sln", "*.slnx"}), list({"*.csproj"})}},
        {QStringLiteral("shellscript"), {"bash-language-server start", {}, {}}},
        {QStringLiteral("markdown"), {"marksman server", list({".marksman.toml"}), {}}},
        {QStringLiteral("yaml"), {"yaml-language-server --stdio", {}, {}}},
        {QStringLiteral("toml"), {"taplo lsp stdio", {}, {}}},
        {QStringLiteral("cmake"), {"neocmakelsp stdio", {}, list({"CMakeLists.txt"})}},
    };
    return table;
}

// the package each built-in server is in: nixpkgs', and Arch's
struct Package
{
    const char *program, *nix, *arch;
};
const Package packages[] = {
    {"nil", "nil", "nil (AUR)"},
    {"clangd", "clang-tools", "clang"},
    {"qmlls", "qt6.qtdeclarative", "qt6-declarative"},
    {"lua-language-server", "lua-language-server", "lua-language-server"},
    {"gopls", "gopls", "gopls"},
    {"rust-analyzer", "rust-analyzer", "rust-analyzer"},
    {"pylsp", "python3Packages.python-lsp-server", "python-lsp-server"},
    {"jdtls", "jdt-language-server", "jdtls (AUR)"},
    {"deno", "deno", "deno"},
    {"csharp-ls", "csharp-ls, with dotnet-sdk_11", "csharp-ls (AUR)"},
    {"bash-language-server", "bash-language-server", "bash-language-server"},
    {"marksman", "marksman", "marksman"},
    {"yaml-language-server", "yaml-language-server", "yaml-language-server"},
    {"taplo", "taplo", "taplo-cli"},
    {"neocmakelsp", "neocmakelsp", "neocmakelsp (AUR)"},
};

const QHash<QString, QString> &formatterTable()
{
    static const QHash<QString, QString> table = {
        {QStringLiteral("nix"), QStringLiteral("nixfmt -")},
        {QStringLiteral("python"), QStringLiteral("black -q -")},
        {QStringLiteral("c"), QStringLiteral("clang-format --assume-filename={file}")},
        {QStringLiteral("cpp"), QStringLiteral("clang-format --assume-filename={file}")},
        {QStringLiteral("go"), QStringLiteral("gofmt")},
        {QStringLiteral("rust"), QStringLiteral("rustfmt --emit stdout --edition {edition}")},
        // qmlformat can't read stdin
        {QStringLiteral("qml"), QStringLiteral("qmlformat {temp}")},
        {QStringLiteral("javascript"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("typescript"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("javascriptreact"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("typescriptreact"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("json"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("jsonc"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("scss"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("markdown"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("css"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("yaml"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("lua"), QStringLiteral("stylua -")},
        {QStringLiteral("shellscript"), QStringLiteral("shfmt")},
    };
    return table;
}

// a folder holds a marker: a name, or a pattern such as *.sln
bool holds(const QDir &dir, const QString &marker)
{
    return marker.contains(u'*') ? !dir.entryList({marker}, QDir::Files).isEmpty() : QFileInfo::exists(dir.filePath(marker));
}

// the nearest folder at or above path holding one of markers ("" none)
QString nearest(const QString &path, const QStringList &markers)
{
    if (path.isEmpty() || markers.isEmpty())
        return QString();
    const QFileInfo info(path);
    QDir dir(info.isDir() ? info.absoluteFilePath() : info.absolutePath());
    while (true) {
        for (const QString &marker : markers) {
            if (holds(dir, marker))
                return dir.absolutePath();
        }
        if (dir.isRoot() || !dir.cdUp())
            return QString();
    }
}

bool inside(const QString &path, const QString &folder)
{
    if (folder.isEmpty())
        return false;
    const QString f = QDir::cleanPath(folder);
    const QString p = QDir::cleanPath(path);
    return p == f || p.startsWith(f.endsWith(u'/') ? f : f + u'/');
}

} // namespace

LanguagePool::LanguagePool(QObject *parent) : QObject(parent)
{
    // trust given starts the servers of the files open in the folder (the
    // bindings on revision ask again); trust taken back stops them
    connect(FolderTrust::instance(), &FolderTrust::foldersChanged, this, &LanguagePool::recheck);
}

void LanguagePool::recheck()
{
    const auto clients = m_clients.values();
    for (LanguageClient *c : clients) {
        if (!FolderTrust::instance()->allows(c->root()))
            retire(c);
    }
    bump();
}

LanguagePool::~LanguagePool()
{
    // each client's destructor ends its server at once
    const auto clients = findChildren<LanguageClient *>(Qt::FindDirectChildrenOnly);
    for (LanguageClient *c : clients) {
        c->disconnect(this);
        delete c;
    }
    m_clients.clear();
    m_idle.clear();
}

// ---- properties -----------------------------------------------------------

void LanguagePool::setEnabled(bool v)
{
    if (v == m_enabled)
        return;
    m_enabled = v;
    Q_EMIT enabledChanged();
    if (!v)
        stopAll();
    bump();
}

void LanguagePool::setServers(const QVariantMap &v)
{
    if (v == m_servers)
        return;
    m_servers = v;
    Q_EMIT tablesChanged();
    bump();
}

void LanguagePool::setFormatters(const QVariantMap &v)
{
    if (v == m_formatters)
        return;
    m_formatters = v;
    Q_EMIT tablesChanged();
    // formatterFor()'s answers changed: bindings on revision ask again
    bump();
}

void LanguagePool::setFallbackRoot(const QString &v)
{
    if (v == m_fallbackRoot)
        return;
    m_fallbackRoot = v;
    Q_EMIT fallbackRootChanged();
    bump();
}

void LanguagePool::setIdleTimeout(int v)
{
    if (v == m_idleTimeout)
        return;
    m_idleTimeout = v;
    Q_EMIT idleTimeoutChanged();
}

void LanguagePool::setStartTimeout(int v)
{
    if (v == m_startTimeout)
        return;
    m_startTimeout = v;
    Q_EMIT startTimeoutChanged();
}

void LanguagePool::bump()
{
    ++m_revision;
    Q_EMIT revisionChanged();
    Q_EMIT clientsChanged();
}

QVariantList LanguagePool::clients() const
{
    QVariantList out;
    for (LanguageClient *c : m_clients) {
        out.append(QVariantMap{
            {QStringLiteral("languageId"), c->languageId()},
            {QStringLiteral("root"), c->root()},
            {QStringLiteral("command"), c->command().join(u' ')},
            {QStringLiteral("state"), c->state()},
            {QStringLiteral("serverName"), c->serverName()},
            {QStringLiteral("error"), c->error()},
            {QStringLiteral("note"), c->note()},
            {QStringLiteral("progress"), c->progress()},
            {QStringLiteral("holds"), c->holds()},
        });
    }
    return out;
}

// ---- tables ---------------------------------------------------------------

QStringList LanguagePool::argvFor(const QString &languageId) const
{
    if (languageId.isEmpty())
        return {};
    if (m_servers.contains(languageId)) {
        const QVariant v = m_servers.value(languageId);
        if (v.typeId() == QMetaType::QVariantList || v.typeId() == QMetaType::QStringList)
            return v.toStringList();
        return criticality::splitCommand(v.toString());
    }
    const auto it = serverTable().constFind(languageId);
    if (it == serverTable().cend())
        return {};
    return criticality::splitCommand(QString::fromLatin1(it->command));
}

QString LanguagePool::commandFor(const QString &languageId) const
{
    if (m_servers.contains(languageId)) {
        const QVariant v = m_servers.value(languageId);
        if (v.typeId() == QMetaType::QVariantList || v.typeId() == QMetaType::QStringList)
            return v.toStringList().join(u' ');
        return v.toString().trimmed();
    }
    const auto it = serverTable().constFind(languageId);
    return it == serverTable().cend() ? QString() : QString::fromLatin1(it->command);
}

QString LanguagePool::formatterFor(const QString &languageId) const
{
    if (languageId.isEmpty())
        return QString();
    if (m_formatters.contains(languageId))
        return m_formatters.value(languageId).toString().trimmed();
    return formatterTable().value(languageId);
}

QVariantMap LanguagePool::builtInServers() const
{
    QVariantMap out;
    for (auto it = serverTable().cbegin(); it != serverTable().cend(); ++it)
        out.insert(it.key(), QString::fromLatin1(it->command));
    return out;
}

QVariantMap LanguagePool::builtInFormatters() const
{
    QVariantMap out;
    for (auto it = formatterTable().cbegin(); it != formatterTable().cend(); ++it)
        out.insert(it.key(), it.value());
    return out;
}

QString LanguagePool::rootFor(const QString &languageId, const QString &given) const
{
    FolderTrust *trust = FolderTrust::instance();
    if (given.isEmpty())
        return trust->realPath(m_fallbackRoot);
    // the root is looked for from where the file really is: a link from
    // elsewhere neither brings its own folder's markers nor borrows trust
    const QString path = trust->realPath(given);
    const QString fallback = trust->realPath(m_fallbackRoot);
    const Server server = serverTable().value(languageId);
    QString root = nearest(path, server.markers);
    // a crate in a workspace is served from the workspace
    if (!root.isEmpty() && languageId == QLatin1String("rust"))
        root = criticality::cargoWorkspace(root);
    if (root.isEmpty())
        root = nearest(path, {QStringLiteral(".git")});
    if (root.isEmpty())
        root = nearest(path, server.loose);
    if (root.isEmpty()) {
        const QFileInfo info(path);
        // rust-analyzer outside a project is told of a folder's files
        // one by one (serversetup.h): the file's own folder
        if (languageId == QLatin1String("rust"))
            return info.isDir() ? info.absoluteFilePath() : info.absolutePath();
        root = inside(path, fallback) ? fallback
                                            : (info.isDir() ? info.absoluteFilePath() : info.absolutePath());
    }
    return root;
}

QString LanguagePool::keyOf(const QStringList &argv, const QString &root) const
{
    return argv.join(QChar(0x1f)) + QChar(0x1e) + root;
}

QVariantMap LanguagePool::statusFor(const QString &languageId, const QString &path) const
{
    const QStringList argv = argvFor(languageId);
    const QString root = rootFor(languageId, path);
    QVariantMap out{{QStringLiteral("command"), argv.join(u' ')},
                    {QStringLiteral("root"), root},
                    {QStringLiteral("serverName"), argv.isEmpty() ? QString() : QFileInfo(argv.first()).fileName()},
                    {QStringLiteral("error"), QString()},
                    {QStringLiteral("note"), QString()},
                    {QStringLiteral("detail"), QString()}};
    if (!m_enabled) {
        out[QStringLiteral("state")] = QStringLiteral("off");
    } else if (argv.isEmpty()) {
        out[QStringLiteral("state")] = QStringLiteral("none");
    } else if (!FolderTrust::instance()->allows(root)
               && !criticality::findProgram(argv.first()).isEmpty()) {
        out[QStringLiteral("state")] = QStringLiteral("held");
    } else if (LanguageClient *c = m_clients.value(keyOf(argv, root))) {
        out[QStringLiteral("state")] = c->state();
        out[QStringLiteral("serverName")] = c->serverName();
        out[QStringLiteral("error")] = c->error();
        out[QStringLiteral("note")] = c->note();
        out[QStringLiteral("detail")] = c->detail();
    } else if (criticality::findProgram(argv.first()).isEmpty()) {
        out[QStringLiteral("state")] = QStringLiteral("missing");
        out[QStringLiteral("error")] = QStringLiteral("%1 isn't installed (or not on the shell's PATH)").arg(argv.first());
    } else {
        out[QStringLiteral("state")] = QStringLiteral("idle");
    }
    return out;
}

QString LanguagePool::packageFor(const QString &languageId) const
{
    const QStringList argv = argvFor(languageId);
    if (argv.isEmpty())
        return QString();
    for (const Package &p : packages) {
        if (argv.first() != QLatin1String(p.program))
            continue;
        QString how = QStringLiteral("nixpkgs: %1. Arch: %2").arg(QLatin1String(p.nix), QLatin1String(p.arch));
        // rustup's own name for it is already on PATH, and does nothing
        if (argv.first() == QLatin1String("rust-analyzer"))
            how += QStringLiteral(". rustup: rustup component add rust-analyzer");
        return how;
    }
    return QString();
}

// ---- clients --------------------------------------------------------------

LanguageClient *LanguagePool::clientFor(const QString &languageId, const QString &path)
{
    if (!m_enabled || languageId.isEmpty())
        return nullptr;
    const QStringList argv = argvFor(languageId);
    if (argv.isEmpty())
        return nullptr;
    const QString root = rootFor(languageId, path);
    // nothing runs in a folder the user has not trusted (FolderTrust): told,
    // once a folder and server, for the editor's line
    if (!FolderTrust::instance()->allows(root)) {
        if (!criticality::findProgram(argv.first()).isEmpty()) {
            const QString seen = keyOf(argv, root);
            if (!m_heldSeen.contains(seen)) {
                m_heldSeen.insert(seen);
                Q_EMIT serverHeld(languageId, QFileInfo(argv.first()).fileName(), root);
            }
        }
        return nullptr;
    }
    // its drive is on the way out
    if (isVacated(root))
        return nullptr;
    const QString key = keyOf(argv, root);
    if (LanguageClient *c = m_clients.value(key)) {
        // failed this session: not again until restart()
        if (c->state() == QLatin1String("failed"))
            return nullptr;
        if (c->isAlive()) {
            armIdle(c);
            return c;
        }
        // stopped (or stopping) by hand: a fresh one
        retire(c);
    }
    // not installed: quietly nothing
    if (criticality::findProgram(argv.first()).isEmpty())
        return nullptr;

    auto *c = new LanguageClient(this);
    QQmlEngine::setObjectOwnership(c, QQmlEngine::CppOwnership);
    // what this server needs in this folder beyond its command
    const criticality::ServerSetup setup = criticality::serverSetup(argv, root);
    c->setCommand(argv + setup.arguments);
    c->setEnvironment(setup.environment);
    c->setOptions(setup.options);
    c->setSettings(setup.settings);
    c->setNote(setup.note, setup.detail);
    c->setRoot(root);
    c->setLanguageId(languageId);
    c->setStartTimeout(m_startTimeout);
    m_clients.insert(key, c);
    connect(c, &LanguageClient::stateChanged, this, [this, c, last = QString()]() mutable {
        const QString state = c->state();
        // once per failure, for whoever tells the user
        if (state == QLatin1String("failed") && last != state)
            Q_EMIT serverFailed(c->languageId(), c->serverName(), c->error(), c->root());
        last = state;
        Q_EMIT clientsChanged();
        if (!c->isAlive() && m_clients.values().contains(c)) {
            armIdle(c);
            bump();
        }
    });
    connect(c, &LanguageClient::progressChanged, this, &LanguagePool::clientsChanged);
    connect(c, &LanguageClient::untrusted, this, &LanguagePool::recheck);
    connect(c, &LanguageClient::capabilitiesChanged, this, &LanguagePool::clientsChanged);
    connect(c, &LanguageClient::holdsChanged, this, [this, c] {
        Q_EMIT clientsChanged();
        armIdle(c);
    });
    c->start();
    armIdle(c);
    Q_EMIT clientsChanged();
    return c;
}

void LanguagePool::armIdle(LanguageClient *c)
{
    QTimer *t = m_idle.value(c);
    // a failed server stays in the table (so it isn't retried) until restart()
    if (!c->isAlive()) {
        if (t)
            t->stop();
        return;
    }
    if (c->holds() > 0) {
        if (t)
            t->stop();
        return;
    }
    if (!t) {
        t = new QTimer(c);
        t->setSingleShot(true);
        connect(t, &QTimer::timeout, this, [this, c] {
            // a failed one stays listed, so it isn't tried again
            if (c->holds() == 0 && c->isAlive())
                retire(c);
        });
        m_idle.insert(c, t);
    }
    t->start(m_idleTimeout);
}

void LanguagePool::release(LanguageClient *c)
{
    if (c && m_clients.values().contains(c))
        armIdle(c);
}

// out of the table, stopped politely, deleted once it has gone
void LanguagePool::retire(LanguageClient *c)
{
    for (auto it = m_clients.begin(); it != m_clients.end();) {
        if (it.value() == c)
            it = m_clients.erase(it);
        else
            ++it;
    }
    if (QTimer *t = m_idle.take(c))
        t->stop();
    c->disconnect(this);
    if (c->pid() == 0) {
        c->stop();
        c->deleteLater();
    } else {
        connect(c, &LanguageClient::exited, c, &QObject::deleteLater);
        c->stop();
    }
    bump();
}

void LanguagePool::restart(const QString &languageId)
{
    // by command: a server is shared by the languages it serves (clangd
    // by C and C++), and is listed under whichever asked first
    const QString prefix = argvFor(languageId).join(QChar(0x1f)) + QChar(0x1e);
    QList<LanguageClient *> gone;
    for (auto it = m_clients.cbegin(); it != m_clients.cend(); ++it) {
        if (it.key().startsWith(prefix) || it.value()->languageId() == languageId)
            gone << it.value();
    }
    for (LanguageClient *c : std::as_const(gone))
        retire(c);
}

// ---- a drive going out ----------------------------------------------------

bool LanguagePool::isVacated(const QString &root) const
{
    for (const QString &folder : m_vacated) {
        if (inside(root, folder))
            return true;
    }
    return false;
}

void LanguagePool::vacate(const QString &folder)
{
    if (folder.isEmpty())
        return;
    const QString real = FolderTrust::instance()->realPath(folder);
    // (first: retire() has every buffer ask for its server again)
    m_vacated.insert(folder, real);
    m_vacating.insert(folder);
    const auto clients = m_clients.values();
    for (LanguageClient *c : clients) {
        if (inside(c->root(), real))
            retire(c);
    }
    // those just stopped, and any that were on their way out already
    const auto running = findChildren<LanguageClient *>(Qt::FindDirectChildrenOnly);
    for (LanguageClient *c : running) {
        if (c->pid() != 0 && inside(c->root(), real))
            connect(c, &LanguageClient::exited, this, &LanguagePool::tellVacated, Qt::UniqueConnection);
    }
    QMetaObject::invokeMethod(this, &LanguagePool::tellVacated, Qt::QueuedConnection);
}

void LanguagePool::tellVacated()
{
    const auto running = findChildren<LanguageClient *>(Qt::FindDirectChildrenOnly);
    const auto owed = m_vacating;
    for (const QString &folder : owed) {
        const QString real = m_vacated.value(folder);
        const bool busy = std::any_of(running.cbegin(), running.cend(), [&real](const LanguageClient *c) {
            return c->pid() != 0 && inside(c->root(), real);
        });
        if (busy)
            continue;
        m_vacating.remove(folder);
        Q_EMIT vacated(folder);
    }
}

void LanguagePool::readmit(const QString &folder)
{
    m_vacated.remove(folder);
    m_vacating.remove(folder);
    bump();
}

void LanguagePool::stopAll()
{
    const auto clients = m_clients.values();
    for (LanguageClient *c : clients)
        retire(c);
}

QVariantMap LanguagePool::trustFor(const QString &languageId, const QString &path) const
{
    FolderTrust *trust = FolderTrust::instance();
    const QString root = rootFor(languageId, path);
    // a folder that isn't there (its drive is out) has nothing to hold back
    const bool there = QFileInfo(root).isDir();
    QString server;
    const QStringList argv = m_enabled && there ? argvFor(languageId) : QStringList();
    if (!argv.isEmpty() && !criticality::findProgram(argv.first()).isEmpty())
        server = QFileInfo(argv.first()).fileName();
    QString formatter;
    const QStringList fmt = there ? criticality::splitCommand(formatterFor(languageId)) : QStringList();
    // (the formatter runs in the file's own folder, which root covers)
    const QString dir = path.isEmpty() ? QString() : QFileInfo(trust->realPath(path)).absolutePath();
    if (!fmt.isEmpty() && !criticality::findProgram(fmt.first()).isEmpty())
        formatter = QFileInfo(fmt.first()).fileName();
    // files above a trusted root that its tools would read: the nearest
    // one's folder is what trusting would clear
    const QStringList above = trust->covers(root) ? trust->strayAbove(root) : QStringList();
    QString target = root;
    if (!above.isEmpty()) {
        target = QFileInfo(above.first()).absolutePath();
        if (target.endsWith(QLatin1String("/.cargo")))
            target.chop(int(qstrlen("/.cargo")));
    }
    // a lone file: its root is its own folder, which holds no project file
    bool lone = false;
    if (root == dir) {
        const Server s = serverTable().value(languageId);
        lone = true;
        for (const QString &m : s.markers + s.loose + QStringList{QStringLiteral(".git")})
            lone = lone && !holds(QDir(root), m);
    }
    return QVariantMap{{QStringLiteral("root"), root},
                       {QStringLiteral("server"), server},
                       {QStringLiteral("formatter"), formatter},
                       {QStringLiteral("trusted"), trust->allows(root) && (dir.isEmpty() || trust->allows(dir))},
                       {QStringLiteral("above"), above},
                       {QStringLiteral("target"), target},
                       {QStringLiteral("offer"), trust->trustable(target)},
                       {QStringLiteral("whyNot"), trust->whyNot(target)},
                       {QStringLiteral("lone"), lone}};
}
