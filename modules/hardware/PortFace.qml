// modules/hardware/PortFace.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// One face of a desktop's case, with its parts, the ports on them and, with
// `labels`, a line from each port to its name at the left or the right
// (LaptopPorts.leaders: no two cross, whatever the ports). The styles are
// PortDiagram's: filled with something in it, dashed and with "≈" where
// nobody has confirmed the place. `zoom` shows one part alone.
// With `edits` it is where the parts ("parts") or the ports ("ports") are
// put: press and drag.
Item {
    id: root

    property string view: "tower"
    property string face: "back"
    // LaptopPorts' or DeskCalibration's modules and rows, of every face
    property var modules: []
    property var ports: []
    property bool labels: true
    // say in its name how many are in use (where no tab does)
    property bool counts: false
    // the calibration's: each port's turn in the round, for its icon
    property bool numbers: false
    property string zoom: ""
    // the port under the pointer and the one picked, by id, and the part
    property string hot: ""
    property string chosen: ""
    property string part: ""
    signal portClicked(var port)
    signal partPicked(string id)

    property string edits: ""
    // "ports": the kind a press on a part puts there, and what puts it
    // there and says its key: (type, module, fx, fy) => key
    property string arm: ""
    property var adds: null
    signal portMoved(int key, real fx, real fy)
    signal partMoved(string id, real fx, real fy)
    signal partSized(string id, real w, real h)

    readonly property var parts: modules.filter(m => m.face === face && (zoom === "" || m.id === zoom))
    readonly property var shown: ports.filter(p => p.side === face && (zoom === "" || p.module === zoom))
    readonly property int live: shown.filter(p => p.connected).length
    readonly property int groups: new Set(shown.map(p => p.module)).size

    // ---- the lengths -----------------------------------------------------
    // (a face with no port keeps no room for names, and is drawn as big)
    readonly property real labelWide: labels && shown.length > 0 ? Math.max(Tokens.t(112), Math.min(Tokens.t(210), width * 0.3)) : 0
    readonly property real labelHigh: Tokens.t(38)
    readonly property real gap: Tokens.t(4)
    readonly property real reach: labels ? Tokens.t(20) : Tokens.t(6)
    readonly property real heading: groups > 1 ? Tokens.t(16) : 0
    // the least height at which every label can be read, with what is in the
    // port under its name. In the round it is the numbers that count, and
    // the drawing has to be seen whole from behind the machine: there the
    // name alone will do.
    readonly property real leastHeight: top.height + Tokens.t(10) + Math.max(Tokens.t(240), labels ? Ports.map.leaderHeight(shown.length, groups, Tokens.t(numbers ? 21 : 34), gap, heading) : 0)

    // the piece of the face that is drawn: all of it, or a part and a rim
    readonly property size mm: Ports.map.faceSize(face, view)
    readonly property rect piece: {
        const m = zoom === "" ? null : parts[0];
        if (!m)
            return Qt.rect(0, 0, 1, 1);
        const rim = 8, dx = rim / mm.width, dy = rim / mm.height;
        const x = Math.max(0, m.x - dx), y = Math.max(0, m.y - dy);
        return Qt.rect(x, y, Math.min(1, m.x + m.w + dx) - x, Math.min(1, m.y + m.h + dy) - y);
    }
    // px a millimetre
    readonly property real grain: Math.max(0.1, Math.min((room.width - 2 * (labelWide + reach)) / (piece.width * mm.width), (room.height - Tokens.t(10)) / (piece.height * mm.height)))
    readonly property rect body: {
        const w = Math.round(piece.width * mm.width * grain), h = Math.round(piece.height * mm.height * grain);
        return Qt.rect(Math.round((room.width - w) / 2), Math.round((room.height - Tokens.t(10) - h) / 2), w, h);
    }
    function at(fx: real, fy: real): point {
        return Qt.point(body.x + (fx - piece.x) / piece.width * body.width, body.y + (fy - piece.y) / piece.height * body.height);
    }
    function from(x: real, y: real): point {
        return Qt.point(piece.x + (x - body.x) / body.width * piece.width, piece.y + (y - body.y) / body.height * piece.height);
    }

    readonly property var lines: !labels ? [] : Ports.map.leaders(shown.map(p => {
        const e = at(p.fx, p.fy);
        return {
            x: e.x,
            y: e.y,
            module: p.module
        };
    }), {
        left: body.x,
        right: body.x + body.width,
        width: room.width,
        height: room.height,
        labelWide: labelWide,
        labelHigh: labelHigh,
        gap: gap,
        heading: heading,
        row: 3 * grain,
        lane: Tokens.t(5)
    })

    // ---- its name, and which way it is looked at ----
    Column {
        id: top

        width: parent.width
        spacing: Tokens.t(1)

        Txt {
            width: parent.width
            text: Ports.faceName(root.face) + (root.counts && root.live > 0 ? `  ·  ${root.live} in use` : "")
            label: true
            horizontalAlignment: Text.AlignHCenter
            color: Colours.bright
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
        }
        Txt {
            width: parent.width
            text: Ports.facing(root.face)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
    }

    Item {
        id: room

        anchors.top: top.bottom
        anchors.topMargin: Tokens.t(6)
        anchors.bottom: parent.bottom
        width: parent.width

        // ---- the case ----
        Repeater {
            model: root.zoom === "" && root.face !== "top" ? 2 : 0

            Rectangle {
                required property int index

                x: root.body.x + root.body.width * (index ? 0.8 : 0.08)
                y: root.body.y + root.body.height
                width: root.body.width * 0.12
                height: Tokens.t(6)
                color: Colours.edgeStrong
            }
        }
        CutBox {
            objectName: "caseBody"
            x: root.body.x
            y: root.body.y
            width: root.body.width
            height: root.body.height
            cut: root.zoom === "" ? Tokens.t(6) : 0
            color: Colours.plate
            borderColor: root.edits !== "" ? Colours.ion : Colours.edgeStrong
            borderWidth: root.edits !== "" ? 2 : 1
        }
        // what a tower has besides: a fan behind, a door in front
        Rectangle {
            readonly property real r: 60 * root.grain

            visible: root.zoom === "" && root.view === "tower" && root.face === "back"
            x: root.body.x + root.body.width * 0.67 - r
            y: root.body.y + root.body.height * 0.2 - r
            width: 2 * r
            height: width
            radius: r
            color: "transparent"
            border.width: 1
            border.color: Colours.edge

            Rectangle {
                anchors.centerIn: parent
                width: parent.width * 0.32
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 1
                border.color: Colours.edge
            }
        }
        Rectangle {
            visible: root.zoom === "" && root.view === "tower" && root.face === "front"
            x: root.body.x + root.body.width * 0.12
            y: root.body.y + root.body.height * 0.18
            width: root.body.width * 0.76
            height: root.body.height * 0.74
            color: "transparent"
            border.width: 1
            border.color: Colours.edge
        }

        // ---- its parts ----
        Repeater {
            model: root.parts.length

            Item {
                id: slab

                required property int index
                readonly property var part: root.parts[index] ?? ({})
                readonly property bool picked: root.edits === "parts" && root.part === part.id
                readonly property bool wants: (part.state ?? "") !== ""
                readonly property point corner: root.at(part.x ?? 0, part.y ?? 0)
                readonly property bool bare: !root.shown.some(p => p.module === part.id)

                objectName: "slab"
                x: corner.x
                y: corner.y
                width: (part.w ?? 0) / root.piece.width * root.body.width
                height: (part.h ?? 0) / root.piece.height * root.body.height

                // (a small box is all one part)
                Shape {
                    anchors.fill: parent
                    visible: slab.part.kind !== "chassis"
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: Colours.base
                        strokeColor: slab.picked ? Colours.bright : slab.wants ? Colours.hazard : root.edits !== "" ? Colours.ion : Colours.edgeStrong
                        strokeWidth: slab.picked ? 2 : 1
                        strokeStyle: slab.part.absent ? ShapePath.DashLine : ShapePath.SolidLine
                        dashPattern: [5, 4]

                        PathRectangle {
                            width: slab.width
                            height: slab.height
                        }
                    }
                }
                Txt {
                    readonly property bool upright: slab.height > slab.width * 1.6
                    readonly property real deep: Math.min(slab.width, slab.height)
                    readonly property bool two: deep >= Tokens.font.tiny * 2.6

                    anchors.centerIn: parent
                    width: (upright ? slab.height : slab.width) - Tokens.t(6)
                    rotation: upright ? 90 : 0
                    visible: slab.part.kind !== "chassis" && (slab.bare || root.edits === "parts") && implicitHeight <= deep + 2
                    text: (slab.part.name ?? "") + (slab.part.state === "gone" ? " (gone)" : slab.part.state === "swapped" ? " (another is here)" : slab.part.state === "new" ? " (new)" : "")
                    horizontalAlignment: Text.AlignHCenter
                    // (over two lines where they fit, else a little smaller)
                    wrapMode: two ? Text.Wrap : Text.NoWrap
                    maximumLineCount: two ? 2 : 1
                    fontSizeMode: two ? Text.FixedSize : Text.HorizontalFit
                    minimumPixelSize: Math.round(Tokens.font.tiny * 0.8)
                    elide: Text.ElideRight
                    color: slab.wants ? Colours.hazard : slab.picked ? Colours.bright : Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
                // the corner it is made bigger by
                Rectangle {
                    visible: slab.picked
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    width: Tokens.t(9)
                    height: width
                    color: Colours.bright
                }
            }
        }

        // ---- the ports ----
        // (by number, so that a change of what is plugged in makes no line
        // anew)
        Repeater {
            model: root.shown.length

            Item {
                id: port

                required property int index
                readonly property var row: root.shown[index] ?? ({})
                readonly property var lead: root.lines[index] ?? null
                readonly property bool sure: row.calibrated === true
                readonly property bool lit: root.hot === row.id || root.chosen === row.id
                readonly property bool turnNow: root.numbers && (row.number ?? 0) > 0 && row.number === Ports.deskWizard.next
                readonly property color ink: lit || turnNow ? Colours.bright : row.connected ? Colours.coolant : sure ? Colours.label : Colours.hazard
                readonly property point spot: root.at(row.fx ?? 0, row.fy ?? 0)

                objectName: "deskPort"
                anchors.fill: parent

                Shape {
                    anchors.fill: parent
                    visible: port.lead !== null
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: port.ink
                        strokeWidth: port.row.connected ? 2.5 : port.lit || port.turnNow ? 2 : 1
                        strokeStyle: port.sure ? ShapePath.SolidLine : ShapePath.DashLine
                        dashPattern: [4, 3]

                        PathPolyline {
                            path: port.lead?.line ?? []
                        }
                    }
                }
                PortSocket {
                    x: port.spot.x
                    y: port.spot.y
                    type: port.row.type ?? "other"
                    turn: port.row.turn ?? 0
                    grain: root.grain
                    ink: port.ink
                    live: port.row.connected === true
                    sure: port.sure
                    lit: port.lit || port.turnNow
                }
                // the part's name, over the first of its labels
                Txt {
                    visible: port.lead?.heads === true
                    x: port.lead?.left ? 0 : room.width - width
                    y: (port.lead?.y ?? 0) - (port.lead?.high ?? 0) / 2 - root.heading
                    width: root.labelWide
                    height: root.heading
                    verticalAlignment: Text.AlignVCenter
                    text: root.modules.find(m => m.id === port.row.module)?.name ?? ""
                    label: true
                    elide: Text.ElideRight
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
                CutBox {
                    id: tag

                    readonly property bool tall: height >= Tokens.t(33)
                    readonly property string doing: port.row.connected ? port.row.deviceName : port.row.linked === false && !Ports.mute(port.row.type) ? "Not linked yet" : port.row.heard || (port.row.mapped ? "Empty" : "No live state")

                    objectName: "deskLabel"
                    visible: port.lead !== null
                    x: port.lead?.left ? 0 : room.width - width
                    y: (port.lead?.y ?? 0) - height / 2
                    width: root.labelWide
                    height: port.lead?.high ?? 0
                    tr: Tokens.t(5)
                    color: port.lit || port.turnNow ? Colours.plateRaised : Colours.plate
                    borderColor: port.ink

                    Icon {
                        id: glyph

                        x: Tokens.t(6)
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !number.visible
                        text: Ports.typeOf(port.row.type ?? "").icon
                        size: Tokens.ti(14)
                        fill: port.row.connected ? 1 : 0
                        color: port.ink
                    }
                    Txt {
                        id: number

                        x: Tokens.t(6)
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.numbers && (port.row.number ?? 0) > 0
                        text: port.row.number ?? ""
                        color: Colours.ion
                        font.pixelSize: Tokens.font.small
                        font.weight: Font.Bold
                    }
                    Column {
                        id: words

                        x: Tokens.t(27)
                        width: parent.width - x - Tokens.t(5)
                        anchors.verticalCenter: parent.verticalCenter

                        Txt {
                            width: parent.width
                            text: (port.sure ? "" : "≈ ") + (port.row.label ?? "")
                            elide: Text.ElideRight
                            color: port.lit ? Colours.bright : port.row.connected && !tag.tall ? Colours.coolant : Colours.text
                            font.pixelSize: tag.tall ? Tokens.font.small : Tokens.font.tiny
                            font.weight: port.row.connected ? Font.Bold : Font.Normal
                        }
                        Txt {
                            width: parent.width
                            visible: tag.tall
                            text: tag.doing
                            elide: Text.ElideRight
                            color: port.row.connected ? Colours.coolant : Colours.label
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: root.over(port.row.id, containsMouse)
                        onClicked: root.portClicked(port.row)
                    }
                }
            }
        }

        // ---- the hand on it ----
        // (one for the whole face, which takes the port nearest: they are
        // nearer to each other than a finger is wide)
        MouseArea {
            id: hand

            property int held: 0
            property string moves: ""
            property bool sizes: false
            // where what is held was, and the pointer: it goes as far as
            // the pointer does, though a press can move the drawing (a
            // line of keys that comes in over it)
            property point was: Qt.point(0, 0)
            property point grip: Qt.point(0, 0)

            objectName: "faceHand"
            x: root.body.x - Tokens.t(6)
            y: root.body.y - Tokens.t(6)
            width: root.body.width + Tokens.t(12)
            height: root.body.height + Tokens.t(12)
            hoverEnabled: true
            preventStealing: root.edits !== ""
            cursorShape: root.edits === "ports" && root.arm !== "" ? Qt.CrossCursor : root.edits === "parts" && moves !== "" ? Qt.ClosedHandCursor : near !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor

            property string near: ""

            // (nearly on it, while a press beside it puts another there)
            function nearest(px: real, py: real): var {
                let best = null, least = Tokens.t(root.arm !== "" ? 3 : 14);
                for (const p of root.shown) {
                    const e = root.at(p.fx, p.fy);
                    const s = Ports.sockets[p.type] ?? Ports.sockets.other;
                    // (inside a wide one is on it, however far its middle is)
                    const upright = p.turn % 180 !== 0;
                    const dx = Math.max(0, Math.abs(e.x - px) - (upright ? s[1] : s[0]) * root.grain / 2), dy = Math.max(0, Math.abs(e.y - py) - (upright ? s[0] : s[1]) * root.grain / 2);
                    const far = Math.hypot(dx, dy) + Math.hypot(e.x - px, e.y - py) / 1000;
                    if (far < least) {
                        least = far;
                        best = p;
                    }
                }
                return best;
            }
            // the smallest part there: a panel on a panel can be reached
            function partAt(f: point): var {
                return root.parts.filter(m => !m.absent && f.x >= m.x && f.x <= m.x + m.w && f.y >= m.y && f.y <= m.y + m.h).sort((a, b) => a.w * a.h - b.w * b.h)[0] ?? null;
            }
            // in line with a port of the same part that is nearly so
            function lined(key: int, f: point): point {
                const me = root.shown.find(p => p.key === key);
                let x = f.x, y = f.y, dx = 1.3, dy = 1.3;
                for (const p of root.shown) {
                    if (p.key === key || p.module !== me?.module)
                        continue;
                    const ox = Math.abs(p.fx - f.x) * root.mm.width, oy = Math.abs(p.fy - f.y) * root.mm.height;
                    if (ox < dx) {
                        dx = ox;
                        x = p.fx;
                    }
                    if (oy < dy) {
                        dy = oy;
                        y = p.fy;
                    }
                }
                return Qt.point(x, y);
            }

            onPressed: e => {
                const px = e.x + x, py = e.y + y, f = root.from(px, py);
                held = 0;
                moves = "";
                sizes = false;
                grip = mapToItem(null, e.x, e.y);
                if (root.edits === "parts") {
                    const old = root.parts.find(m => m.id === root.part);
                    const foot = old ? root.at(old.x + old.w, old.y + old.h) : null;
                    if (foot && Math.abs(px - foot.x + Tokens.t(4)) < Tokens.t(9) && Math.abs(py - foot.y + Tokens.t(4)) < Tokens.t(9)) {
                        moves = old.id;
                        sizes = true;
                        was = Qt.point(old.w, old.h);
                        return;
                    }
                    const m = root.parts.filter(p => f.x >= p.x && f.x <= p.x + p.w && f.y >= p.y && f.y <= p.y + p.h).sort((a, b) => a.w * a.h - b.w * b.h)[0];
                    root.partPicked(m?.id ?? "");
                    if (m) {
                        moves = m.id;
                        was = Qt.point(m.x, m.y);
                    }
                } else if (root.edits === "ports") {
                    const p = nearest(px, py);
                    const m = partAt(f);
                    if (p) {
                        held = p.key;
                        was = Qt.point(p.fx, p.fy);
                        root.portClicked(p);
                    } else if (root.arm !== "" && m && root.adds) {
                        was = f;
                        held = root.adds(root.arm, m.id, f.x, f.y);
                    } else {
                        root.partPicked(m?.id ?? "");
                    }
                }
            }
            onPositionChanged: e => {
                if (!pressed || root.edits === "") {
                    const id = nearest(e.x + x, e.y + y)?.id ?? "";
                    if (near !== id) {
                        root.over(near, false);
                        near = id;
                        root.over(near, true);
                    }
                    return;
                }
                const now = mapToItem(null, e.x, e.y);
                const to = Qt.point(was.x + (now.x - grip.x) / root.body.width * root.piece.width, was.y + (now.y - grip.y) / root.body.height * root.piece.height);
                if (moves !== "" && sizes) {
                    root.partSized(moves, to.x, to.y);
                } else if (moves !== "") {
                    root.partMoved(moves, to.x, to.y);
                } else if (held > 0) {
                    const at = lined(held, to);
                    root.portMoved(held, at.x, at.y);
                }
            }
            onReleased: {
                held = 0;
                moves = "";
            }
            onExited: {
                root.over(near, false);
                near = "";
            }
            onClicked: e => {
                if (root.edits !== "")
                    return;
                const p = nearest(e.x + x, e.y + y);
                if (p)
                    root.portClicked(p);
            }
        }
    }
    function over(id: string, inside: bool): void {
        if (inside)
            hot = id;
        else if (hot === id)
            hot = "";
    }
}
