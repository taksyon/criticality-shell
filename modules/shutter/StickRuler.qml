// modules/shutter/StickRuler.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// The darkroom's stick ruler: a ruler lying on the shot, over whatever
// tool is in hand. It is never part of the picture. It lies in the
// picture's own pixels, so it stays where it was put when the shot is
// zoomed or moved about, and measures the same at any zoom.
//
// Dragged by its body it moves; a point at each end pulls that end alone
// (Shift: in 15 degree steps). Its length stands in its middle. Under the
// pointer a line in the accent runs across it, and the figure in the middle
// is then that line's, in its colour: how far it is from the ruler's start.
// A click leaves the line there as a marker with its figure beside it, as many
// as are wanted; a click on a marker takes that one off.
Item {
    id: root

    // the Retouch it lies on, which it is as large as
    required property var desk
    property bool out: false

    // its two ends, in the picture's pixels, and whether it has been laid
    property point from
    property point to
    property bool laid: false
    // how far from the start each marker is, in order
    property var markers: []

    readonly property rect view: desk.view
    // screen pixels to one of the picture's
    readonly property real k: view.width > 0 ? width / view.width : 1
    readonly property real length: Math.hypot(to.x - from.x, to.y - from.y)
    readonly property real turn: Math.atan2(to.y - from.y, to.x - from.x)
    // the way it runs, and the way across it that points up the screen
    readonly property point along: Qt.point(Math.cos(turn), Math.sin(turn))
    readonly property bool flipped: along.x < -1e-6 || Math.abs(along.x) <= 1e-6 && along.y < 0
    readonly property point up: flipped ? Qt.point(-along.y, along.x) : Qt.point(along.y, -along.x)

    // level or upright: its lines are then put on whole pixels, or some
    // would be one bright and some two dim ones
    readonly property bool square: Math.min(Math.abs(along.x), Math.abs(along.y)) < 1e-6

    readonly property color line: Colours.text
    readonly property color lit: Colours.accent
    readonly property real thick: 2 * Math.ceil((figure.implicitHeight + Tokens.s(4)) / 2 + marks[0])
    // how long the lines are at every 100, 50, 25 and 10 pixels
    readonly property var marks: [Tokens.s(16), Tokens.s(12), Tokens.s(8), Tokens.s(5)]

    // A marker's figure is as wide as the ruler's own would be, so that where
    // each goes is told from where the markers are. Those too close to stand
    // side by side take turns: over the ruler, under it, then further out.
    readonly property real tagWidth: Math.ceil(widest.advanceWidth) + Tokens.s(12)
    readonly property real tagHeight: figure.implicitHeight + Tokens.s(6)
    // a figure's size across the ruler
    readonly property real tagAcross: Math.abs(up.x) * tagWidth + Math.abs(up.y) * tagHeight
    // (the other way about, where over the ruler is off the shot)
    readonly property int over: {
        const mid = onShow(Qt.point((from.x + to.x) / 2, (from.y + to.y) / 2));
        const far = thick / 2 + Tokens.s(4) + tagAcross / 2;
        const fits = s => {
            const x = mid.x + up.x * far * s, y = mid.y + up.y * far * s;
            return x >= tagWidth / 2 && x <= width - tagWidth / 2 && y >= tagHeight / 2 && y <= height - tagHeight / 2;
        };
        return fits(1) || !fits(-1) ? 1 : -1;
    }
    // for each marker how many figures out from the ruler its own is, below 0
    // on the under side: 1, -1, 2, -2, ... (-1 is the ruler's own figure's when
    // it is too short to hold it)
    readonly property var rows: {
        const apart = Math.min(Math.abs(along.x) > 1e-6 ? tagWidth / Math.abs(along.x) : Infinity, Math.abs(along.y) > 1e-6 ? tagHeight / Math.abs(along.y) : Infinity) + Tokens.s(3);
        const last = {};
        return markers.map(px => {
            for (let i = 0; ; i++) {
                const row = i % 2 ? -(i + 1) / 2 : i / 2 + 1;
                if (row === -1 && !figure.visible || row in last && (px - last[row]) * k < apart)
                    continue;
                last[row] = px;
                return row;
            }
        });
    }

    // the line under the pointer: how far from the start, below 0 for none
    readonly property real at: hand.containsMouse && !hand.pulled ? hand.at : -1

    function text(px: real): string {
        return Math.round(px) + " px";
    }

    // the marker the pointer is on, below 0 for none
    function markerAt(px: real): int {
        let best = -1;
        markers.forEach((m, i) => {
            if (Math.abs(m - px) * k <= 4 && (best < 0 || Math.abs(m - px) < Math.abs(markers[best] - px)))
                best = i;
        });
        return best;
    }
    // a click: the marker there off, else one put there
    function mark(px: real): void {
        const i = markerAt(px);
        markers = i >= 0 ? markers.filter((m, j) => j !== i) : markers.concat([px]).sort((a, b) => a - b);
    }

    // put across the middle of what is on show, as long as a round number
    function lay(): void {
        const v = desk.view;
        const room = v.width * 0.6;
        const len = room >= 100 ? Math.floor(room / 100) * 100 : Math.max(10, Math.floor(room / 10) * 10);
        const x = Math.round(v.x + (v.width - len) / 2), y = Math.round(v.y + v.height / 2);
        markers = [];
        from = Qt.point(x, y);
        to = Qt.point(x + len, y);
        laid = true;
    }
    // laid if it never was, or if none of it is on show any more
    function find(): void {
        const v = desk.view;
        if (!out || v.width <= 0)
            return;
        const seen = laid && [0, 0.25, 0.5, 0.75, 1].some(t => {
            const x = from.x + (to.x - from.x) * t, y = from.y + (to.y - from.y) * t;
            return x >= v.x && x <= v.x + v.width && y >= v.y && y <= v.y + v.height;
        });
        if (!seen)
            lay();
    }
    // a point of an item here, held inside the shot: what is dragged can
    // never be pulled out of reach
    function held(item: Item, x: real, y: real): point {
        const p = item.mapToItem(root, x, y);
        return Qt.point(Math.max(0, Math.min(width, p.x)), Math.max(0, Math.min(height, p.y)));
    }
    function onShow(p: point): point {
        return Qt.point((p.x - view.x) * k, (p.y - view.y) * k);
    }

    // The lines along both edges, as one path: only those on show (zoomed
    // in, most of a long ruler is not), and of the short ones only what
    // there is room to tell apart.
    function lines(): string {
        const ends = [[0, 0], [width, 0], [0, height], [width, height]].map(c => (view.x + c[0] / k - from.x) * along.x + (view.y + c[1] / k - from.y) * along.y);
        const reach = thick / k;
        const lo = Math.max(0, Math.min(...ends) - reach), hi = Math.min(length, Math.max(...ends) + reach);
        const all = [];
        const draw = (step, long, but) => {
            if (step * k < 4)
                return;
            for (let i = Math.max(1, Math.ceil(lo / step)); i * step <= hi; i++) {
                const px = i * step;
                // (one at the very end is the ruler's own edge)
                if (px >= length || but.some(b => px % b === 0))
                    continue;
                const x = (square ? Math.round(px * k) + 0.5 : px * k).toFixed(2);
                all.push("M" + x + " 0V" + long + "M" + x + " " + thick + "V" + (thick - long));
            }
        };
        draw(100, marks[0], []);
        draw(50, marks[1], [100]);
        draw(25, marks[2], [50]);
        draw(10, marks[3], [50]);
        return all.join("");
    }

    visible: out
    clip: true

    TextMetrics {
        id: widest

        font: figure.font
        text: root.text(root.length)
    }

    onOutChanged: find()
    Connections {
        target: root.desk

        // (a new picture; a crop, which can leave it outside)
        function onSourceChanged(): void {
            root.laid = false;
        }
        function onImageSizeChanged(): void {
            root.find();
        }
    }

    Item {
        id: stick

        readonly property point start: root.onShow(root.from)

        objectName: "stickRuler"
        x: root.square ? Math.round(start.x) : start.x
        y: (root.square ? Math.round(start.y) : start.y) - height / 2
        width: root.length * root.k
        height: root.thick
        transformOrigin: Item.Left
        rotation: root.turn * 180 / Math.PI

        Rectangle {
            anchors.fill: parent
            color: Colours.alpha(Colours.crust, 0.86)
            border.width: 1
            border.color: root.line
            antialiasing: true
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: 1
                strokeColor: root.line
                fillColor: "transparent"
                capStyle: ShapePath.FlatCap

                PathSvg {
                    path: root.visible ? root.lines() : ""
                }
            }
        }

        // the markers, and the line under the pointer
        Repeater {
            model: root.markers.length + 1

            Rectangle {
                required property int index
                readonly property real px: root.markers[index] ?? root.at

                objectName: index < root.markers.length ? "stickMarker" + index : "stickLine"
                visible: px >= 0 && px <= root.length
                x: px * root.k - width / 2
                width: 2
                height: root.thick
                color: root.lit
                antialiasing: true
            }
        }

        // its length, or how far along the pointer is. A ruler too short
        // for it has it beside it instead (below)
        Txt {
            id: figure

            objectName: "stickFigure"
            anchors.centerIn: parent
            visible: stick.width >= implicitWidth + Tokens.s(28)
            rotation: root.flipped ? 180 : 0
            fades: false
            text: root.text(root.at >= 0 ? root.at : root.length)
            color: root.at >= 0 ? root.lit : Colours.bright
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
        }

        MouseArea {
            id: hand

            // (on a marker, that marker's own place)
            readonly property real at: {
                const px = Math.max(0, Math.min(root.length, Math.round(mouseX / root.k)));
                return root.markers[root.markerAt(px)] ?? px;
            }
            property bool pulled: false
            property point grip
            property point wasFrom
            property point wasTo

            objectName: "stickHand"
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: pulled ? Qt.ClosedHandCursor : Qt.CrossCursor
            onPressed: mouse => {
                pulled = false;
                grip = root.held(hand, mouse.x, mouse.y);
                wasFrom = root.from;
                wasTo = root.to;
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return;
                const p = root.held(hand, mouse.x, mouse.y);
                // (a hand that clicks moves a little)
                if (!pulled && Math.hypot(p.x - grip.x, p.y - grip.y) < 5)
                    return;
                pulled = true;
                const dx = Math.round((p.x - grip.x) / root.k), dy = Math.round((p.y - grip.y) / root.k);
                root.from = Qt.point(wasFrom.x + dx, wasFrom.y + dy);
                root.to = Qt.point(wasTo.x + dx, wasTo.y + dy);
            }
            onReleased: {
                if (!pulled) {
                    root.mark(at);
                    Sounds.play("tick");
                }
                pulled = false;
            }
            onCanceled: pulled = false
        }
    }

    // The figures that stand off it: the markers', and the ruler's own when
    // it is too short to hold it. Level whichever way the ruler lies, and
    // kept inside the shot.
    Repeater {
        model: root.markers.length + 1

        CutBox {
            id: tag

            required property int index
            readonly property bool marks: index < root.markers.length
            readonly property real px: root.markers[index] ?? root.length / 2
            readonly property int row: root.rows[index] ?? -1
            readonly property point foot: root.onShow(Qt.point(root.from.x + root.along.x * px, root.from.y + root.along.y * px))
            readonly property real off: root.over * Math.sign(row) * (root.thick / 2 + root.tagAcross / 2 + Tokens.s(4) + (Math.abs(row) - 1) * (root.tagAcross + Tokens.s(3)))

            objectName: marks ? "stickMarkerTag" + index : "stickShortTag"
            visible: marks ? px <= root.length : !figure.visible
            x: Math.round(Math.max(0, Math.min(root.width - width, foot.x + root.up.x * off - width / 2)))
            y: Math.round(Math.max(0, Math.min(root.height - height, foot.y + root.up.y * off - height / 2)))
            width: root.tagWidth
            height: root.tagHeight
            tl: Tokens.s(4)
            br: Tokens.s(4)
            color: Colours.alpha(Colours.crust, 0.9)
            borderColor: words.color

            Txt {
                id: words

                anchors.centerIn: parent
                fades: false
                text: tag.marks ? root.text(tag.px) : figure.text
                color: tag.marks ? root.lit : figure.color
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
            }
        }
    }

    // the points its ends are pulled by
    Repeater {
        model: 2

        Rectangle {
            id: end

            required property int index
            readonly property bool first: index === 0
            readonly property point spot: root.onShow(first ? root.from : root.to)

            objectName: first ? "stickFrom" : "stickTo"
            x: spot.x - width / 2
            y: spot.y - height / 2
            width: Tokens.s(7) * 2
            height: width
            radius: width / 2
            color: pull.containsMouse || pull.pressed ? Colours.bright : Colours.crust
            border.width: 2
            border.color: Colours.bright

            Rectangle {
                anchors.centerIn: parent
                width: Tokens.s(2) * 2
                height: width
                radius: width / 2
                color: pull.containsMouse || pull.pressed ? Colours.crust : Colours.bright
            }
            MouseArea {
                id: pull

                property point grip
                property point was

                anchors.fill: parent
                anchors.margins: -Tokens.s(3)
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.SizeAllCursor
                onPressed: mouse => {
                    grip = root.held(pull, mouse.x, mouse.y);
                    was = end.first ? root.from : root.to;
                }
                onPositionChanged: mouse => {
                    if (!pressed)
                        return;
                    const p = root.held(pull, mouse.x, mouse.y);
                    const other = end.first ? root.to : root.from;
                    let x = Math.round(was.x + (p.x - grip.x) / root.k), y = Math.round(was.y + (p.y - grip.y) / root.k);
                    if (mouse.modifiers & Qt.ShiftModifier) {
                        const step = Math.PI / 12;
                        const long = Math.round(Math.hypot(x - other.x, y - other.y));
                        const turn = Math.round(Math.atan2(y - other.y, x - other.x) / step) * step;
                        x = other.x + Math.cos(turn) * long;
                        y = other.y + Math.sin(turn) * long;
                    }
                    if (Math.hypot(x - other.x, y - other.y) < 1)
                        return;
                    if (end.first)
                        root.from = Qt.point(x, y);
                    else
                        root.to = Qt.point(x, y);
                }
                // (the markers the ruler no longer reaches are gone)
                onReleased: root.markers = root.markers.filter(m => m <= root.length)
            }
        }
    }
}
