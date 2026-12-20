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
        width: root.on ? root.thickness + Tokens.s(56) : 0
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
        height: root.on ? root.thickness + Tokens.s(12) : 0

        HoverHandler {
            id: sideHover
        }
    }
}
