// components/SideTray.qml
import QtQuick
import qs.config
import qs.services

// A panel that slides out from under a side of a window's tablet
// (components/Slate.qml), on two rods, behind the hand grip that is its far
// end. In, the grip alone stands at the tablet's side, with its light in
// the accent; out, the panel is between the two and the light is the
// coolant's. What the panel holds goes in it. The window keeps room for it
// beside the tablet (`room`), or gives it some of the tablet's (`stands`,
// as far as it is out now), and tells AppWindow of it (`shapeTrays`), so
// that the window's outline takes in the grip and as much of the panel as
// is out. Declare it before the tablet, or give the tablet a higher z.
//
//   SideTray { side: "left"; beside: plate; wide: Tokens.t(186); out: win.tabsOut; Tabs {} }
Item {
    id: root

    // which side of the tablet it comes out of: "left" or "right"
    property string side: "right"
    property Item beside: null
    property bool out: false
    // the room for what it holds, across
    property real wide: Tokens.s(160)
    // it glides, once the window is on screen
    property bool glides: true

    readonly property bool turned: side === "right"
    // how much of it is under the tablet, and its margin round what it holds
    readonly property real rim: Tokens.s(10)
    readonly property real pad: Tokens.s(10)
    // how far the grip stands out, and how much shorter than it the panel
    // is at either end
    readonly property real grip: Tokens.s(17)
    readonly property real lap: Tokens.s(7)
    // how far down the tablet's side it is, and ends above its foot: less
    // beside a low one, which has no height to spare
    readonly property real drop: Math.max(Tokens.s(30), Math.min(Tokens.s(66), Tokens.s(30) + Math.round(((beside?.height ?? 0) - Tokens.s(340)) / 6)))
    readonly property real body: wide + pad * 2
    // what it takes beside the tablet all the way out, and now
    readonly property real room: grip + body
    readonly property real stands: grip + body * slid
    // how far it is out, 0 to 1
    property real slid: out ? 1 : 0

    // the servo that runs it out and back, or the user's own pair. The other
    // side's tray, moving in the same moment, stands down for it (leadMove).
    onOutChanged: if (glides)
        Sounds.leadMove(out ? Sounds.pick("settings-panels-out", "servo") : Sounds.pick("settings-panels-in", "servo"))

    default property alias content: hold.data

    Behavior on slid {
        enabled: root.glides
        Anim {}
    }

    // a point of a left one, on this side
    function at(px: real, py: real): point {
        return Qt.point(turned ? width - px : px, py);
    }
    // the grip's far edge, from its top to its foot: cut corners, and a
    // hold for the fingers half way
    function hand(): var {
        const h = height, c = Tokens.s(10), d = Tokens.s(6), a = h * 0.32, b = h * 0.68;
        return [[c, 0], [0, c], [0, a], [d, a + d], [d, b - d], [0, b], [0, h - c], [c, h]].map(p => at(p[0], p[1]));
    }
    // its whole edge as drawn, from under the tablet out and back, in its
    // own px (Geom.joined puts it to the tablet's)
    function chain(): var {
        const w = width, h = height;
        const start = slid > 0 ? [at(w, lap), at(grip, lap), at(grip, 0)] : [at(w, 0)];
        const end = slid > 0 ? [at(grip, h), at(grip, h - lap), at(w, h - lap)] : [at(w, h)];
        return start.concat(hand(), end);
    }

    x: !beside ? 0 : turned ? beside.x + beside.width - rim : beside.x + rim - width
    y: (beside?.y ?? 0) + drop
    width: stands + rim
    height: Math.max(0, Math.round((beside?.height ?? 0) - drop * 2))
    clip: true

    // clicks on it stay on it
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
    }

    // the panel, out from under the tablet
    Item {
        id: panel

        visible: root.slid > 0
        x: root.turned ? root.width - width : 0
        width: root.room + root.rim
        height: root.height

        Steel {
            // (its own far edge is behind the grip)
            x: root.turned ? 0 : root.grip - Tokens.s(4)
            y: root.lap
            width: parent.width - root.grip + Tokens.s(4)
            height: parent.height - root.lap * 2
            points: [Qt.point(0.5, 0.5), Qt.point(width - 0.5, 0.5), Qt.point(width - 0.5, height - 0.5), Qt.point(0.5, height - 0.5)]
            shine: 0.1
            shade: 0
            line: Colours.edge
        }
        // the rods it runs on
        Repeater {
            model: 2

            Rectangle {
                required property int index

                x: root.turned ? 0 : root.grip
                y: index === 0 ? Tokens.s(11) : panel.height - Tokens.s(14)
                width: root.body + root.rim
                height: Tokens.s(3)
                color: Colours.surface0

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Colours.edgeStrong
                }
            }
        }
        Item {
            id: hold

            x: root.turned ? root.rim + root.pad : root.grip + root.pad
            y: Tokens.s(14) + root.pad
            width: root.wide
            height: Math.max(0, panel.height - y * 2)
        }
    }

    // the grip
    Steel {
        anchors.fill: parent
        points: {
            const near = root.slid > 0 ? root.grip : root.width;
            return root.height > 0 ? Geom.inset([root.at(near, 0)].concat(root.hand(), [root.at(near, root.height)]), 0.5) : [];
        }
        shine: 0.3
        shade: 0.14
        line: Colours.alpha(Colours.edgeStrong, 0.8)
    }
    // its light, down the hold
    Rectangle {
        objectName: "trayLight"
        x: root.turned ? root.width - width - Tokens.s(9) : Tokens.s(9)
        y: Math.round(root.height * 0.32) + Tokens.s(12)
        width: Tokens.s(2)
        height: Math.max(0, Math.round(root.height * 0.36) - Tokens.s(24))
        color: root.out ? Colours.coolant : Colours.alpha(Colours.accent, 0.85)

        Behavior on color {
            enabled: root.glides
            CAnim {}
        }
    }
    // ribs over and under it, as many as there is room for
    Repeater {
        model: 2

        Column {
            id: ribs

            required property int index
            readonly property int most: Math.floor((root.height * 0.32 - Tokens.s(24)) / Tokens.s(10))

            x: root.turned ? root.width - width - Tokens.s(4) : Tokens.s(4)
            y: index === 0 ? Tokens.s(16) : root.height - Tokens.s(16) - height
            spacing: Tokens.s(8) - 1

            Repeater {
                model: Math.max(0, Math.min(9, ribs.most))

                Rectangle {
                    width: Tokens.s(9)
                    height: Tokens.s(2) + 1
                    color: Colours.alpha(Colours.edgeStrong, 0.7)

                    Rectangle {
                        width: parent.width
                        height: parent.height - 1
                        color: Colours.crust
                    }
                }
            }
        }
    }
}
