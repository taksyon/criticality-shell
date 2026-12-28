// modules/hardware/PortDiagram.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// A laptop seen from above, open, its hinge at the top, with a line from
// each of its ports to a label beside it. Every place is worked out from a
// port's `side` and `position` on the body as it is drawn, so it is right
// at any size. A port with something in it is a filled block with a thick
// line, an empty one an outline with a thin one, and one whose place nobody
// has confirmed is drawn in dashes, with "≈" by its name.
// With `placing` it is where a port is put: press or drag along an edge.
Item {
    id: root

    // rows as LaptopPorts has them; those with no side are left out
    property var ports: []
    // the port under the pointer, and the one picked, by id
    property string hot: ""
    property string chosen: ""
    signal clicked(string id)

    property bool placing: false
    // the place marked so far ("": none)
    property string markSide: ""
    property real markPosition: 0
    signal marked(string side, real position)

    readonly property var shown: ports.filter(p => p.side !== "")
    function along(side: string): var {
        return shown.filter(p => p.side === side);
    }

    // ---- the lengths -----------------------------------------------------
    readonly property real labelWide: Math.max(Tokens.t(120), Math.min(Tokens.t(230), width * 0.27))
    readonly property real labelHigh: Tokens.t(42)
    readonly property real gap: Tokens.t(6)
    readonly property real reach: Tokens.t(34) // of a line, at least
    readonly property real lidHigh: Tokens.t(12)
    readonly property bool above: along("back").length > 0
    readonly property bool below: along("front").length > 0
    readonly property real topBand: (above ? labelHigh + reach : 0) + lidHigh + Tokens.t(4)
    readonly property real footBand: below ? labelHigh + reach : Tokens.t(8)
    // the least height at which every label stays clear of the body
    readonly property real leastHeight: topBand + footBand + Tokens.t(160)
    readonly property rect body: {
        const wide = Math.max(Tokens.t(80), width - 2 * (labelWide + reach));
        const high = Math.max(Tokens.t(60), height - topBand - footBand);
        const w = Math.min(wide, high * 1.5), h = Math.min(high, wide / 1.4);
        return Qt.rect(Math.round((width - w) / 2), Math.round(topBand + (high - h) / 2), Math.round(w), Math.round(h));
    }

    // where on the drawn body a port is
    function anchor(side: string, position: real): point {
        const b = body;
        return side === "left" ? Qt.point(b.x, b.y + b.height * position) : side === "right" ? Qt.point(b.x + b.width, b.y + b.height * position) : side === "back" ? Qt.point(b.x + b.width * position, b.y) : Qt.point(b.x + b.width * position, b.y + b.height);
    }
    // and the other way: the nearest edge to a point, and how far along it
    function edgeAt(x: real, y: real): var {
        const b = body;
        const u = Math.max(0, Math.min(1, (x - b.x) / b.width)), v = Math.max(0, Math.min(1, (y - b.y) / b.height));
        const far = [["left", Math.abs(x - b.x), v], ["right", Math.abs(x - b.x - b.width), v], ["back", Math.abs(y - b.y), u], ["front", Math.abs(y - b.y - b.height), u]];
        // (outside a corner, the edge it is beside and not the one it is past)
        const inside = x >= b.x && x <= b.x + b.width;
        const beside = !inside && y >= b.y && y <= b.y + b.height;
        const under = inside && (y < b.y || y > b.y + b.height);
        const of = far.filter(e => beside ? e[0] === "left" || e[0] === "right" : under ? e[0] === "back" || e[0] === "front" : true).sort((p, q) => p[1] - q[1])[0];
        return {
            side: of[0],
            position: of[2]
        };
    }

    // each port with its anchor, its label's box and the line between
    readonly property var spots: {
        const out = [];
        for (const side of ["left", "right", "back", "front"]) {
            const here = along(side);
            if (here.length === 0)
                continue;
            const upright = side === "left" || side === "right";
            const ends = here.map(p => anchor(side, p.position));
            // (too many for the room: lower or narrower labels, still in order)
            const from = upright ? (above ? body.y : 0) : 0;
            const to = upright ? (below ? body.y + body.height : height) : width;
            const size = Math.min(upright ? labelHigh : labelWide, (to - from) / here.length - gap);
            const at = Ports.map.spread(ends.map(e => upright ? e.y : e.x), size + gap, from + size / 2, to - size / 2);
            here.forEach((p, i) => {
                const e = ends[i];
                const w = upright ? labelWide : size, h = upright ? size : labelHigh;
                const x = side === "left" ? 0 : side === "right" ? width - w : at[i] - w / 2;
                const y = side === "back" ? 0 : side === "front" ? height - h : at[i] - h / 2;
                const stub = Tokens.t(10);
                const line = side === "left" ? [e, Qt.point(e.x - stub, e.y), Qt.point(w + stub, at[i]), Qt.point(w, at[i])] : side === "right" ? [e, Qt.point(e.x + stub, e.y), Qt.point(x - stub, at[i]), Qt.point(x, at[i])] : side === "back" ? [e, Qt.point(e.x, e.y - lidHigh - stub), Qt.point(at[i], h + stub), Qt.point(at[i], h)] : [e, Qt.point(e.x, e.y + stub), Qt.point(at[i], y - stub), Qt.point(at[i], y)];
                out.push({
                    port: p,
                    at: e,
                    box: Qt.rect(x, y, w, h),
                    line: line
                });
            });
        }
        return out;
    }

    // ---- the laptop ------------------------------------------------------
    // the lid, seen on its edge behind the hinge
    CutBox {
        x: root.body.x + Tokens.t(6)
        y: root.body.y - root.lidHigh
        width: root.body.width - Tokens.t(12)
        height: root.lidHigh
        tl: Tokens.t(4)
        tr: Tokens.t(4)
        color: Colours.base
        borderColor: Colours.edge
    }
    CutBox {
        id: deck

        x: root.body.x
        y: root.body.y
        width: root.body.width
        height: root.body.height
        bl: Tokens.t(8)
        br: Tokens.t(8)
        color: Colours.plate
        borderColor: root.placing ? Colours.ion : Colours.edgeStrong
        borderWidth: root.placing ? 2 : 1

        // the hinge
        Rectangle {
            x: parent.width * 0.12
            y: Tokens.t(3)
            width: parent.width * 0.76
            height: Tokens.t(3)
            color: Colours.edgeStrong
        }
        // the keys
        Column {
            id: keys

            readonly property real cap: (height - 4 * spacing) / 5

            x: parent.width * 0.08
            y: parent.height * 0.12
            width: parent.width * 0.84
            height: parent.height * 0.42
            spacing: Math.max(1, Math.round(parent.height * 0.012))

            Repeater {
                model: [14, 14, 13, 12, 7]

                Row {
                    id: rank

                    required property int modelData

                    spacing: keys.spacing

                    Repeater {
                        model: rank.modelData

                        Rectangle {
                            width: (keys.width - (rank.modelData - 1) * keys.spacing) / rank.modelData
                            height: keys.cap
                            color: Colours.edge
                        }
                    }
                }
            }
        }
        // the touchpad
        Rectangle {
            x: parent.width * 0.31
            y: parent.height * 0.62
            width: parent.width * 0.38
            height: parent.height * 0.3
            color: "transparent"
            border.width: 1
            border.color: Colours.edgeStrong
        }
        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.55
            visible: root.placing && implicitWidth < parent.width * 0.9
            text: "Hinge at the top, you at the foot"
            label: true
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
    }

    // ---- the ports -------------------------------------------------------
    // (by number, so that a change of what is plugged in makes no line anew)
    Repeater {
        model: root.spots.length

        Item {
            id: port

            required property int index
            readonly property var spot: root.spots[index] ?? null
            readonly property var row: spot?.port ?? ({})
            readonly property bool sure: row.calibrated === true
            readonly property bool lit: root.hot === row.id || root.chosen === row.id
            readonly property color ink: lit ? Colours.bright : row.connected ? Colours.coolant : sure ? Colours.label : Colours.hazard

            objectName: "port"
            anchors.fill: parent
            visible: spot !== null

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: port.ink
                    strokeWidth: port.row.connected ? 3 : port.lit ? 2 : 1
                    strokeStyle: port.sure ? ShapePath.SolidLine : ShapePath.DashLine
                    dashPattern: [4, 3]

                    PathPolyline {
                        path: port.spot?.line ?? []
                    }
                }
            }
            // the socket, on the edge
            Rectangle {
                readonly property bool upright: port.row.side === "left" || port.row.side === "right"

                width: upright ? Tokens.t(10) : Tokens.t(18)
                height: upright ? Tokens.t(18) : Tokens.t(10)
                x: (port.spot?.at.x ?? 0) - width / 2
                y: (port.spot?.at.y ?? 0) - height / 2
                color: port.row.connected ? port.ink : Colours.base
                border.width: 2
                border.color: port.ink

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Tokens.t(5)
                    enabled: !root.placing
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: root.over(port.row.id, containsMouse)
                    onClicked: root.clicked(port.row.id)
                }
            }
            // its label
            CutBox {
                x: port.spot?.box.x ?? 0
                y: port.spot?.box.y ?? 0
                width: port.spot?.box.width ?? 0
                height: port.spot?.box.height ?? 0
                tr: Tokens.t(6)
                color: port.lit ? Colours.plateRaised : Colours.plate
                borderColor: port.ink

                Icon {
                    id: glyph

                    x: Tokens.t(7)
                    anchors.verticalCenter: parent.verticalCenter
                    text: Ports.typeOf(port.row.type ?? "").icon
                    size: Tokens.ti(16)
                    fill: port.row.connected ? 1 : 0
                    color: port.ink
                }
                Column {
                    anchors.left: glyph.right
                    anchors.leftMargin: Tokens.t(6)
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.t(6)
                    anchors.verticalCenter: parent.verticalCenter

                    Txt {
                        width: parent.width
                        text: (port.sure ? "" : "≈ ") + (port.row.label ?? "")
                        elide: Text.ElideRight
                        color: port.lit ? Colours.bright : Colours.text
                        font.pixelSize: Tokens.font.small
                        font.weight: port.row.connected ? Font.Bold : Font.Normal
                    }
                    Txt {
                        width: parent.width
                        visible: (port.spot?.box.height ?? 0) >= Tokens.t(34)
                        text: port.row.connected ? port.row.deviceName : port.row.mapped ? "Empty" : "No live state"
                        elide: Text.ElideRight
                        color: port.row.connected ? Colours.coolant : Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.placing
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: root.over(port.row.id, containsMouse)
                    onClicked: root.clicked(port.row.id)
                }
            }
        }
    }
    function over(id: string, inside: bool): void {
        if (inside)
            hot = id;
        else if (hot === id)
            hot = "";
    }

    // ---- placing one -----------------------------------------------------
    MouseArea {
        objectName: "placer"
        anchors.fill: parent
        visible: root.placing
        preventStealing: true
        cursorShape: Qt.CrossCursor

        function put(e: var): void {
            const at = root.edgeAt(e.x, e.y);
            root.marked(at.side, at.position);
        }
        onPressed: e => put(e)
        onPositionChanged: e => put(e)
    }
    Item {
        readonly property point at: root.anchor(root.markSide || "left", root.markPosition)

        visible: root.placing && root.markSide !== ""
        x: at.x
        y: at.y

        Rectangle {
            anchors.centerIn: parent
            width: Tokens.t(22)
            height: width
            rotation: 45
            color: Colours.ion
            border.width: 2
            border.color: Colours.bright
        }
    }
}
