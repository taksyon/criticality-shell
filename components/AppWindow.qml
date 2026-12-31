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
// and is see-through round it (components/WindowShape.qml). Trays that
// slide out of that plate's sides (components/SideTray.qml) go in
// `shapeTrays`, and the outline takes them in as they come out; so does
// what stands out of its top and foot (components/Slate.qml's `ends`).
// What the window holds zooms as a browser zooms a page: Ctrl and plus,
// minus or 0 lays it out at the window's size over the zoom and draws it
// at the zoom, so every part (the text, and every length given with it)
// grows and the rest of the window takes the room left; the zoom is kept
// by window (services/Zoom.qml). A touchpad pinch is the other of a
// browser's zooms: it magnifies the picture about the pointer, with
// nothing laid out again (components/PinchLens.qml), and is not kept.
// Every window has it but over a part that zooms by itself: such a part
// takes the pinch with an OwnPinch, and `pinchable: false` is for a window
// that is to have none anywhere.
FloatingWindow {
    id: frame

    // what the window holds goes on the stage, which the zoom scales
    default property alias content: stage.data

    // the app this is the window of ("": none)
    property string app: ""
    readonly property ShellApp entry: app ? ShellApps.find(app) : null
    // what the shell keeps of it while it comes and goes
    readonly property WindowKeep keeper: app ? Windows.keeper(app) : null
    // The pane that says what it shows, for the window coming back after
    // a restart of the shell: `leaves()` gives an object of it (followed
    // as a binding is), `takes(c)` has that object back once the window is
    // made (services/WindowKeep.qml; the rules are ShellApp's `carries`).
    // null: nothing it shows is lost with it.
    property QtObject shows: null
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
    // (the bar of the screen it is on: a screen can have a side and a
    // size of its own)
    readonly property real roomWidth: (screen?.width ?? Tokens.t(2160)) - Tokens.border.thickness - (Tokens.bar.horizontalOn(screen?.name ?? "") ? Tokens.border.thickness : Tokens.bar.widthOn(screen?.name ?? ""))
    readonly property real roomHeight: (screen?.height ?? Tokens.t(1480)) - Tokens.border.thickness - (Tokens.bar.horizontalOn(screen?.name ?? "") ? Tokens.bar.widthOn(screen?.name ?? "") : Tokens.border.thickness)
    // a size of a window's own held to that room in its shape (a first
    // size of a fixed shape: the assistant's, a phone's)
    function fitted(w: real, h: real): size {
        const k = Math.min(1, roomWidth / w, roomHeight / h);
        return Qt.size(Math.round(w * k), Math.round(h * k));
    }
    // A kept size narrower than the least is no size of this window's: it
    // was given to it as it was made before, and it opens at its first one
    // (the settings window, which was a plain rectangle once). Elsewhere it
    // opens at its least: the text has grown since, say.
    property bool dropsNarrower: false
    // a size is kept for it (it only changes while the window is shut)
    readonly property bool resized: (keeper?.openW ?? 0) >= (dropsNarrower ? Math.max(1, Math.min(minimumSize.width, roomWidth)) : 1) && (keeper?.openH ?? 0) > 0

    // The size is changing (a drag on its edge sends a step at a time),
    // until it has rested a moment: a heavy part (components/ReflowHold)
    // keeps the size it was laid out at meanwhile, since laying it out
    // again at every step is what makes the window lag behind the pointer.
    // Only with windows.holdTextOnResize: off, nothing of this runs.
    // (the size of what it shows against the one it last rested at, read
    // where it is asked: what it shows is given a step's size before the
    // window's own width says so, and a part that follows it hears of the
    // step first)
    readonly property bool resizing: stirred()
    // the size it last rested at: as it came up, or a moment after a
    // resize stopped (and once the held parts took their pictures)
    property size settledSize: Qt.size(0, 0)
    // held parts taking their pictures before they are laid out again:
    // the rest waits for them
    property int picturing: 0
    // The size has rested: a held part takes its picture now (counted in
    // `picturing`), before it is laid out at the new size.
    signal resting

    function stirred(): bool {
        return Config.windows.holdTextOnResize && (contentItem.width !== settledSize.width || contentItem.height !== settledSize.height);
    }

    // The zoom: what the content is laid out at and drawn by (1: as
    // designed). Kept by app; for a window with no app by `zoomAs`, or by
    // its title.
    // (Not `zoom`: Zoom.renderType knows an app window by this name, and
    // other windows have a zoom of their own, the lens's, the map's.)
    property string zoomAs: ""
    readonly property string zoomKey: app || zoomAs || title
    readonly property real appZoom: Zoom.factor(zoomKey)
    // the stage the content is on, and the pinch over it: for the rig,
    // which drives the pinch's handler as a touchpad would
    readonly property Item zoomStage: stage
    readonly property PinchLens lens: glass
    // a pinch has magnified it (Zoom.renderType asks)
    readonly property bool magnified: glass.on
    // The size the content is laid out at: the window's over the zoom.
    // What sizes itself by the window reads these, not the window's own
    // width and height, which are the zoom times larger than its room.
    readonly property real stageWidth: stage.width
    readonly property real stageHeight: stage.height
    readonly property PinchHandler pinch: pincher
    // false: a pinch is never the window's, wherever on it, for a window
    // that is all about a thing with a zoom of its own (the PDF reader's
    // pages, the map)
    property bool pinchable: true
    // The next stop in (1) or out (-1), or back to 100% (0, which ends a
    // pinch too): Ctrl and plus, minus or 0, and what the window holds
    // that offers the same (the editor's menu).
    function zoomBy(dir: int): void {
        if (dir === 0) {
            glass.reset();
            Zoom.set(zoomKey, 1);
        } else
            Zoom.step(zoomKey, dir);
        readout.show();
    }
    // the readout is on show
    readonly property bool zoomShown: readout.shown

    // the cut-corner plate the window is drawn as (a Panel's `plate`),
    // whose outline it takes with the plugin; null: a rectangle
    property CutBox shapePlate: null
    // the trays that slide out of its sides, and what stands out of its
    // top and foot ([SideTray] and a Slate's `ends`, one a side)
    property var shapeTrays: []
    // see-through round its plate
    readonly property bool seeThrough: shaper.active || shaper.coming
    // It opens in a solid colour and goes clear round the plate once the
    // plugin has its shape. A surface asked for as solid can never do that:
    // Hyprland then draws the clear part black, so ask for one that can.
    // (Fixed once the window is made, so by what does not change.)
    surfaceFormat.opaque: !(Hypr.available && shapePlate)
    readonly property WindowShape shape: shaper

    WindowShape {
        id: shaper

        window: frame
        plate: frame.shapePlate
        trays: frame.shapeTrays
        zoom: frame.appZoom
        ground: stage
    }
    // (blur too stays behind the plate, not the clear room round it; the
    // plate's fill has its place in the window, whatever a pinch does)
    // The trays' boxes with it: a Region follows only its item's own place
    // and size, and takes whole pixels.
    component TrayBox: Item {
        property int which: 0
        readonly property rect box: shaper.boxes[which] ?? Qt.rect(0, 0, 0, 0)

        x: Math.floor(box.x)
        y: Math.floor(box.y)
        width: box.width > 0 ? Math.ceil(box.x + box.width) - x : 0
        height: box.width > 0 ? Math.ceil(box.y + box.height) - y : 0
    }
    TrayBox {
        id: oneTray
    }
    TrayBox {
        id: otherTray

        which: 1
    }
    TrayBox {
        id: oneEnd

        which: 2
    }
    TrayBox {
        id: otherEnd

        which: 3
    }
    Region {
        id: plateRegion

        item: plateFill

        Region {
            item: oneTray
        }
        Region {
            item: otherTray
        }
        Region {
            item: oneEnd
        }
        Region {
            item: otherEnd
        }
    }
    HyprlandWindow.visibleMask: seeThrough ? plateRegion : null
    // The plate's own fill is see-through with appearance.transparency,
    // over the window's colour until now; while the window round it is
    // clear, it is laid over this, so the plate stays as opaque as every
    // other app window
    readonly property CutBox shapeFill: plateFill

    CutBox {
        id: plateFill

        z: -1
        visible: frame.seeThrough
        x: shaper.at.x
        y: shaper.at.y
        width: (frame.shapePlate?.width ?? 0) * frame.appZoom
        height: (frame.shapePlate?.height ?? 0) * frame.appZoom
        tl: (frame.shapePlate?.tl ?? 0) * frame.appZoom
        tr: (frame.shapePlate?.tr ?? 0) * frame.appZoom
        br: (frame.shapePlate?.br ?? 0) * frame.appZoom
        bl: (frame.shapePlate?.bl ?? 0) * frame.appZoom
        color: Colours.base
        borderWidth: 0
    }

    // what the content is seen through: the pinch's
    PinchLens {
        id: glass

        anchors.fill: parent
        plate: frame.seeThrough ? plateFill : null
        outline: frame.seeThrough ? shaper.points : []
        rim: frame.shapePlate?.borderColor ?? "transparent"
        rimWidth: frame.shapePlate?.borderWidth ?? 0
    }

    // The content, laid out at the window's size over the zoom and drawn
    // scaled up by it from the top left corner: the same layout a window
    // that much smaller would have, magnified to fill this one. A focus
    // scope, so that what had the keyboard among the content has it still.
    FocusScope {
        id: stage

        parent: glass.pane
        x: glass.shiftX
        y: glass.shiftY
        width: frame.width / frame.appZoom
        height: frame.height / frame.appZoom
        scale: frame.appZoom * glass.power
        transformOrigin: Item.TopLeft
        focus: true

        // A pinch no part of the content has for itself (OwnPinch: the
        // graph's), followed live, about the pointer (its place in the
        // window: the stage moves under it).
        PinchHandler {
            id: pincher

            // This one is a part's: Qt tells both of it. Settled as it
            // begins, since the picture can move a part under the pointer,
            // or out from under it, on the way.
            property bool taken: false

            enabled: frame.pinchable
            target: null
            onActiveChanged: {
                if (!active && !taken)
                    glass.settle();
                taken = active && Zoom.pinchTaken(frame, centroid.scenePosition);
            }
            onScaleChanged: delta => {
                if (taken)
                    return;
                glass.by(delta, centroid.scenePosition);
                readout.show();
            }
        }
        // Ctrl and plus, minus or 0: what nothing inside took for itself
        // (a PDF's page) comes up to here
        Keys.onPressed: e => {
            if (!(e.modifiers & Qt.ControlModifier) || (e.modifiers & (Qt.AltModifier | Qt.MetaModifier)))
                return;
            const k = e.key;
            if (k === Qt.Key_Plus || k === Qt.Key_Equal)
                frame.zoomBy(1);
            else if (k === Qt.Key_Minus || k === Qt.Key_Underscore)
                frame.zoomBy(-1);
            else if (k === Qt.Key_0 && !(e.modifiers & Qt.ShiftModifier))
                frame.zoomBy(0);
            else
                return;
            e.accepted = true;
        }
    }

    // How far the window is zoomed, a moment after each change: a small
    // readout over the top right corner, outside the zoom.
    ZoomReadout {
        id: readout

        // (over the plate, not the clear room beside it)
        anchors.rightMargin: Tokens.t(12) + (frame.seeThrough && frame.shapeTrays.length > 0 ? Math.max(0, frame.width - plateFill.x - plateFill.width) : 0)
        // (both together: how much larger than life it is drawn)
        zoom: frame.appZoom * glass.power
        held: pincher.active && !pincher.taken
    }

    Timer {
        id: settle

        // (a rest, not a motion, but a shell at animation speed 0 wants
        // the text at once too)
        interval: Tokens.anim.slow
        onTriggered: frame.land()
    }

    title: entry?.title ?? ""
    // see-through round the plate while Hyprland draws it in its shape
    color: seeThrough ? "transparent" : Colours.base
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
    // the window knows it is fullscreen). On Hyprland `maximized` is no
    // word on it: it tells every window that it is, so that none draws a
    // title bar, and the keeper goes by what it says itself.
    function report(): void {
        Qt.callLater(tell);
    }
    // (not as it first comes up, nor while unseen: that is no resize;
    // the size it comes to is the settled one at once, as it is at
    // animation speed 0, where a rest of none holds nothing)
    function stir(): void {
        if (!Config.windows.holdTextOnResize)
            return;
        if (backingWindowVisible && settle.interval > 0)
            settle.restart();
        else
            rest();
    }
    // the size has rested: the pictures first, then the held parts go
    function land(): void {
        resting();
        if (picturing === 0)
            rest();
    }
    function rest(): void {
        settle.stop();
        picturing = 0;
        settledSize = Qt.size(contentItem.width, contentItem.height);
    }
    // (the last picture in, with no step since)
    onPicturingChanged: if (picturing === 0 && resizing && !settle.running)
        rest()
    readonly property bool holds: Config.windows.holdTextOnResize
    onHoldsChanged: rest()
    function tell(): void {
        if (backingWindowVisible && !fullscreen && (Hypr.available || !maximized))
            keeper?.sized(width, height);
    }

    // Come back after a restart, it is unseen until it has drawn itself:
    // its keeper is told of each picture until then
    Connections {
        target: frame.contentItem.Window.window
        enabled: frame.keeper?.unsaid ?? false

        function onFrameSwapped(): void {
            if (frame.keeper.drew())
                frame.redraw();
        }
    }
    // one more picture of it, whatever has changed
    function redraw(): void {
        frame.contentItem.Window.window?.update();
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
    onBackingWindowVisibleChanged: {
        glass.reset();
        report();
        rest();
    }
    Component.onCompleted: {
        if (app && !entry)
            console.warn("AppWindow: no app", app);
        if (keeper)
            keeper.window = frame;
        Zoom.enter(zoomKey, frame);
    }
    Component.onDestruction: {
        if (keeper?.window === frame)
            keeper.window = null;
        Zoom.leave(zoomKey, frame);
    }
}
