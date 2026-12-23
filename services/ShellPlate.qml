// services/ShellPlate.qml
import QtQuick

// One of the frame's plates, as ShellPlates lists them: what the frame
// (modules/drawers/ContentWindow.qml) needs to know of it to go through
// all of its plates at once. The plate itself is one item per screen, so
// an entry can't hold it: each function here is given the plate's item
// (`p`) on the screen in question. What isn't given, the frame leaves
// alone for that plate (no keys, not put away that way).
QtObject {
    // its name in services/Stacking.qml, in the frame's plateItems and
    // for the rig (root.panel(key), root.plates())
    required property string key
    // what it is, in a few words (for the docs and the rig's messages)
    property string about: ""
    // It stacks: it takes its z from Stacking (`win.layer(key)`), a press
    // on it raises it, and it is one of the frame's `panels` (what lies
    // over what, the probe's plates()). Then it has `isOpen` and a plate
    // (`hitbox`).
    property bool stacks: true
    // what it puts out past its plate, a list of items (p => [Item]): part
    // of it for a press (Raise) and for what lies over what
    property var trays: null
    // it wants the keyboard (p => bool): the frame then takes it, and
    // holds the focus grab
    property var wantsKeys: null
    // It is out, and the close-window key (`panels dismiss`, Super+Q)
    // puts it away (p => bool). A locked plate is not: it stays out and
    // doesn't count, so with only locked plates out the key goes on to
    // close the window.
    property var dismissable: null
    // how that key puts it away (p => void), called for every plate once
    // any is dismissable: a locked one only gives up the keyboard
    property var dismiss: null
    // how a click elsewhere (the frame's focus grab cleared) puts it away
    // (p => void)
    property var clickedAway: null
    // how a window going fullscreen on its screen puts it away (p => void)
    property var fullscreenAway: null
    // the property of a singleton that follows it ("ShellState.launcherOpen"),
    // where there is one. For the rig and the docs only: nothing here sets
    // it, that is written by hand where it always was
    property string mirror: ""
    // the IPC target whose `open` brings it out, where there is one. For
    // the rig and the docs only: nothing here makes the target, its
    // IpcHandler is written by hand (ShellState, Chrono...)
    property string ipc: ""
}
