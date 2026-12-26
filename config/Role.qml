// config/Role.qml
pragma Singleton

import QtQuick
import Quickshell

// What this process is: the core (the bar, the frame, the servers), or one
// app of the shell's run as a Quickshell of its own (apps/<name>/shell.qml,
// docs/dev/app-processes.md). The root file says which, by a pragma that
// sets CRITICALITY_ROLE before anything is read, so it can't be started
// as the wrong one; a program either starts does not inherit it (Quickshell
// starts them without its pragmas, the plugin's Terminal and language
// servers leave it out).
//
// An app holds only the services its folder links, so most of the core is
// not there to be asked. This is for the few files both load: a part of
// one that is the core's alone is either behind `Role.core`, or taken out
// of the file as it is read, between
//   //@ if env("CRITICALITY_ROLE") !== "app"
//   //@ endif
// (Quickshell's own preprocessor: nothing of it is compiled in an app).
// A GlobalShortcut or an IpcHandler of the core's always goes the second
// way: Hyprland ends a client that asks for a shortcut already taken.
Singleton {
    readonly property bool app: Quickshell.env("CRITICALITY_ROLE") === "app"
    readonly property bool core: !app
    // the app's name: its folder under apps/, which is its key in
    // services/ShellApps.qml. "" in the core
    readonly property string name: app ? Quickshell.env("CRITICALITY_APP") || "app" : ""
}
