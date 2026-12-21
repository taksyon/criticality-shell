// plugin/src/languagepool.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "languagepool.h"
#include "childprocess.h"
#include "languageclient.h"

#include <QDir>
#include <QFileInfo>
#include <QQmlEngine>
#include <QTimer>

namespace {

struct Server
{
    const char *command;
    QStringList markers; // the project's marker files, before .git
};

const QHash<QString, Server> &serverTable()
{
    static const QHash<QString, Server> table = {
        {QStringLiteral("nix"), {"nil", {QStringLiteral("flake.nix")}}},
        {QStringLiteral("c"),
         {"clangd", {QStringLiteral("compile_commands.json"), QStringLiteral(".clangd"), QStringLiteral("CMakeLists.txt")}}},
        {QStringLiteral("cpp"),
         {"clangd", {QStringLiteral("compile_commands.json"), QStringLiteral(".clangd"), QStringLiteral("CMakeLists.txt")}}},
        {QStringLiteral("qml"), {"qmlls", {QStringLiteral(".qmlls.ini"), QStringLiteral("CMakeLists.txt")}}},
        {QStringLiteral("lua"), {"lua-language-server", {QStringLiteral(".luarc.json")}}},
        {QStringLiteral("go"), {"gopls", {QStringLiteral("go.mod")}}},
        {QStringLiteral("rust"), {"rust-analyzer", {QStringLiteral("Cargo.toml")}}},
        {QStringLiteral("python"), {"pylsp", {QStringLiteral("pyproject.toml"), QStringLiteral("setup.py")}}},
        {QStringLiteral("javascript"), {"deno lsp", {QStringLiteral("deno.json"), QStringLiteral("package.json")}}},
        {QStringLiteral("typescript"), {"deno lsp", {QStringLiteral("deno.json"), QStringLiteral("package.json")}}},
        {QStringLiteral("shellscript"), {"bash-language-server start", {}}},
        {QStringLiteral("markdown"), {"marksman server", {}}},
        {QStringLiteral("yaml"), {"yaml-language-server --stdio", {}}},
        {QStringLiteral("toml"), {"taplo lsp stdio", {}}},
        {QStringLiteral("cmake"), {"cmake-language-server", {QStringLiteral("CMakeLists.txt")}}},
    };
    return table;
}

const QHash<QString, QString> &formatterTable()
{
    static const QHash<QString, QString> table = {
        {QStringLiteral("nix"), QStringLiteral("nixfmt -")},
        {QStringLiteral("python"), QStringLiteral("black -q -")},
        {QStringLiteral("c"), QStringLiteral("clang-format --assume-filename={file}")},
        {QStringLiteral("cpp"), QStringLiteral("clang-format --assume-filename={file}")},
        {QStringLiteral("go"), QStringLiteral("gofmt")},
        {QStringLiteral("rust"), QStringLiteral("rustfmt --emit stdout --edition 2021")},
        // qmlformat can't read stdin
        {QStringLiteral("qml"), QStringLiteral("qmlformat {temp}")},
        {QStringLiteral("javascript"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("typescript"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("json"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("markdown"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("css"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("yaml"), QStringLiteral("deno fmt --ext={ext} -")},
        {QStringLiteral("lua"), QStringLiteral("stylua -")},
        {QStringLiteral("shellscript"), QStringLiteral("shfmt")},
    };
    return table;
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
            if (QFileInfo::exists(dir.filePath(marker)))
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

LanguagePool::LanguagePool(QObject *parent) : QObject(parent) {}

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

QString LanguagePool::rootFor(const QString &languageId, const QString &path) const
{
    if (path.isEmpty())
        return m_fallbackRoot;
    QString root = nearest(path, serverTable().value(languageId).markers);
    if (root.isEmpty())
        root = nearest(path, {QStringLiteral(".git")});
    if (root.isEmpty()) {
        const QFileInfo info(path);
        root = inside(path, m_fallbackRoot) ? QDir::cleanPath(m_fallbackRoot)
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
                    {QStringLiteral("error"), QString()}};
    if (!m_enabled) {
        out[QStringLiteral("state")] = QStringLiteral("off");
    } else if (argv.isEmpty()) {
        out[QStringLiteral("state")] = QStringLiteral("none");
    } else if (LanguageClient *c = m_clients.value(keyOf(argv, root))) {
        out[QStringLiteral("state")] = c->state();
        out[QStringLiteral("serverName")] = c->serverName();
        out[QStringLiteral("error")] = c->error();
    } else if (criticality::findProgram(argv.first()).isEmpty()) {
        out[QStringLiteral("state")] = QStringLiteral("missing");
        out[QStringLiteral("error")] = QStringLiteral("%1 is not installed").arg(argv.first());
    } else {
        out[QStringLiteral("state")] = QStringLiteral("idle");
    }
    return out;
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
    c->setCommand(argv);
    c->setRoot(root);
    c->setLanguageId(languageId);
    c->setStartTimeout(m_startTimeout);
    m_clients.insert(key, c);
    connect(c, &LanguageClient::stateChanged, this, [this, c] {
        Q_EMIT clientsChanged();
        if (!c->isAlive() && m_clients.values().contains(c)) {
            armIdle(c);
            bump();
        }
    });
    connect(c, &LanguageClient::progressChanged, this, &LanguagePool::clientsChanged);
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
    const auto clients = m_clients.values();
    for (LanguageClient *c : clients) {
        if (c->languageId() == languageId)
            retire(c);
    }
}

void LanguagePool::stopAll()
{
    const auto clients = m_clients.values();
    for (LanguageClient *c : clients)
        retire(c);
}
