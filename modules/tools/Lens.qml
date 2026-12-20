// modules/tools/Lens.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services
import qs.components

// The ruler and the magnifier: an overlay on the focused screen.
//
// RULER: a crosshair follows the pointer. Press and drag, or click once at
// each end, to lay a line; its length, width and height read out in
// logical pixels (what the layout uses) and physical ones (what the panel
// has, logical × the screen's scale). Click again to start over; C copies
// the reading; Escape or a right click puts it away.
//
// MAGNIFIER: a lens over a still copy of the screen, taken as it opens (so
// it costs nothing after), under the pointer. The wheel or +/- steps the
// zoom (2× to 16×); Escape or a right click puts it away. Until the copy is in, the window shows
// nothing, so the copy is of the screen and not of this.
PanelWindow {
    id: win

    // "ruler" or "magnifier"
    required property string mode
    readonly property bool magnifier: mode === "magnifier"
    readonly property real dpr: screen?.devicePixelRatio || 1

    property point pointer: Qt.point(width / 2, height / 2)
    property point from: Qt.point(-1, -1)
    property point to: Qt.point(-1, -1)
    // the first point is down and the second not yet
    property bool laying: false
    readonly property bool hasLine: from.x >= 0 && to.x >= 0
    readonly property point end: laying ? pointer : to
    readonly property real dx: Math.abs(end.x - from.x)
    readonly property real dy: Math.abs(end.y - from.y)
    readonly property real dist: Math.sqrt(dx * dx + dy * dy)

    readonly property list<real> zooms: [2, 3, 4, 6, 8, 12, 16]
    property int zoomIndex: 2
    readonly property real zoom: zooms[zoomIndex]

    function fmt(n: real): string {
        return (Math.round(n * 10) / 10).toString();
    }
    function reading(): string {
        return `${fmt(dist)} px (${fmt(dist * dpr)} physical) · ${fmt(dx)} × ${fmt(dy)} (${fmt(dx * dpr)} × ${fmt(dy * dpr)})`;
    }

    function done(): void {
        Instruments.lens = "";
    }

    screen: Quickshell.screens.find(s => s.name === Hypr.focusedMonitor?.name) ?? Quickshell.screens[0]
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }
    WlrLayershell.namespace: "criticality-lens"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            const k = event.key;
            if (k === Qt.Key_Escape)
                win.done();
            else if (k === Qt.Key_C && win.hasLine) {
                Instruments.copy(win.reading());
            } else if ((k === Qt.Key_Plus || k === Qt.Key_Equal) && win.magnifier)
                win.zoomIndex = Math.min(win.zooms.length - 1, win.zoomIndex + 1);
            else if (k === Qt.Key_Minus && win.magnifier)
                win.zoomIndex = Math.max(0, win.zoomIndex - 1);
            else
                return;
            event.accepted = true;
        }
    }

    // ---- the magnifier's still copy, and the lens over it ----------------
    ScreencopyView {
        id: still

        // drawn only through the lens below
        width: win.width
        height: win.height
        captureSource: win.magnifier ? win.screen : null
        live: false
        paintCursor: false
    }

    Item {
        id: lens

        visible: win.magnifier && still.hasContent
        readonly property real side: Tokens.s(260)
        width: side
        height: side
        // beside the pointer, and kept on the screen
        x: Math.max(0, Math.min(win.width - side, win.pointer.x + Tokens.s(24) + side > win.width ? win.pointer.x - Tokens.s(24) - side : win.pointer.x + Tokens.s(24)))
        y: Math.max(0, Math.min(win.height - side, win.pointer.y - side / 2))
        clip: true

        ShaderEffectSource {
            id: zoomed

            // the patch of the screen under the pointer, one lens wide at
            // this zoom; no smoothing, so pixels show as squares
            sourceItem: still
            // the still never changes; only the patch moves
            hideSource: true
            live: true
            smooth: false
            readonly property real patch: lens.side / win.zoom
            sourceRect: Qt.rect(win.pointer.x - patch / 2, win.pointer.y - patch / 2, patch, patch)
            textureSize: Qt.size(Math.round(patch * win.dpr), Math.round(patch * win.dpr))
            anchors.fill: parent
        }

        // the pixel in the middle
        Rectangle {
            anchors.centerIn: parent
            width: Math.max(4, win.zoom)
            height: width
            color: "transparent"
            border.color: Colours.hazard
            border.width: 1
        }

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.color: Colours.edgeStrong
            border.width: Tokens.s(2)
        }

        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: Tokens.s(24)
            color: Colours.crust

            Txt {
                anchors.centerIn: parent
                label: true
                text: `${win.zoom}×  ·  ${Math.round(win.pointer.x)}, ${Math.round(win.pointer.y)} `
            }
        }
    }

    // ---- the ruler -------------------------------------------------------
    Item {
        anchors.fill: parent
        visible: !win.magnifier

        // a faint veil, so it's plain the ruler is out
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.08)
        }

        // the crosshair
        Rectangle {
            x: 0
            y: Math.round(win.pointer.y)
            width: win.width
            height: 1
            color: Colours.hazard
            opacity: 0.7
        }
        Rectangle {
            x: Math.round(win.pointer.x)
            y: 0
            width: 1
            height: win.height
            color: Colours.hazard
            opacity: 0.7
        }

        // the line laid, and its box
        Rectangle {
            visible: win.from.x >= 0
            x: Math.min(win.from.x, win.end.x)
            y: Math.min(win.from.y, win.end.y)
            width: win.dx
            height: win.dy
            color: "transparent"
            border.color: Colours.coolant
            border.width: 1
            opacity: 0.6
        }
        Rectangle {
            visible: win.from.x >= 0
            x: win.from.x
            y: win.from.y
            width: win.dist
            height: 2
            transformOrigin: Item.TopLeft
            rotation: Math.atan2(win.end.y - win.from.y, win.end.x - win.from.x) * 180 / Math.PI
            color: Colours.coolant
        }

        Rectangle {
            visible: win.from.x >= 0
            readonly property bool flip: win.pointer.x + Tokens.s(20) + width > win.width
            x: flip ? win.pointer.x - Tokens.s(20) - width : win.pointer.x + Tokens.s(20)
            y: Math.max(0, Math.min(win.height - height, win.pointer.y + Tokens.s(20)))
            width: readout.implicitWidth + Tokens.s(20)
            height: readout.implicitHeight + Tokens.s(14)
            color: Colours.crust
            border.color: Colours.coolant

            Column {
                id: readout

                anchors.centerIn: parent
                spacing: Tokens.s(2)

                Txt {
                    text: `${win.fmt(win.dist)} px  ·  ${win.fmt(win.dist * win.dpr)} physical`
                    font.pixelSize: Tokens.font.large
                    color: Colours.bright
                }
                Txt {
                    text: `${win.fmt(win.dx)} × ${win.fmt(win.dy)}  ·  ${win.fmt(win.dx * win.dpr)} × ${win.fmt(win.dy * win.dpr)} physical`
                }
                Txt {
                    label: true
                    text: win.laying ? "CLICK THE OTHER END" : "C COPIES · CLICK TO START OVER"
                }
            }
        }

        Rectangle {
            visible: win.from.x < 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: Tokens.s(40)
            width: hint.implicitWidth + Tokens.s(24)
            height: hint.implicitHeight + Tokens.s(12)
            color: Colours.crust
            border.color: Colours.edge

            Txt {
                id: hint

                anchors.centerIn: parent
                label: true
                text: `RULER · ${win.screen?.name ?? ""} ×${win.dpr} · DRAG OR CLICK TWO POINTS · ESC PUTS IT AWAY`
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.CrossCursor
        property point pressAt
        // this press laid the first point (and a click then waits for the
        // second)
        property bool started: false

        onPositionChanged: mouse => win.pointer = Qt.point(mouse.x, mouse.y)
        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) {
                win.done();
                return;
            }
            pressAt = Qt.point(mouse.x, mouse.y);
            if (win.magnifier)
                return;
            started = !win.laying;
            if (started) {
                win.from = pressAt;
                win.to = Qt.point(-1, -1);
                win.laying = true;
            }
        }
        onReleased: mouse => {
            if (win.magnifier || mouse.button !== Qt.LeftButton || !win.laying)
                return;
            // a drag lays the line on letting go; a click waits for the
            // second click
            const moved = Math.abs(mouse.x - pressAt.x) + Math.abs(mouse.y - pressAt.y) > 4;
            if (moved || !started) {
                win.to = Qt.point(mouse.x, mouse.y);
                win.laying = false;
                Sounds.play("tick");
            }
        }
        onWheel: wheel => {
            if (!win.magnifier)
                return;
            win.zoomIndex = Math.max(0, Math.min(win.zooms.length - 1, win.zoomIndex + (wheel.angleDelta.y > 0 ? 1 : -1)));
        }
    }
}
