// components/WindowShape.qml
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services

// A window's outline for Hyprland: the cut-corner plate the window is drawn
// as (a CutBox, a Panel's `plate`), given to the hyprshapes Hyprland plugin
// (hl.plugin.hyprshapes.set) so that the border, the shadow and,
// with pointer pass-through, the clicks follow the plate's corners instead
// of the window's box. AppWindow makes one for every window and it does
// nothing until the window names its plate. While `active`, the window is
// to be see-through round the plate (AppWindow does that), since the plugin
// never cuts a window's picture itself. Without it, with the
// setting off, or where it leaves a window a rectangle
// (fullscreen, maximised, grouped, tiled with windows.shapes.tiled off),
// nothing is sent and the window is drawn as it always was.
Scope {
    id: root

    // the window, and the plate it is drawn as (null: no shape)
    property QsWindow window: null
    property CutBox plate: null
    // the window's zoom (AppWindow's): the plate is drawn that much larger
    // than its own size says
    property real zoom: 1
    // what the zoom scales: the plate's place is read on it, where a pinch
    // (components/PinchLens.qml), which moves all of it, changes nothing
    property Item ground: null

    // The plate's outline in hyprshapes' shape language, in the window's
    // logical px: a polygon round the plate with its cut corners. The right
    // and bottom ones are written from the far edge (-N), so the outline
    // fits the window at any size and Hyprland's resize, which shows the
    // new size before the shell has answered, never stretches an old one.
    // Only the margins and the cuts are in it: it changes with the UI
    // scale, not with the window's size. Measured a moment after the
    // window or the plate changes size, once the layout has settled (the
    // plate's place in the window is no property that tells, and reading
    // it inside a binding would be read in the middle of a layout).
    property string spec: ""
    // where the plate is in the window, measured with the spec: AppWindow
    // fills it opaque while the window round it is see-through
    property point at: Qt.point(0, 0)

    function measure(): void {
        const z = zoom;
        spec = plate && window ? outline(window.width, window.height, plate.width * z, plate.height * z, plate.tl * z, plate.tr * z, plate.br * z, plate.bl * z) : "";
        if (spec)
            at = place();
    }

    function place(): point {
        const p = plate.mapToItem(ground, 0, 0);
        return ground ? Qt.point(p.x * zoom, p.y * zoom) : p;
    }

    function outline(winW: real, winH: real, w: real, h: real, tl: real, tr: real, br: real, bl: real): string {
        if (w <= 0 || h <= 0 || winW <= 0 || winH <= 0)
            return "";
        const at = place();
        const n = v => String(Math.round(Math.max(0, v) * 100) / 100);
        const l = n(at.x), t = n(at.y);
        const r = Math.max(0, winW - at.x - w), b = Math.max(0, winH - at.y - h);
        const pts = [];
        const add = (x, y) => pts.push(x + " " + y);
        // clockwise from the top left, a corner's two points where it is cut
        if (tl > 0)
            add(l, n(at.y + tl));
        add(n(at.x + tl), t);
        add("-" + n(r + tr), t);
        if (tr > 0)
            add("-" + n(r), n(at.y + tr));
        add("-" + n(r), "-" + n(b + br));
        if (br > 0)
            add("-" + n(r + br), "-" + n(b));
        add(n(at.x + bl), "-" + n(b));
        if (bl > 0)
            add(l, "-" + n(b + bl));
        return "poly:" + pts.join(",");
    }

    // the window as Hyprland lists it, once the plugin is known to be there
    readonly property HyprlandToplevel toplevel: spec && Hypr.shapeLoaded ? Hypr.shellToplevel(window.title) : null
    readonly property var ipc: toplevel?.lastIpcObject ?? null
    readonly property string address: {
        const a = toplevel ? String(toplevel.address) : "";
        return !a || a.startsWith("0x") ? a : "0x" + a;
    }

    // Whether the plugin draws the window in its shape now: what it leaves
    // a rectangle (its README "What is drawn, and where not") stays the window
    // it was, as does one Hyprland has not yet said it floats or tiles.
    // (Hyprland's word for maximised, `fullscreen` 1, and never the
    // window's own `maximized`: Hyprland tells every window it is, so that
    // none draws a title bar)
    readonly property bool active: {
        const s = Config.windows.shapes;
        if (!address || !ipc || ipc.floating === undefined || !s.enabled || !s.plates)
            return false;
        if (window.fullscreen || (ipc.fullscreen ?? 0) > 0 || (ipc.grouped?.length ?? 0) > 0)
            return false;
        return ipc.floating === true || s.tiled;
    }

    // what was last sent: the address, the spec and the plugin's round
    // (sent again when the plugin is found anew: one loaded anew knows no
    // shape)
    property string sent: ""
    property string sentAddress: ""

    function sync(): void {
        const want = active ? [address, spec, Hypr.shapeRound].join("\n") : "";
        if (want === sent)
            return;
        if (active)
            Hypr.setPlateShape(address, spec);
        else if (sentAddress)
            Hypr.clearPlateShape(sentAddress);
        sent = want;
        sentAddress = active ? address : "";
    }

    onPlateChanged: Qt.callLater(measure)
    onZoomChanged: Qt.callLater(measure)
    onActiveChanged: Qt.callLater(sync)
    onSpecChanged: Qt.callLater(sync)
    onAddressChanged: Qt.callLater(sync)

    Connections {
        target: root.window

        function onWidthChanged(): void {
            Qt.callLater(root.measure);
        }
        function onHeightChanged(): void {
            Qt.callLater(root.measure);
        }
    }
    Connections {
        target: root.plate

        function onWidthChanged(): void {
            Qt.callLater(root.measure);
        }
        function onHeightChanged(): void {
            Qt.callLater(root.measure);
        }
    }
    Connections {
        target: Hypr

        function onShapeRoundChanged(): void {
            Qt.callLater(root.sync);
        }
    }
}
