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
// A click leaves the line there as a marker with its figure beside it; the
// next click on the ruler takes it off.
Item {
    id: root

    // the Retouch it lies on, which it is as large as
    required property var desk
    property bool out: false

    // its two ends, in the picture's pixels, and whether it has been laid
    property point from
    property point to
    property bool laid: false
    // how far from the start the marker is (below 0: there is none)
    property real marker: -1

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

    // the line under the pointer: how far from the start, below 0 for none
    readonly property real at: hand.containsMouse && !hand.pulled ? hand.at : -1

    function text(px: real): string {
        return Math.round(px) + " px";
    }

    // put across the middle of what is on show, as long as a round number
    function lay(): void {
        const v = desk.view;
        const room = v.width * 0.6;
        const len = room >= 100 ? Math.floor(room / 100) * 100 : Math.max(10, Math.floor(room / 10) * 10);
        const x = Math.round(v.x + (v.width - len) / 2), y = Math.round(v.y + v.height / 2);
        marker = -1;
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

        // the marker, and the line under the pointer
        Repeater {
            model: 2

            Rectangle {
                required property int index
                readonly property real px: index === 0 ? root.marker : root.at

                objectName: index === 0 ? "stickMarker" : "stickLine"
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

            readonly property real at: Math.max(0, Math.min(root.length, Math.round(mouseX / root.k)))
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
                    root.marker = root.marker >= 0 ? -1 : at;
                    Sounds.play("tick");
                }
                pulled = false;
            }
            onCanceled: pulled = false
        }
    }

    // The figures that stand off it: the marker's, and the ruler's own when
    // it is too short to hold it. Level whichever way the ruler lies; the
    // one above it and the other below, or with no room there the other way.
    Repeater {
        model: 2

        CutBox {
            id: tag

            required property int index
            readonly property bool marks: index === 0
            readonly property real px: marks ? root.marker : root.length / 2
            readonly property point foot: root.onShow(Qt.point(root.from.x + root.along.x * px, root.from.y + root.along.y * px))
            readonly property real clear: root.thick / 2 + Tokens.s(4) + (Math.abs(root.up.x) * width + Math.abs(root.up.y) * height) / 2
            readonly property int side: {
                const want = marks ? 1 : -1;
                const fits = s => {
                    const x = foot.x + root.up.x * clear * s, y = foot.y + root.up.y * clear * s;
                    return x >= width / 2 && x <= root.width - width / 2 && y >= height / 2 && y <= root.height - height / 2;
                };
                return fits(want) || !fits(-want) ? want : -want;
            }

            objectName: marks ? "stickMarkerTag" : "stickShortTag"
            visible: marks ? root.marker >= 0 && root.marker <= root.length : !figure.visible
            x: Math.round(foot.x + root.up.x * clear * side - width / 2)
            y: Math.round(foot.y + root.up.y * clear * side - height / 2)
            width: words.implicitWidth + Tokens.s(12)
            height: words.implicitHeight + Tokens.s(6)
            tl: Tokens.s(4)
            br: Tokens.s(4)
            color: Colours.alpha(Colours.crust, 0.9)
            borderColor: words.color

            Txt {
                id: words

                anchors.centerIn: parent
                fades: false
                text: tag.marks ? root.text(root.marker) : figure.text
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
                // (a marker the ruler no longer reaches is gone)
                onReleased: if (root.marker > root.length)
                    root.marker = -1
            }
        }
    }
}
