// components/SideTray.qml
import QtQuick
import qs.config
import qs.services

// A tray that slides out from under a side of a window's main plate, far
// end first, as the darkroom's do: a machined plate that hangs a little
// way down the plate's side and stops as far short of its foot, its
// gussets under the plate's edge. What it holds goes in it. The window
// keeps room for it beside the plate (`room`), or gives it some of the
// plate's (`room * slid`), and tells AppWindow of it (`shapeTrays`), so
// that the window's outline takes it in as far as it is out. Declare it
// before the plate, or give the plate a higher z.
//
//   SideTray { side: "left"; beside: plate; wide: Tokens.t(186); out: win.tabsOut; Tabs {} }
Item {
    id: root

    // which side of the plate it comes out of: "left" or "right"
    property string side: "right"
    property Item beside: null
    property bool out: false
    // the room for what it holds, across
    property real wide: Tokens.s(160)
    property color accent: Colours.accent
    // it glides, once the window is on screen
    property bool glides: true

    // how much of it is under the plate, and its margin round what it holds
    readonly property real rim: Tokens.s(8)
    readonly property real pad: Tokens.s(14)
    // how far down the plate's side it hangs, and ends above its foot
    readonly property real drop: Tokens.s(34)
    // what it takes beside the plate, all the way out
    readonly property real room: metal.width - rim
    // how far it is out, 0 to 1
    property real slid: out ? 1 : 0

    default property alias content: hold.data

    Behavior on slid {
        enabled: root.glides
        Anim {}
    }

    // its edge as drawn, in its own px (Geom.joined puts it to the plate's)
    function chain(): var {
        return metal.geo.outline.slice(0, -1).map(p => Qt.point(metal.x + (metal.flipX < 0 ? metal.width - p.x : p.x), p.y));
    }

    x: !beside ? 0 : side === "left" ? beside.x + rim - width : beside.x + beside.width - rim
    y: (beside?.y ?? 0) + drop
    width: metal.width * slid
    height: metal.height
    clip: true
    visible: slid > 0

    MachinedPlate {
        id: metal

        x: root.side === "left" ? 0 : root.width - width
        edge: root.side === "left" ? "right" : "left"
        gusset: Tokens.s(10)
        cutStart: Tokens.s(14)
        cutEnd: Tokens.s(8)
        notchAt: 0.8
        along: Math.max(Tokens.s(80), Math.round((root.beside?.height ?? 0) - root.drop * 2) - gusset * 2)
        out: root.wide + root.pad * 2 + root.rim
        accent: root.accent

        // clicks on it stay on it
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
        }
        Item {
            id: hold

            x: root.pad + (root.side === "left" ? 0 : root.rim)
            y: metal.gusset + root.pad
            width: root.wide
            height: metal.along - root.pad * 2
        }
    }
}
