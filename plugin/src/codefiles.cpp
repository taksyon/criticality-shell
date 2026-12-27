// plugin/src/codefiles.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codefiles.h"
#include "codedocument.h"
#include "plainfile.h"
#include "codehighlighter.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QMimeDatabase>
#include <QStandardPaths>
#include <QStringDecoder>
#include <KSyntaxHighlighting/Definition>

namespace {

constexpr qint64 SniffBytes = 64 * 1024;

} // namespace

CodeFiles::CodeFiles(QObject *parent) : QObject(parent) {}

void CodeFiles::setMaxBytes(qint64 v)
{
    if (v == m_maxBytes)
        return;
    m_maxBytes = v;
    Q_EMIT maxBytesChanged();
}

QString CodeFiles::sniff(const QByteArray &head, const QString &path)
{
    if (head.contains('\0'))
        return QStringLiteral("binary");
    // stateful, so a character cut off at the end of the sample isn't an error
    QStringDecoder utf8(QStringDecoder::Utf8);
    (void)QString(utf8.decode(head));
    if (!utf8.hasError())
        return QString();
    const QMimeType mime = QMimeDatabase().mimeTypeForFileNameAndData(path, head);
    if (mime.inherits(QStringLiteral("text/plain")))
        return QStringLiteral("latin1");
    return QStringLiteral("binary");
}

QString CodeFiles::definitionFor(const QString &path)
{
    auto &repo = criticality::syntaxRepository();
    KSyntaxHighlighting::Definition def = repo.definitionForFileName(path);
    if (!def.isValid()) {
        // no telling name: what the content says (a #! line, a known header)
        const QMimeType mime = QMimeDatabase().mimeTypeForFile(path);
        def = repo.definitionForMimeType(mime.name());
        if (!def.isValid()) {
            for (const QString &parent : mime.allAncestors()) {
                if (parent == QLatin1String("text/plain"))
                    break;
                def = repo.definitionForMimeType(parent);
                if (def.isValid())
                    break;
            }
        }
    }
    return def.isValid() ? def.name() : QString();
}

QString CodeFiles::languageIdFor(const QString &name)
{
    // the ids language servers know (the LSP spec's list); anything else is
    // its definition name in lower case
    static const QHash<QString, QString> ids = {
        {QStringLiteral("C++"), QStringLiteral("cpp")},
        {QStringLiteral("C"), QStringLiteral("c")},
        {QStringLiteral("ISO C++"), QStringLiteral("cpp")},
        {QStringLiteral("Objective-C"), QStringLiteral("objective-c")},
        {QStringLiteral("Objective-C++"), QStringLiteral("objective-cpp")},
        {QStringLiteral("C#"), QStringLiteral("csharp")},
        // (what .vb files are coloured by)
        {QStringLiteral("MonoBasic"), QStringLiteral("vb")},
        {QStringLiteral("Bash"), QStringLiteral("shellscript")},
        {QStringLiteral("Zsh"), QStringLiteral("shellscript")},
        {QStringLiteral("Fish"), QStringLiteral("fish")},
        {QStringLiteral("JavaScript"), QStringLiteral("javascript")},
        {QStringLiteral("JavaScript React (JSX)"), QStringLiteral("javascriptreact")},
        {QStringLiteral("TypeScript"), QStringLiteral("typescript")},
        {QStringLiteral("TypeScript React (TSX)"), QStringLiteral("typescriptreact")},
        {QStringLiteral("Python"), QStringLiteral("python")},
        {QStringLiteral("Nix"), QStringLiteral("nix")},
        {QStringLiteral("QML"), QStringLiteral("qml")},
        {QStringLiteral("Lua"), QStringLiteral("lua")},
        {QStringLiteral("Go"), QStringLiteral("go")},
        {QStringLiteral("Rust"), QStringLiteral("rust")},
        {QStringLiteral("Markdown"), QStringLiteral("markdown")},
        {QStringLiteral("YAML"), QStringLiteral("yaml")},
        {QStringLiteral("TOML"), QStringLiteral("toml")},
        {QStringLiteral("CMake"), QStringLiteral("cmake")},
        {QStringLiteral("JSON"), QStringLiteral("json")},
        {QStringLiteral("CSS"), QStringLiteral("css")},
        {QStringLiteral("SCSS"), QStringLiteral("scss")},
        {QStringLiteral("HTML"), QStringLiteral("html")},
        {QStringLiteral("XML"), QStringLiteral("xml")},
        {QStringLiteral("Dockerfile"), QStringLiteral("dockerfile")},
        {QStringLiteral("Makefile"), QStringLiteral("makefile")},
        {QStringLiteral("INI Files"), QStringLiteral("ini")},
        {QStringLiteral("Diff"), QStringLiteral("diff")},
        {QStringLiteral("LaTeX"), QStringLiteral("latex")},
        {QStringLiteral("SQL"), QStringLiteral("sql")},
        {QStringLiteral("SQL (MySQL)"), QStringLiteral("sql")},
        {QStringLiteral("SQL (PostgreSQL)"), QStringLiteral("sql")},
        {QStringLiteral("Java"), QStringLiteral("java")},
        {QStringLiteral("Kotlin"), QStringLiteral("kotlin")},
        {QStringLiteral("Haskell"), QStringLiteral("haskell")},
        {QStringLiteral("Ruby"), QStringLiteral("ruby")},
        {QStringLiteral("PHP/PHP"), QStringLiteral("php")},
        {QStringLiteral("Zig"), QStringLiteral("zig")},
        {QStringLiteral("GLSL"), QStringLiteral("glsl")},
        {QStringLiteral("Swift"), QStringLiteral("swift")},
        {QStringLiteral("Dart"), QStringLiteral("dart")},
        {QStringLiteral("Elixir"), QStringLiteral("elixir")},
        {QStringLiteral("Erlang"), QStringLiteral("erlang")},
        {QStringLiteral("OCaml"), QStringLiteral("ocaml")},
        {QStringLiteral("Perl"), QStringLiteral("perl")},
        {QStringLiteral("PowerShell"), QStringLiteral("powershell")},
        {QStringLiteral("R Script"), QStringLiteral("r")},
        {QStringLiteral("Scala"), QStringLiteral("scala")},
        {QStringLiteral("Vue"), QStringLiteral("vue")},
        {QStringLiteral("Svelte"), QStringLiteral("svelte")},
    };
    if (name.isEmpty())
        return QString();
    return ids.value(name, name.toLower());
}

