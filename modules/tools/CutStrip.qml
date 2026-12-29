// modules/tools/CutStrip.qml
import QtQuick
import qs.config
import qs.services

// The strip of a trimmer's deck (SoundTrimDeck, TrimDeck): what is kept of
// a file between two handles, the spans marked to be cut out of it, the
// seams where a cut has closed it up, and the playhead. What the strip is a
// picture of (a waveform, a row of frames) is written inside it and lies
// under all of that. All times are milliseconds of what is left, closed up.
//
// It keeps nothing itself: it says what the hand does. A press on a
// handle's grip drags it (`handled`); a drag between the handles marks a
// span (`marked`, with Shift one `more`); a click on a marked span takes it
// back (`unmarked`). A click anywhere else, and a press outside what is
// kept, is the nearer handle's, which comes to it; or with `seeks` the
// playhead's (`sought`), which can be dragged along too.
Item {
    id: root

    property bool ready: false
    // it can be worked (off while a save is made)
    property bool live: true
    property real total: 0
    property real inAt: 0
    property real outAt: 0
    property var spans: []
    property var seams: []
    property color tint: Colours.coolant
    // the handle the arrows move, lit: "in", "out" or ""
    property string held: ""
    property bool seeks: false
    // where the playhead is, and whether it is on show
    property real head: 0
    property bool headShown: false
    // (the rig's checks find the parts by it: soundTrimSeam, soundTrimHead)
    property string mark: "cut"
    // how near a handle a press is its own
    property real grip: Tokens.s(14)
    readonly property bool pressed: hand.pressed
    default property alias face: under.data

    // a hand has taken hold: of "in", "out", the playhead ("seek") or a
    // "span" it is drawing; and has let go
    signal taken(string what)
    signal handled(string which, real ms)
    signal sought(real ms)
    signal marked(real from, real to, bool more)
    signal unmarked(real ms)
    signal released(string what)

    function at(ms: real): real {
        return total > 0 ? ms / total * width : 0;
    }

    objectName: mark + "Strip"

    Item {
        id: under

        anchors.fill: parent
    }
    // what goes
    Rectangle {
        visible: root.ready
        width: root.at(root.inAt)
        height: parent.height
        color: Colours.alpha(Colours.crust, 0.8)
    }
    Rectangle {
        visible: root.ready
        x: root.at(root.outAt)
        width: parent.width - x
        height: parent.height
        color: Colours.alpha(Colours.crust, 0.8)
    }
    // what stays
    Rectangle {
        visible: root.ready
        x: root.at(root.inAt)
        width: root.at(root.outAt) - x
        height: parent.height
        color: "transparent"
        border.color: root.tint
        border.width: 2
    }
    // the seams, where a cut has closed it up
    Repeater {
        model: root.ready ? root.seams : []

        Rectangle {
            required property real modelData

            objectName: root.mark + "Seam"
            x: Math.round(root.at(modelData) - width / 2)
            y: Tokens.s(1)
            width: 2
            height: root.height - y * 2
            color: Colours.hazard
        }
    }
    // the spans to cut out: dimmed as what goes, and struck through
    Repeater {
        model: root.ready ? root.spans : []

        Rectangle {
            required property var modelData

            objectName: root.mark + "Span"
            x: root.at(modelData[0])
            width: Math.max(1, root.at(modelData[1]) - x)
            height: root.height
            color: Colours.alpha(Colours.crust, 0.7)
            border.color: Colours.hazard
            border.width: 1

            Rectangle {
                anchors.fill: parent
                color: Colours.alpha(Colours.hazard, 0.18)
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 2
                color: Colours.hazard
            }
        }
    }
    // the handles: the one the arrows move is lit
    Repeater {
        model: ["in", "out"]

        Rectangle {
            required property string modelData
            readonly property bool lit: root.held === modelData

            visible: root.ready
            x: root.at(modelData === "out" ? root.outAt : root.inAt) - (modelData === "out" ? 0 : width)
            y: -Tokens.s(3)
            width: Tokens.s(lit ? 10 : 8)
            height: root.height + Tokens.s(6)
            color: lit ? Colours.bright : root.tint

            Rectangle {
                anchors.centerIn: parent
                width: 2
                height: parent.height / 3
                color: Colours.crust
            }
        }
    }
    // the playhead (between two pixels too: in a long file it is a while
    // on each)
    Rectangle {
        objectName: root.mark + "Head"
        visible: root.ready && root.headShown
        antialiasing: true
        x: root.at(root.head) - 1
        y: -Tokens.s(5)
        width: 2
        height: root.height + Tokens.s(10)
        color: Colours.bright
    }

    MouseArea {
        id: hand

        anchors.fill: parent
        anchors.margins: -Tokens.s(6)
        enabled: root.ready && root.live
        cursorShape: Qt.PointingHandCursor

        // what the press does: "in" or "out" (that handle comes to it, and
        // follows), "seek" (the playhead does), "" (between the handles,
        // until it is a click or a drag), "span" (a drag marking a span)
        property string doing: ""
        property real pressX: 0
        property bool more: false

        function ms(mx: real): real {
            return Math.max(0, Math.min(1, (mx + anchors.margins) / root.width)) * root.total;
        }
        // the nearer handle takes the press, and comes to it
        function grab(mx: real): void {
            const x = mx + anchors.margins;
            const dIn = Math.abs(x - root.at(root.inAt)), dOut = Math.abs(x - root.at(root.outAt));
            doing = dIn < dOut || (dIn === dOut && x < root.at(root.inAt)) ? "in" : "out";
            root.taken(doing);
            root.handled(doing, ms(mx));
        }
        function seek(mx: real): void {
            doing = "seek";
            root.taken(doing);
            root.sought(ms(mx));
        }
        function clamp(ms: real): real {
            return Math.max(root.inAt, Math.min(root.outAt, ms));
        }
        // on a handle's grip, or outside what is kept, a press is the
        // handle's (or the playhead's); between them it waits to see
        onPressed: mouse => {
            Sounds.play("tick");
            const x = mouse.x + anchors.margins, a = root.at(root.inAt), b = root.at(root.outAt), g = root.grip / 2;
            doing = "";
            if (root.seeks) {
                if ((x >= a - root.grip && x <= a + g) || (x >= b - g && x <= b + root.grip))
                    grab(mouse.x);
                else if (x < a || x > b || (root.headShown && Math.abs(x - root.at(root.head)) <= g))
                    seek(mouse.x);
            } else if (x <= a + g || x >= b - g) {
                grab(mouse.x);
            }
            if (doing !== "")
                return;
            pressX = mouse.x;
            more = !!(mouse.modifiers & Qt.ShiftModifier);
        }
        onPositionChanged: mouse => {
            if (doing === "in" || doing === "out")
                root.handled(doing, ms(mouse.x));
            else if (doing === "seek")
                root.sought(ms(mouse.x));
            else if (doing === "span" || Math.abs(mouse.x - pressX) >= Tokens.s(4)) {
                if (doing === "") {
                    doing = "span";
                    root.taken(doing);
                }
                root.marked(clamp(ms(pressX)), clamp(ms(mouse.x)), more);
            }
        }
        // a click between the handles takes a span there back out of the
        // cut, or else is as a press outside them
        onReleased: mouse => {
            if (doing === "") {
                const at = ms(mouse.x);
                if (root.spans.some(c => at >= c[0] && at <= c[1])) {
                    root.unmarked(at);
                    return;
                }
                if (root.seeks)
                    seek(mouse.x);
                else
                    grab(mouse.x);
            }
            const was = doing;
            doing = "";
            root.released(was);
        }
        onCanceled: {
            const was = doing;
            doing = "";
            if (was !== "")
                root.released(was);
        }
    }
}
