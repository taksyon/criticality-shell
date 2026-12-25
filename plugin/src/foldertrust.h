// plugin/src/foldertrust.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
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
// starts no server, and Formatter runs nothing, in a folder allows() turns
// down, whichever way the file was opened.
//
// Every path is a real one (links resolved): a folder covers itself and
// what is under it, compared as strings against the real path of where the
// program would run, so a link cannot borrow trust in either direction. A
// trusted folder is kept with its inode and the time it was made (its
// birth time): one deleted and made again at the same path is another
// folder, and covers nothing. (The inode alone would not tell: a folder
// made again at once is commonly given the same one. On a filesystem that
// keeps no birth time it is 0, and the inode is all there is.) "/", the home folder,
// the folders home lies in, and a folder anyone may write to (/tmp) are
// never taken: they would cover what nobody vouched for.
//
// Those tools also read files in the folders above their own (cargo's
// .cargo/config.toml, rustup's rust-toolchain.toml, node_modules, go.work):
// allows() holds a trusted folder while such a file lies in a folder above
// it that is not trusted itself, home and folders only root can write to
// excepted. It is asked at every start and every run, by stat alone.
// One instance for the process: QML's singleton and the C++ gates share it.
class FolderTrust : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // the trusted folders, [{path (real), inode, born (strings of
    // digits)}]; an entry without all three, or one never trustable, is
    // dropped
    Q_PROPERTY(QVariantList folders READ folders WRITE setFolders NOTIFY foldersChanged)

public:
    static FolderTrust *instance();
    static FolderTrust *create(QQmlEngine *, QJSEngine *);

    QVariantList folders() const;
    void setFolders(const QVariantList &v);

    // path with every link resolved; a tail not there yet is kept as given
    Q_INVOKABLE QString realPath(const QString &path) const;
    // the folder's inode as a string, "" when it is not there
    Q_INVOKABLE QString inodeOf(const QString &folder) const;
    // when the folder was made, in nanoseconds since 1970 as a string: "0"
    // where the filesystem keeps no birth time, "" when it is not there
    Q_INVOKABLE QString bornOf(const QString &folder) const;
    // a folder that may be trusted: absolute, and none of the catch-alls
    Q_INVOKABLE bool trustable(const QString &folder) const;
    // why not: "" (it may be), "root", "home", "above-home", "shared"
    // (anyone may write to it), "relative"
    Q_INVOKABLE QString whyNot(const QString &folder) const;
    // the real folder is a trusted one or under one, still the same folder
    Q_INVOKABLE bool covers(const QString &realFolder) const;
    // the files above realFolder, in folders not trusted, that its tools
    // would read too (full paths, the nearest first)
    Q_INVOKABLE QStringList strayAbove(const QString &realFolder) const;
    // covered, and nothing stray above it: a program may run there
    Q_INVOKABLE bool allows(const QString &realFolder) const;

Q_SIGNALS:
    void foldersChanged();

private:
    explicit FolderTrust(QObject *parent = nullptr);

    struct Entry
    {
        QString path;
        quint64 inode = 0;
        quint64 born = 0;
    };
    QList<Entry> m_folders;
};
