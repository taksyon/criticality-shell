// components/ColourWheel.qml
import QtQuick
import qs.config
import qs.services

// A hue and saturation wheel: hue round the rim, 0° at the top and
// clockwise as on a compass, saturation out from the hub. The disc is two
// gradients painted once per size (the six hues round, white fading out
// from the hub, which is exact for HSV at full value); the level only
// darkens it with a plate on top, so nothing is repainted as it is worked.
Item {
    id: root

    // degrees, 0..1, 0..1
    property real hue: 0
    property real saturation: 0
    property real value: 1
    // takes the pointer; `moved` says where it was put
    property bool interactive: true
    // the ring of ticks round the disc, with the hue's index on it; 0 for
    // a bare disc
    property real bezel: Tokens.s(12)

    signal moved(real hue, real saturation)

    // the disc's radius, and the item's centre
    readonly property real reach: Math.max(0, Math.min(width, height) / 2 - bezel)
    readonly property real cx: width / 2
    readonly property real cy: height / 2
    readonly property real turn: hue * Math.PI / 180

    // the bezel: a tick every 10°, longer at the 30s
    Canvas {
        readonly property real ui: Tokens.ui
        readonly property color ink: Colours.edgeStrong
        readonly property color inkStrong: Colours.label

        anchors.fill: parent
        visible: root.bezel > 0
        onUiChanged: requestPaint()
        onInkChanged: requestPaint()
        onInkStrongChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            if (root.bezel <= 0)
                return;
            const from = root.reach + Tokens.sf(3);
            for (let i = 0; i < 36; i++) {
                const a = i * Math.PI / 18, major = i % 3 === 0;
                const to = root.reach + (major ? root.bezel : root.bezel * 0.62);
                ctx.strokeStyle = major ? inkStrong : ink;
                ctx.lineWidth = major ? 1.5 : 1;
                ctx.beginPath();
                ctx.moveTo(root.cx + Math.sin(a) * from, root.cy - Math.cos(a) * from);
                ctx.lineTo(root.cx + Math.sin(a) * to, root.cy - Math.cos(a) * to);
                ctx.stroke();
            }
        }
    }

    Canvas {
        id: disc

        x: root.cx - root.reach
        y: root.cy - root.reach
        width: root.reach * 2
        height: width
        onWidthChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const c = width / 2;
            if (c <= 0)
                return;
            // Qt's conical gradient starts at the angle given and runs
            // anticlockwise: from the top, so the hues go on backwards
            const hues = ctx.createConicalGradient(c, c, Math.PI / 2);
            for (let i = 0; i <= 6; i++)
                hues.addColorStop(i / 6, Qt.hsva(((6 - i) % 6) / 6, 1, 1, 1));
            ctx.beginPath();
            ctx.arc(c, c, c, 0, Math.PI * 2);
            ctx.fillStyle = hues;
            ctx.fill();
            const white = ctx.createRadialGradient(c, c, 0, c, c, c);
            white.addColorStop(0, Qt.rgba(1, 1, 1, 1));
            white.addColorStop(1, Qt.rgba(1, 1, 1, 0));
            ctx.fillStyle = white;
            ctx.fill();
        }
    }
    // The level, as a shade over the disc. It stops short of black, so
    // the hues can still be told apart with the level right down.
    Rectangle {
        anchors.fill: disc
        radius: width / 2
        color: "black"
        opacity: Math.min(0.8, 1 - root.value)
    }
    Rectangle {
        anchors.fill: disc
        anchors.margins: -1
        radius: width / 2
        color: "transparent"
        border.width: 1
        border.color: Colours.crust
    }

    // the hue's index on the bezel
    Item {
        visible: root.bezel > 0
        x: root.cx
        y: root.cy
        rotation: root.hue

        Rectangle {
            x: -width / 2
            y: -root.reach - root.bezel
            width: Tokens.s(3)
            height: root.bezel
            color: Colours.hazard
            antialiasing: true
        }
    }

    // where it stands: a needle from the hub, and a ring round the spot
    Item {
        visible: root.bezel > 0
        x: root.cx
        y: root.cy
        rotation: root.hue

        Rectangle {
            x: -0.5
            y: -height
            width: 1
            height: Math.max(0, root.reach * root.saturation - Tokens.s(7))
            color: Colours.alpha(Colours.crust, 0.7)
            antialiasing: true
        }
    }
    Rectangle {
        visible: root.bezel > 0
        x: root.cx - width / 2
        y: root.cy - height / 2
        width: Tokens.s(5)
        height: width
        radius: width / 2
        color: Colours.crust
    }
    Rectangle {
        id: spot

        visible: root.bezel > 0
        x: Math.round(root.cx + Math.sin(root.turn) * root.reach * root.saturation - width / 2)
        y: Math.round(root.cy - Math.cos(root.turn) * root.reach * root.saturation - height / 2)
        width: Tokens.s(14)
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: "white"

        // dark keylines either side, so it reads on any hue
        Rectangle {
            anchors.fill: parent
            anchors.margins: -1
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Colours.crust
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Colours.crust
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        preventStealing: true
        cursorShape: Qt.CrossCursor

        function put(m): void {
            const dx = m.x - root.cx, dy = m.y - root.cy;
            const turn = Math.atan2(dx, -dy) * 180 / Math.PI;
            root.moved((turn + 360) % 360, root.reach > 0 ? Math.min(1, Math.hypot(dx, dy) / root.reach) : 0);
        }
        // the bezel is part of the grip: a press there lands on the rim
        onPressed: m => {
            if (Math.hypot(m.x - root.cx, m.y - root.cy) > root.reach + root.bezel)
                m.accepted = false;
            else {
                // taken hold of (the colour under it says the rest)
                Sounds.play("tick");
                put(m);
            }
        }
        onPositionChanged: m => {
            if (pressed)
                put(m);
        }
    }
}
