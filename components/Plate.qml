import QtQuick
import qs.config
import qs.services

// A dark instrument plate with a 1px edge and two corners cut. `accent`
// draws the coloured tab strip across the top, the way the control-board
// panels mark their role.
Item {
    id: root

    property color color: Colours.plate
    property color accent: "transparent"
    property real accentSize: 2
    // kept for callers; the cut corners replace the old corner ticks
    property bool ticks: false
    property real cut: Tokens.s(5)

    CutBox {
        anchors.fill: parent
        tr: root.cut
        bl: root.cut
        metal: "scored"
        color: root.color
        borderColor: Colours.edge
    }

    Rectangle {
        visible: root.accent.a > 0
        x: 1
        y: 1
        width: parent.width - root.cut - 2
        height: root.accentSize
        color: root.accent
    }
}
