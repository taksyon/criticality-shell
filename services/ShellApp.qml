// services/ShellApp.qml
import QtQuick

// One of the shell's own apps, as ShellApps lists them: its key on the
// apparatus rack, how it opens, its window, its IPC target and its
// launcher command. What isn't given is left out (no window, no command).
QtObject {
    id: root

    // its name in code: the rack's key, `ipc call tools run <key>`
    required property string key
    // its key on the apparatus rack: the name on it, its icon, more names
    // to find it by, and its lamp
    property string name: ""
    property string icon: ""
    property string words: ""
    // what it is, in a line (the rack's list shows it)
    property string about: ""
    property color lamp: "transparent"
    // its part of the shell is turned on: off, nothing offers it
    property bool on: true
    // it stands on the apparatus rack (some of the tool rack's own don't)
    property bool rack: true

    // Whether it is open: the flag that holds that, as an object and the
    // name of a bool property of it. open() and close() set it. An app
    // with no flag elsewhere keeps its own (`shown`).
    property QtObject holder: root
    property string flag: "shown"
    property bool shown: false
    property bool isOpen: holder && flag ? holder[flag] === true : false

    // how it opens when that is more than its flag set (a function)
    property var opens: null
    // A plate of the frame, which the apparatus rack opens itself. The
    // rest go by the frame (ShellState.toolRunRequested), which puts its
    // plates and the tool rack away first.
    property bool plate: false

    // its window, a type by its module and name
    // ("qs.modules.files.FilesWindow"): made while isOpen
    property string window: ""
    // its window's title: also how Hyprland and the rig find it, so one
    // app's only and never changed while it runs
    property string title: ""
    // how it closes when that is more than its flag set false (a function)
    property var closes: null
    // an IPC target of its own: toggle, open and close
    property string ipc: ""
    // its launcher command (":" and it), and what the launcher says of it
    property string command: ""
    property string commandIcon: icon
    property string detail: ""

    // it opens by itself, not as one of the tool rack's tools
    readonly property bool openable: opens !== null || holder !== root || window !== ""

    function open(): void {
        if (opens)
            opens();
        else if (holder && flag)
            holder[flag] = true;
    }

    function close(): void {
        if (closes)
            closes();
        else if (holder && flag)
            holder[flag] = false;
    }

    function toggle(): void {
        if (isOpen)
            close();
        else
            open();
    }
}
