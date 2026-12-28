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
    // It can be sized by dragging its free edges (p => object, or null
    // while it can't be now): {box: the drawn plate (a child of the item,
    // as `hitbox` is), inset: how far the plate sits inside it at top and
    // bottom (px, optional), or margins: {left, top, right, bottom} (px,
    // optional: the body within the box, past its gussets), edges:
    // {left|right|top|bottom: gain} (the free edges, as the item is laid
    // out before any mirroring; gain 2 on an axis the plate is centred
    // on), width, height: what it holds now (px), least, most: [width,
    // height] (px)}. The frame hangs
    // modules/drawers/PlateGrips.qml on it; the plate reads the size from
    // services/PlateSizes.qml. Not given: it keeps the size it gives itself.
    property var sizing: null
    // It can be dragged along the edge of the frame it comes out of (p =>
    // object, or null while it can't be now): {axis: "x" along the top or
    // the bottom, "y" down a side, edge: "top"|"bottom"|"right" (as the
    // item is laid out before any mirroring), at: where its `hitbox`
    // starts along that axis now, from, to: where it may start at the
    // least and the most, home: where it starts by itself (px, in the
    // item's coordinates), most: as far as it goes just now, where that is
    // short of `to` (optional), corner: it is in the corner at its start,
    // with no gusset there (optional), press: called as it is taken hold
    // of (optional)}. The frame hangs modules/drawers/PlateMover.qml on
    // its `hitbox`; the plate reads its place from PlateSizes.place(). Not
    // given: it stays where it puts itself.
    property var placing: null
    // the property of a singleton that follows it ("ShellState.launcherOpen"),
    // where there is one. For the rig and the docs only: nothing here sets
    // it, that is written by hand where it always was
    property string mirror: ""
    // the IPC target whose `open` brings it out, where there is one. For
    // the rig and the docs only: nothing here makes the target, its
    // IpcHandler is written by hand (ShellState, Chrono...)
    property string ipc: ""
}
