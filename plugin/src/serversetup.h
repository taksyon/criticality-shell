// plugin/src/serversetup.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QJsonObject>
#include <QJsonValue>
#include <QString>
#include <QStringList>

// What a language server needs beyond its command to be of use in one
// project folder: the things an editor's plugin for that server would know.
// LanguagePool asks once per server it starts.
//
// clangd. It finds a compile_commands.json in a folder above the file or
// in that folder's build/ by itself; one a level down under another name
// (build-debug, out, cmake-build-*) is pointed at with
// --compile-commands-dir. A database written by CMake inside a Nix shell
// names a wrapped compiler that gets its include folders from the shell's
// environment (NIX_CFLAGS_COMPILE), which clangd never sees: every header
// of a dependency is then "not found". CMake kept those folders
// (CMAKE_<LANG>_IMPLICIT_INCLUDE_DIRECTORIES in the build folder's
// CMakeFiles/*/CMake<LANG>Compiler.cmake); the ones that aren't the
// compiler's own or the C library's go to clangd in CPATH. Without any
// database or compile_flags.txt, `note` says clangd is guessing.
//
// rust-analyzer. Outside a Cargo project (no Cargo.toml, no
// rust-project.json above the file) it finds no workspace and says nothing
// about any file; the folder's .rs files are then named to it as detached
// files (initializationOptions.detachedFiles), which it reads one by one
// with the standard library, and `note` says so.
//
// qmlls. It looks for modules in its own Qt's folder only, which on Nix
// holds no QtQuick: it gets -E and, in QML_IMPORT_PATH, the folders the
// shell itself imports from (its wrapper's NIXPKGS_QT6_QML_IMPORT_PATH,
// QML_IMPORT_PATH and QML2_IMPORT_PATH, Qt 5's left out). A Quickshell
// configuration (a shell.qml in the project folder) imports its own
// folders as qs.<folder>, modules Quickshell makes up as it loads: a tree
// of qmldir files naming them is written under
// $XDG_CACHE_HOME/criticality/qmlls and put first. --no-cmake-calls keeps
// it from running a project's build behind the user's back.
//
// pylsp. It looks names up (jedi) in the Python it runs in itself: the
// standard library, and nothing the project installed (on Nix its Python
// is one of its own in the store, never the user's). It is named the
// project's Python (pylsp.plugins.jedi.environment): the virtual
// environment in the project folder (.venv, venv, env or .env, with a
// pyvenv.cfg), else the python3 on PATH. Not when the shell itself runs
// inside an environment (VIRTUAL_ENV, CONDA_PREFIX): jedi takes that one.
//
// deno. Its server does nothing in a folder without a deno.json until the
// client's settings say `enable`: `settings` answers its
// workspace/configuration.
//
// jdtls. It keeps an index of each project in a data folder, which its own
// script names after the last part of the project's path: two projects
// called app would share one, and only one server may hold it. It is given
// one of the project's own, under $XDG_CACHE_HOME/criticality/jdtls.
namespace criticality {

struct ServerSetup
{
    // after the command's own arguments
    QStringList arguments;
    // set over the child's environment
    QHash<QString, QString> environment;
    // initialize's initializationOptions (undefined: none)
    QJsonValue options = QJsonValue(QJsonValue::Undefined);
    // the answers to workspace/configuration, by section ("deno")
    QJsonObject settings;
    // what the server can't do in this folder and what would help, a
    // sentence for the status strip ("" nothing to say)
    QString note;
    // what was found for it ("compile_commands.json in build")
    QString detail;
};

// May write the qs.* module tree (qmlls in a Quickshell configuration).
ServerSetup serverSetup(const QStringList &argv, const QString &root);

// The folder the compile database for a project folder is in: root itself,
// its build/, or the one folder a level down that has one ("" none; the
// newest when several do).
QString compileDatabaseDir(const QString &root);

// The include folders CMake found the compiler to search on its own, as
// noted in a build folder, without the compiler's own and the C library's.
QStringList cmakeImplicitIncludes(const QString &buildDir);

// The qs.* modules of the Quickshell configuration in root, written as a
// tree of qmldir files into dir (emptied first): the folder to import
// from, or "" when root has no QML types. `modules` gets their number.
QString writeQuickshellModules(const QString &root, const QString &dir, int *modules = nullptr);

// The workspace a crate belongs to: the outermost folder at or above dir
// whose Cargo.toml has a [workspace] table (dir itself when none does).
QString cargoWorkspace(const QString &dir);

} // namespace criticality
