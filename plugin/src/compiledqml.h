// plugin/src/compiledqml.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QtQml/qqmlextensionplugin.h>

// The module's plugin, written out (Qt would generate one) for the sake of
// one more job as it is loaded: giving Qt the shell's QML and JS files
// compiled when the package was built, so a start need not parse them.
//
// Qt's own ways in are shut. Quickshell loads the shell from qs: URLs, and
// Qt reads a .qmlc beside a file, or its disk cache, for file: and qrc:
// URLs alone. What is left is the lookup that code from qmlcachegen adds to
// (a function from a URL to a compiled unit, asked before the file is).
//
// A unit is a file in `compiled/<Qt's version>/` beside this library, named
// after the SHA-256 of the text it was compiled from (compile-qml.cmake). The
// lookup asks Quickshell for the file, as Qt would, hashes what it is given
// and looks for that name, so a unit can only ever stand in for the text it
// was made from: no time stamp, path or version of the shell comes into it.
// A text with no unit (a file edited since the build, another shell's) is
// loaded as it always was.
//
// Asking Quickshell, not the disk, is for the files with `//@ if` lines, of
// which it gives Qt another text in the shell than in an app's process
// (docs/dev/app-processes.md). The build makes a unit of each.
//
// The bytecode is private to one version of Qt, so the directory looked in
// is named after the one that is running: under any other than the build's
// there is nothing there. (QML_DISABLE_DISK_CACHE=1, Qt's own switch, turns
// the lookup off.)
class CriticalityPlugin : public QQmlEngineExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlEngineExtensionInterface_iid)

public:
    explicit CriticalityPlugin(QObject *parent = nullptr);
    void initializeEngine(QQmlEngine *engine, const char *uri) override;
};
