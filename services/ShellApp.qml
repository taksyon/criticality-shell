// services/ShellApp.qml
import QtQuick

// One of the shell's own apps, as ShellApps lists them: its key on the
// apparatus rack, how it opens, its window and what the shell keeps of
// it (services/WindowKeep.qml), its IPC target and its launcher command.
// What isn't given is left out (no window, no command).
QtObject {
    id: root

    // its name in code: the rack's key, `ipc call tools run <key>`
    required property string key
    // its key on the apparatus rack: the name on it (what the app is, TEXT
    // EDITOR; its plant name is its window's), its icon, more names to find
    // it by (the plant name's words among them), and its lamp
    property string name: ""
    property string icon: ""
    property string words: ""
    // what it is, in a line (the rack's list shows it)
    property string about: ""
    property color lamp: "transparent"
    // its part of the shell is turned on: off, nothing offers it
    property bool on: true
    // it stands on the apparatus rack: every app does, so that none is
    // forgotten there; one kept off on purpose is also named, with why,
    // in OFF_RACK in tools/rig/checks/check_apparatus.py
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
    // plates and the tool rack away first. (The frame's plates themselves
    // are listed in services/ShellPlates.qml; the on-screen keyboard is
    // marked so here, and is a layer of its own.)
    property bool plate: false

    // its window, a type by its module and name
    // ("qs.modules.files.FilesWindow"): made while isOpen
    property string window: ""
    // Its window is in a process of its own: the name of the app's root
    // (apps/<process>/shell.qml, docs/dev/app-processes.md). The core then
    // makes no window for it; its flag, its keeper and its key work as they
    // do for the others (services/AppProcess.qml)
    property string process: ""
    // what it does with a word its process sends that is not one of
    // CoreLink's (a function of the word and its data)
    property var hears: null
    // its window's title: also how Hyprland and the rig find it, so one
    // app's only and never changed while it runs
    property string title: ""
    // how it closes when that is more than its flag set false (a function)
    property var closes: null
    // asked for while open on another workspace, it comes to you
    property bool follows: true
    // it takes the keyboard through Hyprland as it comes up (for a window
    // opened from a plate, where the compositor leaves the focus)
    property bool grabs: false
    // it opens at the size you last gave it
    property bool keepsSize: true
    // ... for the login session only: the first time in a session its
    // window opens at its own first size (AppWindow's firstWidth and
    // firstHeight), whatever an earlier session left in windows.json
    // (services/Windows.qml)
    property bool sessionSize: false
    // Left open when the shell restarts, it is put up again where it was
    // (windows.comeBack). Every app with a window of its own does: one
    // with no title is no window but a layer over the whole screen (the
    // mimic panel, the cheatsheet), which takes the keyboard from all
    // else, and would come up over whatever you are at by then. The file
    // picker, the darkroom and the tool rack's windows (but TRIM VIDEO)
    // have no entry here and so no keeper: what asked for a file is gone
    // with the shell, a shot's plates are its frame's, and the tools keep
    // no place.
    property bool comesBack: window !== "" && title !== ""
    // ... with windows.comeBack off too
    property bool alwaysBack: false
    // its file for that in $XDG_RUNTIME_DIR ("": criticality-window-<key>)
    property string keptAs: ""
    // What is kept with its place (a function giving an object, followed
    // as a binding is), and that given back before it is put up again (a
    // function of it), for what its service holds. What its pane holds the
    // pane says itself (components/AppWindow.qml, `shows`). Only what is
    // not on disk already; nothing secret (a passphrase, a feed's
    // address); and nothing given back may do again what you did (a scan,
    // a commit, a download). A file gone since is not given back.
    property var carries: null
    property var resumes: null
    // an IPC target of its own: toggle, open and close
    property string ipc: ""
    // its launcher command (":" and it), and what the launcher says of it
    property string command: ""
    property string commandIcon: icon
    property string detail: ""

    // it opens by itself, not as one of the tool rack's tools
    readonly property bool openable: opens !== null || holder !== root || window !== ""

    // the flag alone
    function raise(): void {
        if (holder && flag)
            holder[flag] = true;
    }

    function open(): void {
        const was = isOpen;
        if (opens)
            opens();
        else
            raise();
        // open already: it takes the keyboard, or comes to you
        if (was)
            summon(false);
    }

    function close(): void {
        if (closes)
            closes();
        else if (holder && flag)
            holder[flag] = false;
    }

    // Open it, bring it here or give it the keyboard; with `toggle`,
    // shut it once it is here; with `over`, float it if it is tiled, so
    // that it comes over the floating windows (its keeper,
    // services/WindowKeep.qml). An app with no title opens and shuts.
    function summon(toggle: bool, over = false): void {
        const k = title ? Windows.keeper(key) : null;
        if (k)
            k.summon(toggle, over);
        else if (!isOpen)
            raise();
        else if (toggle)
            close();
    }

    function toggle(): void {
        if (isOpen)
            summon(true);
        else
            open();
    }
}
