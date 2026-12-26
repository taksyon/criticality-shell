// plugin/src/codefiles.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// What the text editor needs to know about a file before it opens it: is it
// there, is it text, can it be written, what language is it, and which
// project does it belong to.
//
// probe(path) answers in one map:
//   exists, dir, size, writable (the resolved target, so a Home Manager link
//   into the store is not), text, reason ("" or why it won't open: "large",
//   "binary", "unreadable", "missing"), language (the syntax definition's
//   name, "Nix"), languageId (the language server's name for it, "nix") and
//   real (the path with links, "." and ".." resolved; "" when it is not
//   there).
// A file is text when its first 64 KiB hold no NUL byte and are UTF-8 or
// MIME-typed as text (those load as Latin-1). Over maxBytes it is "large".
//
// Languages come from KSyntaxHighlighting's definitions: by file name first,
// then by MIME type (which reads a script's #! line).
class CodeFiles : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // probe()'s "large" limit; 0 means none
    Q_PROPERTY(qint64 maxBytes READ maxBytes WRITE setMaxBytes NOTIFY maxBytesChanged)

public:
    explicit CodeFiles(QObject *parent = nullptr);

    qint64 maxBytes() const { return m_maxBytes; }
    void setMaxBytes(qint64 v);

    Q_INVOKABLE QVariantMap probe(const QString &path) const;
    // the nearest folder at or above path holding any of markers ("" if none)
    Q_INVOKABLE QString projectRoot(const QString &path, const QStringList &markers) const;
    // the syntax definition's name for a file, "" if none fits
    Q_INVOKABLE QString languageOf(const QString &path) const;
    // the LSP language id for a definition name ("C++" -> "cpp")
    Q_INVOKABLE QString languageId(const QString &definitionName) const;
    // every definition's name, sorted (the hidden ones left out)
    Q_INVOKABLE QStringList languages() const;
    // where a program is on PATH (or the path itself, when it names a file
    // that can be run); "" when there is none (editor.engine's nvim)
    Q_INVOKABLE QString which(const QString &program) const;
    // unsaved edits of `path` are kept in `dir` (CodeDocument's backupDir)
    Q_INVOKABLE bool hasCopy(const QString &dir, const QString &path) const;

    // shared with CodeDocument
    static QString languageIdFor(const QString &definitionName);
    static QString definitionFor(const QString &path);
    // what the first bytes of a file say: "" text, "binary", or "latin1"
    // (text, but not UTF-8)
    static QString sniff(const QByteArray &head, const QString &path);

Q_SIGNALS:
    void maxBytesChanged();

private:
    qint64 m_maxBytes = 4 * 1024 * 1024;
};
