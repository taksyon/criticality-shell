// components/PinchLens.qml
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs.config
import qs.services

// The glass an app window's content is seen through (components/AppWindow.qml,
// whose stage goes on its `pane`): a touchpad pinch magnifies the picture about
// the pointer, as a browser's does. Nothing is laid out again: the stage
// only stands at `shiftX`, `shiftY` and is drawn `power` times larger, so
// what is on it takes clicks, drags and the pointer where it is seen.
// Magnified, two fingers (or a wheel) move about in the picture first; a
// scroll begun with it at its edge that way is the content's own, as is
// every scroll at 1. It never goes under 1, and is not kept.
// `port` is what of the window the picture may fill: all of it, or the
// plate's own place where Hyprland draws the window in its plate's shape.
// The picture is then cut to that plate and its rim drawn over it, so
// the window's outline stays as it was. A plate with trays out of its sides
// is no rectangle: the picture then fills the window and is cut to the
// whole `outline`, over the window's colour.
// A plate of the frame has one too (`framed`: the assistant's), over what
// is on it: the plate stays as it is, and the picture is cut to the lens.
Item {
    id: lens

    // on a plate of the frame, not in a window of its own: it shares its
    // window with the bar and every other plate, so its text is known by
    // the lens it is seen through (Zoom.framedLens), not by the window
    property bool framed: false
    clip: framed && on

    // what it magnifies goes on this (as its `parent`)
    readonly property Item pane: glass

    property real power: 1
    readonly property bool on: power > 1
    readonly property real most: 5
    // the plate the window has the shape of, at rest (null: none)
    property CutBox plate: null
    // the colour and weight of its rim
    property color rim: "transparent"
    property real rimWidth: 0
    // the outline of the plate and its trays, its points in the window
    // ([]: no trays, the plate alone)
    property var outline: []
    readonly property rect port: plate && outline.length === 0 ? Qt.rect(plate.x, plate.y, plate.width, plate.height) : Qt.rect(0, 0, width, height)
    // how much of the magnified picture is off the port's left and top
    property real panX: 0
    property real panY: 0
    readonly property real shiftX: port.x * (1 - power) - panX
    readonly property real shiftY: port.y * (1 - power) - panY

    // magnified by `factor` more, what is seen at `at` (in the window)
    // staying there
    function by(factor: real, at: point): void {
        if (!(factor > 0))
            return;
        still();
        const was = power;
        const x = at.x - port.x, y = at.y - port.y;
        const px = (panX + x) / was, py = (panY + y) / was;
        power = Math.max(1, Math.min(most, was * factor));
        move(px * power - x, py * power - y);
    }
    // the picture never leaves an edge of the port bare
    function move(x: real, y: real): bool {
        const wasX = panX, wasY = panY;
        panX = Math.max(0, Math.min(port.width * (power - 1), x));
        panY = Math.max(0, Math.min(port.height * (power - 1), y));
        return panX !== wasX || panY !== wasY;
    }
    function reset(): void {
        still();
        power = 1;
        move(0, 0);
    }
    // the fingers lifted: a hair over 1 was meant as 1
    function settle(): void {
        if (power < 1.03)
            reset();
    }
    function still(): void {
        vx = vy = 0;
        recent = [];
    }

    onPortChanged: move(panX, panY)
    // (text is drawn from outlines while any window is magnified)
    function count(by: int): void {
        if (framed)
            Zoom.framed += by;
        Zoom.lenses += by;
    }
    onOnChanged: count(on ? 1 : -1)
    Component.onDestruction: if (on)
        count(-1)

    // the outline, closed, as a line or filled
    component Outline: Shape {
        id: sheet

        property color fill: "transparent"
        property color line: "transparent"
        property real lineWidth: 0

        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: sheet.fill
            strokeColor: sheet.line
            strokeWidth: sheet.lineWidth > 0 ? sheet.lineWidth : -1
            joinStyle: ShapePath.MiterJoin

            PathPolyline {
                path: lens.outline.length > 0 ? lens.outline.concat([lens.outline[0]]) : []
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: glass.layer.enabled && lens.outline.length > 0
        sourceComponent: Outline {
            fill: Colours.base
        }
    }
    Item {
        id: glass

        anchors.fill: parent
        // (a texture of the window's own size, and only while it is needed)
        layer.enabled: lens.on && lens.plate !== null
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: cutout
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
    }
    Loader {
        id: cutout

        anchors.fill: parent
        visible: false
        active: glass.layer.enabled
        layer.enabled: active
        sourceComponent: lens.outline.length > 0 ? whole : alone
    }
    Component {
        id: whole

        Outline {
            fill: "white"
        }
    }
    Component {
        id: alone

        Item {
            CutBox {
                x: lens.port.x
                y: lens.port.y
                width: lens.port.width
                height: lens.port.height
                tl: lens.plate?.tl ?? 0
                tr: lens.plate?.tr ?? 0
                br: lens.plate?.br ?? 0
                bl: lens.plate?.bl ?? 0
                color: "white"
                borderWidth: 0
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: glass.layer.enabled && lens.outline.length > 0
        sourceComponent: Outline {
            line: lens.rim
            lineWidth: lens.rimWidth
        }
    }
    CutBox {
        visible: glass.layer.enabled && lens.outline.length === 0
        x: lens.port.x
        y: lens.port.y
        width: lens.port.width
        height: lens.port.height
        tl: lens.plate?.tl ?? 0
        tr: lens.plate?.tr ?? 0
        br: lens.plate?.br ?? 0
        bl: lens.plate?.bl ?? 0
        color: "transparent"
        borderColor: lens.rim
        borderWidth: lens.rimWidth
    }

    // ---- moving about in it --------------------------------------------
    // whose this scroll is: 0 not known yet, 1 the lens's, 2 the content's
    property int owner: 0
    // the last tenth of a second's moves ({t, x, y}), and the speed they
    // leave it with once the fingers lift, as a list has (Coast)
    property var recent: []
    property real vx: 0
    property real vy: 0

    // could it go that way (the way it mostly goes)
    function room(dx: real, dy: real): bool {
        const across = Math.abs(dx) > Math.abs(dy);
        const d = across ? dx : dy, at = across ? panX : panY;
        const end = (across ? port.width : port.height) * (power - 1);
        return d < 0 ? at > 0.5 : at < end - 0.5;
    }

    MouseArea {
        z: 1
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: undefined
        enabled: lens.on
        onWheel: w => {
            // (a scroll's first and last word go to the content too, which
            // may have the moves between them)
            w.accepted = false;
            if (w.modifiers & Qt.ControlModifier)
                return;
            if (w.phase === Qt.ScrollBegin) {
                if (!lens.framed && !Scroll.windowKnown)
                    Scroll.probeWindow();
                lens.still();
                lens.owner = 0;
                return;
            }
            const now = Date.now();
            if (w.phase === Qt.ScrollEnd) {
                const last = lens.recent.filter(s => now - s.t <= 100);
                if (lens.owner === 1 && Config.scroll.coast && last.length > 1) {
                    const span = Math.max(0.03, (now - last[0].t) / 1000);
                    lens.vx = Math.max(-5000, Math.min(5000, last.reduce((a, s) => a + s.x, 0) / span));
                    lens.vy = Math.max(-5000, Math.min(5000, last.reduce((a, s) => a + s.y, 0) / span));
                }
                lens.recent = [];
                lens.owner = 0;
                return;
            }
            // (a touchpad's angle is twelve to the pixel, and a wheel's
            // notch goes 60 px, as in the darkroom)
            const notch = w.phase === Qt.NoScrollPhase;
            const k = notch ? 0.5 : Scroll.gain(!lens.framed) / 12;
            const dx = -w.angleDelta.x * k, dy = -w.angleDelta.y * k;
            if (dx === 0 && dy === 0)
                return;
            if (notch || lens.owner === 0)
                lens.owner = lens.room(dx, dy) ? 1 : 2;
            if (lens.owner === 2)
                return;
            w.accepted = true;
            const before = lens.recent.filter(s => now - s.t <= 100);
            lens.still();
            if (!notch)
                lens.recent = before.concat([
                    {
                        t: now,
                        x: dx,
                        y: dy
                    }
                ]);
            lens.move(lens.panX + dx, lens.panY + dy);
        }
    }
    FrameAnimation {
        running: (lens.vx !== 0 || lens.vy !== 0) && lens.on && lens.visible
        onTriggered: {
            const dt = Math.min(frameTime, 0.05), k = Math.exp(-dt * 4);
            const went = lens.move(lens.panX + lens.vx * dt, lens.panY + lens.vy * dt);
            lens.vx *= k;
            lens.vy *= k;
            if (!went || Math.abs(lens.vx) + Math.abs(lens.vy) < 20)
                lens.still();
        }
    }
}
