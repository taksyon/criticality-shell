// components/CornerTrigger.qml
import QtQuick
import qs.config

// A hot corner: the corner of the frame a drawer lives in, unmarked. The
// pointer in it (a short leg of the top or bottom frame and a shorter one
// of the side frame, either side of the corner) says `hovered`. A pointer
// thrown into a corner stops there, so the corner is the easiest place on
// the screen to reach; the legs keep to the frame, clear of the windows,
// and the side one stops short of the slots in the side frame.
// Give both legs to the window's input mask.
Item {
    id: root

    required property real thickness
    // the corner: in the top frame or the bottom, at the right or the left
    property bool fromTop: false
    property bool atRight: true
    property bool on: true
    // how far the legs run while the plate is out, along the frame it comes
    // out of and down the side frame (0: the corner alone): the frame
    // beside the plate is then the plate's too, and the pointer going along
    // the screen's edge there has not left it
    property real alongReach: 0
    property real sideReach: 0

    // in the top or bottom frame, and in the side frame
    readonly property alias along: alongLeg
    readonly property alias side: sideLeg
    readonly property bool hovered: alongHover.hovered || sideHover.hovered

    readonly property real depth: Math.max(Tokens.s(4), thickness)

    anchors.fill: parent

    Item {
        id: alongLeg

        x: root.atRight ? root.width - width : 0
        y: root.fromTop ? 0 : root.height - height
        // zero-sized when off, so the input mask lets the edge through
        width: root.on ? Math.max(root.thickness + Tokens.s(56), root.alongReach) : 0
        height: root.on ? root.depth : 0

        HoverHandler {
            id: alongHover
        }
    }
    Item {
        id: sideLeg

        x: root.atRight ? root.width - width : 0
        y: root.fromTop ? 0 : root.height - height
        width: root.on ? root.depth : 0
        height: root.on ? Math.max(root.thickness + Tokens.s(12), root.sideReach) : 0

        HoverHandler {
            id: sideHover
        }
    }
}