bool CodeFiles::hasCopy(const QString &dir, const QString &path) const
{
    const QString at = CodeDocument::copyOf(dir, path);
    return !at.isEmpty() && QFileInfo::exists(at);
}

QString CodeFiles::which(const QString &program) const
{
    if (program.isEmpty())
        return {};
    if (program.contains(QLatin1Char('/'))) {
        const QFileInfo info(program);
        return info.isFile() && info.isExecutable() ? info.absoluteFilePath() : QString();
    }
    return QStandardPaths::findExecutable(program);
}

QVariantMap CodeFiles::probe(const QString &path) const
{
    QVariantMap out;
    const QFileInfo info(path);
    const bool exists = info.exists();
    out[QStringLiteral("exists")] = exists;
    out[QStringLiteral("dir")] = info.isDir();
    out[QStringLiteral("size")] = exists ? info.size() : 0;
    out[QStringLiteral("real")] = exists ? info.canonicalFilePath() : QString();
    if (exists) {
        const QFileInfo target(info.canonicalFilePath());
        out[QStringLiteral("writable")] = target.isWritable();
    } else {
        out[QStringLiteral("writable")] = QFileInfo(info.absolutePath()).isWritable();
    }
    const QString language = info.isDir() ? QString() : definitionFor(path);
    out[QStringLiteral("language")] = language;
    out[QStringLiteral("languageId")] = languageIdFor(language);

    QString reason;
    bool text = false;
    if (!exists) {
        reason = QStringLiteral("missing");
    } else if (!info.isDir()) {
        // (a device or a pipe is never opened: a FIFO would block the open)
        QByteArray head;
        const criticality::PlainRead r = criticality::readPlainHead(path, SniffBytes, &head);
        if (r == criticality::PlainRead::Special) {
            reason = QStringLiteral("special");
        } else if (r != criticality::PlainRead::Ok) {
            reason = QStringLiteral("unreadable");
        } else {
            const QString kind = sniff(head, path);
            text = kind != QLatin1String("binary");
            if (!text)
                reason = kind;
            else if (m_maxBytes > 0 && info.size() > m_maxBytes)
                reason = QStringLiteral("large");
        }
    }
    out[QStringLiteral("text")] = text;
    out[QStringLiteral("reason")] = reason;
    return out;
}

QString CodeFiles::projectRoot(const QString &path, const QStringList &markers) const
{
    if (path.isEmpty() || markers.isEmpty())
        return QString();
    const QFileInfo info(path);
    QDir dir(info.isDir() ? info.absoluteFilePath() : info.absolutePath());
    while (true) {
        for (const QString &marker : markers) {
            if (!marker.isEmpty() && QFileInfo::exists(dir.filePath(marker)))
                return dir.absolutePath();
        }
        if (dir.isRoot() || !dir.cdUp())
            return QString();
    }
}

QString CodeFiles::languageOf(const QString &path) const
{
    return definitionFor(path);
}

QString CodeFiles::languageId(const QString &definitionName) const
{
    return languageIdFor(definitionName);
}

QStringList CodeFiles::languages() const
{
    QStringList names;
    for (const auto &def : criticality::syntaxRepository().definitions()) {
        if (!def.isHidden())
            names.append(def.name());
    }
    names.sort(Qt::CaseInsensitive);
    return names;
}
