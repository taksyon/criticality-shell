// plugin/src/foldertrust.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// The folders the user trusted the editor's language servers and formatters
// to run in (services/EditorTrust keeps them in editortrust.json and sets
// folders). A server or a formatter runs the folder's own code: rust-analyzer
// runs cargo and so build.rs and proc macros, and rustup's proxy picks the
// binary from the folder's rust-toolchain.toml; gopls follows go.mod's
// toolchain, lua-language-server loads the plugins .luarc.json names, a
// formatter such as prettier loads the project's plugins. So LanguagePool
// starts no server, and Formatter runs nothing, for a folder that is not
// covered here, whichever way the file was opened.
//
// Every path is a real one (links resolved): a folder covers itself and
// what is under it, compared as strings against the real path of where the
// program would run, so a link cannot borrow trust in either direction.
// "/" and the home folder are never taken: they would cover everything.
// One instance for the process: QML's singleton and the C++ gates share it.
class FolderTrust : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // the trusted folders, real paths ("/", home and relative ones dropped)
    Q_PROPERTY(QStringList folders READ folders WRITE setFolders NOTIFY foldersChanged)

public:
    static FolderTrust *instance();
    static FolderTrust *create(QQmlEngine *, QJSEngine *);

    QStringList folders() const { return m_folders; }
    void setFolders(const QStringList &v);

    // path with every link resolved; a tail not there yet is kept as given
    Q_INVOKABLE QString realPath(const QString &path) const;
    // a folder that may be trusted: absolute, not "/" and not home
    Q_INVOKABLE bool trustable(const QString &folder) const;
    // the real folder is a trusted one or under one
    Q_INVOKABLE bool covers(const QString &realFolder) const;

Q_SIGNALS:
    void foldersChanged();

private:
    explicit FolderTrust(QObject *parent = nullptr);

    QStringList m_folders;
};
