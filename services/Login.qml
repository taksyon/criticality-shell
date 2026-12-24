// services/Login.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Which login session this shell is in, and whether a shell has run in it
// before this one (a restart of the shell, a rebuild that restarts it, a
// reload) or this is the first (a new login, a new Hyprland). Each shell
// leaves its Hyprland's instance in a file in $XDG_RUNTIME_DIR, which goes
// when the session does (it is made anew as you log in; a new Hyprland is
// a new session too), so a shell that finds its own instance there was
// restarted within the session. The file is read and written once, as
// this is made: what the shell before left is kept in `before`.
// What keeps state for the session only reads this: the assistant's
// window size (services/Windows.qml), keep awake (services/KeepAwake.qml).
Singleton {
    id: root

    // this session's Hyprland instance
    readonly property string instance: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "session"
    // what the shell before this one left in the file: "" for no file (a
    // new login, or a shell from before the file was written)
    readonly property string before: d.before
    // a shell of this session has run before this one
    readonly property bool restarted: d.before === instance

    QtObject {
        id: d

        property string before: ""
    }

    FileView {
        id: file

        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-windows-session"
        blockLoading: true
        printErrors: false
    }

    Component.onCompleted: {
        d.before = file.text().trim();
        file.setText(root.instance + "\n");
    }
}
