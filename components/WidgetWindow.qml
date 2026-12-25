// components/WidgetWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services

// THE FRAME of a desk widget: a small see-through window of a fixed size,
// with a body of one or more pieces drawn on it (WidgetBody.qml) and the
// same outline given to Hyprland as the window's shape (the shell's
// plugin, hl.plugin.shape.set), so the window is the shape it is drawn
// in. Every file of modules/widgets starts here and says three things:
// which widget it is (`key`, as services/Widgets.qml lists it), its size
// in design px, and its `pieces`. What it shows goes on top, as its
// children. docs/dev/recipes.md, "Add a widget", has the whole of it.
//
// The frame gives the widget its title, its size at the UI scale, its
// body, its hand (a drag on the bare body moves the window, a middle
// click puts the widget away, a press outside every piece does nothing)
// and `live`, which everything that ticks or watches in a widget is bound
// to. Out or away, and where it stands, are Widgets' and its keeper's
// (services/WidgetKeep.qml).
FloatingWindow {
    id: frame

    // ---- what a widget says ----
    // which widget this is: its key in Widgets.all
    property string key: ""
    // its size in design px: the px of the default scale. The window is
    // Tokens.s() of each, and never another size.
    property real designWidth: 240
    property real designHeight: 240
    // Its body: polygons in design px, each { points: [[x, y], ...],
    // material: "glass" | "plate", line }. `line` is a colour of the
    // piece's own for its hairline and glow (left out: `tone`). The
    // boxes round two pieces may touch and never overlap (the plugin
    // refuses the shape otherwise), and no piece has more than 64 points.
    // It may change while the window is up: the body and the shape follow
    // at once.
    property var pieces: []
    // the colour of the hairline and the glow: the display colour of the
    // system the widget reads (Colours.displayCoolant for the lattice)
    property color tone: Colours.edgeStrong
    // true turns them the alarm red (Colours.displayAccent)
    property bool alarm: false
    // false holds the window back, unseen, until the widget knows its
    // outline (the lattice waits for the number of CPU threads): its size
    // is taken then, to work out where it first stands
    property bool ready: true
    // true while the widget steps on the shell's ambient tick (an ease
    // under way, a lamp flashing on Pulse.time). The tick runs only while
    // something counts itself in (Pulse.users), and with the bar hidden
    // nothing else may: the frame counts the widget in while this is true
    // and it is live, so an ease is never left waiting on a tick that
    // does not come
    property bool pulsing: false

    // ---- what it is given ----
    // window px to a design px, across (and for every length) and down.
    // Tokens.ui but for the rounding of the window's size: 1 at the
    // default scale.
    readonly property real unit: (width > 0 ? width : implicitWidth) / Math.max(1, designWidth)
    readonly property real unitY: (height > 0 ? height : implicitHeight) / Math.max(1, designHeight)
    // a length of design px in window px, not rounded
    function px(n: real): real {
        return n * unit;
    }
    // device px to a window px
    readonly property real dpr: devicePixelRatio || 1
    // its name on the plant, as Widgets lists it: for its WidgetLegend
    readonly property string legend: Widgets.entry(key)?.legend ?? ""
    // What the widget keeps in widgets.json: an object of its own names
    // ({} for nothing yet). `keep` sets one (undefined takes it out) and
    // says whether it could.
    readonly property var store: Widgets.states[key] ?? ({})
    function keep(name: string, value: var): bool {
        return Widgets.setState(key, name, value);
    }
    // The window can be seen: not while the session is locked, the
    // screens are off, its workspace is not one that is shown, or a
    // fullscreen (or maximised) window covers it. Which is as Hyprland
    // draws them: a pinned widget is over everything; one on the special
    // workspace that is open is over the workspace under it; and on a
    // workspace with a fullscreen window Hyprland says of each window
    // whether it is let over that one (one put out or given the keyboard
    // since is). Where Hyprland does not list the window (the rig, another
    // compositor, its first moment) it counts as seen unless a fullscreen
    // window is on its monitor's workspace. A widget binds every timer,
    // watcher and animation it has to this.
    readonly property bool live: {
        if (!backingWindowVisible || ShellState.sessionLocked || Idle.screensOff)
            return false;
        const t = toplevel;
        const mon = t?.monitor ?? Hypr.monitorFor(screen);
        if (!t?.workspace || !mon)
            return !mon?.activeWorkspace?.hasFullscreen;
        if (t.lastIpcObject?.pinned === true)
            return true;
        const special = Hypr.specialWorkspaceFor(mon);
        const ws = t.workspace;
        if (ws !== mon.activeWorkspace && ws !== special)
            return false;
        if (ws.hasFullscreen)
            return t.lastIpcObject?.allowedOverFullscreen === true;
        return !(special && ws !== special && special.hasFullscreen);
    }
    // the pointer is over one of the pieces; which (-1: none); and where,
    // in design px. Over a child that takes hover itself they may be stale.
    readonly property int pointedPiece: hover.hovered ? pieceAt(hover.point.position.x, hover.point.position.y) : -1
    readonly property bool pointed: pointedPiece >= 0
    readonly property point pointer: Qt.point(hover.point.position.x / unit, hover.point.position.y / unitY)
    // a left click on the bare body that was no drag: where, in design
    // px, and on which piece
    signal tapped(point at, int piece)

    // the piece a point of the window is in (window px), topmost first;
    // -1 for none
    function pieceAt(x: real, y: real): int {
        for (let i = scaled.length - 1; i >= 0; i--) {
            const pts = scaled[i].points;
            let inside = false;
            for (let a = 0, b = pts.length - 1; a < pts.length; b = a++) {
                if ((pts[a].y > y) !== (pts[b].y > y) && x < (pts[b].x - pts[a].x) * (y - pts[a].y) / (pts[b].y - pts[a].y) + pts[a].x)
                    inside = !inside;
            }
            if (inside)
                return i;
        }
        return -1;
    }
    function contains(x: real, y: real): bool {
        return pieceAt(x, y) >= 0;
    }
    // put the widget away (the middle click does)
    function putAway(): void {
        Widgets.close(key);
    }

    // ---- how it is made ----
    readonly property WidgetKeep keeper: Widgets.keeper(key)
    readonly property HyprlandToplevel toplevel: keeper?.toplevel ?? null
    // the pieces in window px, for the body and the hit test
    readonly property var scaled: (pieces ?? []).map(p => ({
                points: (p?.points ?? []).map(q => Qt.point(q[0] * frame.unit, q[1] * frame.unitY)),
                material: p?.material === "glass" ? "glass" : "plate",
                line: p?.line
            }))
    // the same as plain lists, [[[x, y], ...], ...], for the rig's probe
    function outline(): var {
        return scaled.map(p => p.points.map(q => [q.x, q.y]));
    }
    // The shape in the plugin's language, from the same points: a "poly:"
    // part to a piece, each number a share of the design size (so one
    // spec serves every scale), then "nodraw": the body draws its own
    // edge, the plugin none. A share is never under 0 ("-0.00" would
    // count from the far edge) nor over 100.
    readonly property string spec: {
        const list = (pieces ?? []).filter(p => (p?.points ?? []).length >= 3);
        if (list.length === 0 || !(designWidth > 0) || !(designHeight > 0))
            return "";
        const share = (v, whole) => {
            const text = Math.max(0, Math.min(100, v / whole * 100)).toFixed(2);
            return (text === "-0.00" ? "0.00" : text) + "%";
        };
        return list.map(p => "poly:" + p.points.map(q => share(q[0], designWidth) + " " + share(q[1], designHeight)).join(",")).join(" | ") + " nodraw";
    }
    // Given to Hyprland by the window's address, once Hyprland lists the
    // window as the shell's own (before it maps the plugin knows no such
    // window): then, for every new spec, and again after every config
    // reload, which is also how a plugin loaded late shows up. Sent as a
    // dispatch, so what the plugin refuses is in the log.
    readonly property string shapeRequest: (keeper?.address ?? "") !== "" && spec !== "" && Hypr.takesLua() ? Hypr.shapeSetLua(keeper.address, spec) : ""

    function shape(): void {
        if (shapeRequest !== "")
            Hypr.dispatch("function() " + shapeRequest + " end");
    }
    onShapeRequestChanged: shape()
    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "configreloaded")
                frame.shape();
        }
    }

    title: Widgets.title(key)
    // see-through round the pieces (and from before the first show: the
    // surface has an alpha channel only if it starts so)
    color: "transparent"
    // (held back too until its keeper has had Hyprland told where it goes)
    visible: ready && (keeper?.clear ?? true)
    implicitWidth: Math.max(1, Math.round(Tokens.s(designWidth)))
    implicitHeight: Math.max(1, Math.round(Tokens.s(designHeight)))
    // (one size only: Hyprland holds a floating window's resize to these)
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: Qt.size(implicitWidth, implicitHeight)

    // closed by the window manager (its close key): put away. Not while
    // the shell itself is going: it comes back with the shell.
    onClosed: if (!Widgets.leaving)
        putAway()
    Component.onCompleted: {
        if (!Widgets.entry(key))
            console.warn("WidgetWindow: no widget", key);
        Widgets.present(frame, true);
        countPulse();
    }
    Component.onDestruction: {
        Widgets.present(frame, false);
        if (pulseCounted)
            Pulse.users--;
    }

    // the one place a widget is counted in and out of Pulse.users (see
    // `pulsing`)
    property bool pulseCounted: false
    function countPulse(): void {
        const wanted = pulsing && live;
        if (wanted === pulseCounted)
            return;
        pulseCounted = wanted;
        Pulse.users += wanted ? 1 : -1;
    }
    onPulsingChanged: countPulse()
    onLiveChanged: countPulse()

    // it comes on like a tube, once, as it arrives
    PowerOn {
        target: frame.contentItem
        running: frame.backingWindowVisible
    }

    WidgetBody {
        anchors.fill: parent
        pieces: frame.scaled
        tone: frame.tone
        alarm: frame.alarm
        dpr: frame.dpr
    }

    // The hand, under whatever the widget puts on its body: a child that
    // takes the pointer itself (a key, a tile) keeps it.
    MouseArea {
        id: hand

        // a left press on a piece that may yet be a tap or a drag, and
        // where it began
        property bool held: false
        property point from: Qt.point(0, 0)
        // the window was handed to the compositor to move: where it
        // stands is asked once the pointer is back
        property bool moved: false

        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onPressed: mouse => {
            // (outside every piece: nothing, and the press is not ours)
            if (frame.pieceAt(mouse.x, mouse.y) < 0) {
                mouse.accepted = false;
                return;
            }
            Widgets.stir();
            held = mouse.button === Qt.LeftButton;
            from = Qt.point(mouse.x, mouse.y);
        }
        onPositionChanged: mouse => {
            if (!held || Math.max(Math.abs(mouse.x - from.x), Math.abs(mouse.y - from.y)) < Tokens.s(6))
                return;
            // a drag: the compositor moves the window from here on (it
            // takes the pointer, so no release comes)
            held = false;
            moved = frame.startSystemMove();
        }
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton)
                frame.putAway();
            else if (held)
                frame.tapped(Qt.point(from.x / frame.unit, from.y / frame.unitY), frame.pieceAt(from.x, from.y));
            held = false;
        }
        onCanceled: held = false
    }
    // Where the pointer is. Beside the hand and not in it: a MouseArea
    // with a HoverHandler of its own is told, in the middle of a press,
    // that the pointer has left it, and then that press is no click.
    HoverHandler {
        id: hover

        // The pointer on the widget, or leaving it, is the widget taken
        // hold of: its place is read for a while (Widgets.stir). And
        // Hyprland says nothing of a window moved: asked now.
        onHoveredChanged: Widgets.stir()
        onPointChanged: {
            Widgets.stir();
            if (hand.moved) {
                hand.moved = false;
                Widgets.ask();
            }
        }
    }
}
