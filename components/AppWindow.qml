// components/AppWindow.qml
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services

// THE FRAME of the shell's own windows: a floating window in the shell's
// colour. A window says which app it is (`app`, its key in
// services/ShellApps.qml), its smallest size and what it shows. The frame
// takes the title from the entry, opens at the settings window's share
// of the screen or at the size you last gave it, and shuts through the
// entry. What outlives the window (it follows you, its size) is the
// app's keeper (services/WindowKeep.qml).
// A window with no entry leaves `app` out and says its own title and
// onClosed. The frame draws nothing and takes no key, and no window
// goes on Escape: you close it, or its key or its IPC target does.
// A window drawn as one cut-corner plate names it (`shapePlate`): with
// the shell's Hyprland plugin the window then takes the plate's outline
// and is see-through round it (components/WindowShape.qml).
FloatingWindow {
    id: frame

    // the app this is the window of ("": none)
    property string app: ""
    readonly property ShellApp entry: app ? ShellApps.find(app) : null
    // what the shell keeps of it while it comes and goes
    readonly property WindowKeep keeper: app ? Windows.keeper(app) : null
    // the share of each side of the screen it opens at: settings.size is
    // a share of the screen's area, kept in the screen's shape
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    // the size it opens at with none kept (a window with a size of its
    // own says these)
    property real firstWidth: Math.round((screen?.width ?? Tokens.t(2160)) * share)
    property real firstHeight: Math.round((screen?.height ?? Tokens.t(1480)) * share)
    // What the bar and the frame leave of the screen to windows: its size
    // less their edges (modules/drawers/ContentWindow.qml's exclusive
    // zones; the bar's whole width wherever it is, shown or not).
    readonly property real roomWidth: (screen?.width ?? Tokens.t(2160)) - Tokens.border.thickness - (Tokens.bar.horizontal ? Tokens.border.thickness : Tokens.bar.width)
    readonly property real roomHeight: (screen?.height ?? Tokens.t(1480)) - Tokens.border.thickness - (Tokens.bar.horizontal ? Tokens.bar.width : Tokens.border.thickness)
    // a size of a window's own held to that room in its shape (a first
    // size of a fixed shape: the assistant's, a phone's)
    function fitted(w: real, h: real): size {
        const k = Math.min(1, roomWidth / w, roomHeight / h);
        return Qt.size(Math.round(w * k), Math.round(h * k));
    }
    // a size is kept for it (it only changes while the window is shut)
    readonly property bool resized: (keeper?.openW ?? 0) > 0 && (keeper?.openH ?? 0) > 0

    // The size is changing (a drag on its edge sends a step at a time),
    // until it has rested a moment: a heavy pane holds its text's width
    // meanwhile, since laying it out again at every step is what makes
    // the window lag behind the pointer.
    // (a flag of its own: settle.running drops for a moment at each
    // restart, which would let the text go at every step)
    property bool resizing: false
    // what a heavy pane is to do: hold its text while resizing, when
    // windows.holdTextOnResize says so
    readonly property bool holdText: resizing && Config.windows.holdTextOnResize

    // the cut-corner plate the window is drawn as (a Panel's `plate`),
    // whose outline it takes with the plugin; null: a rectangle
    property CutBox shapePlate: null
    readonly property WindowShape shape: shaper

    WindowShape {
        id: shaper

        window: frame
        plate: frame.shapePlate
    }
    // (blur too stays behind the plate, not the clear room round it)
    Region {
        id: plateRegion

        item: frame.shapePlate
    }
    HyprlandWindow.visibleMask: shaper.active ? plateRegion : null
    // The plate's own fill is see-through with appearance.transparency,
    // over the window's colour until now; while the window round it is
    // clear, it is laid over this, so the plate stays as opaque as every
    // other app window
    readonly property CutBox shapeFill: plateFill

    CutBox {
        id: plateFill

        z: -1
        visible: shaper.active
        x: shaper.at.x
        y: shaper.at.y
        width: frame.shapePlate?.width ?? 0
        height: frame.shapePlate?.height ?? 0
        tl: frame.shapePlate?.tl ?? 0
        tr: frame.shapePlate?.tr ?? 0
        br: frame.shapePlate?.br ?? 0
        bl: frame.shapePlate?.bl ?? 0
        color: Colours.base
        borderWidth: 0
    }

    Timer {
        id: settle

        // (a rest, not a motion, but a shell at animation speed 0 wants
        // the text at once too)
        interval: Tokens.anim.slow
        onTriggered: frame.resizing = false
    }

    title: entry?.title ?? ""
    // see-through round the plate while Hyprland draws it in its shape
    color: shaper.active ? "transparent" : Colours.base
    // (a size kept on a larger screen is held to the one it opens on)
    implicitWidth: Math.max(minimumSize.width, resized ? Math.min(keeper.openW, screen?.width ?? keeper.openW) : firstWidth)
    implicitHeight: Math.max(minimumSize.height, resized ? Math.min(keeper.openH, screen?.height ?? keeper.openH) : firstHeight)

    // Shut from inside, by a close key of its own (never Escape, which
    // is for what the window holds): the same as closed by you, so
    // onClosed runs and the window goes. Hiding it would leave it open
    // and out of sight.
    function dismiss(): void {
        closed();
    }
    // The window's size, as it changes: its keeper's to know. Not the
    // whole screen's while it is fullscreen or maximised, which is no
    // size you gave it (said a moment later: the size changes before
    // the window knows it is fullscreen).
    function report(): void {
        Qt.callLater(tell);
    }
    // (not as it first comes up: that is no resize)
    // (and only with the setting on: off, no window keeps a timer going
    // for a flag nothing reads)
    function stir(): void {
        if (backingWindowVisible && Config.windows.holdTextOnResize) {
            resizing = true;
            settle.restart();
        }
    }
    function tell(): void {
        if (backingWindowVisible && !fullscreen && !maximized)
            keeper?.sized(width, height);
    }

    // (not while the shell itself is going: a window that shuts then was
    // not shut by you)
    onClosed: if (entry && !ShellApps.leaving)
        entry.close()
    onWidthChanged: {
        report();
        stir();
    }
    onHeightChanged: {
        report();
        stir();
    }
    onBackingWindowVisibleChanged: report()
    Component.onCompleted: if (app && !entry)
        console.warn("AppWindow: no app", app)
}
