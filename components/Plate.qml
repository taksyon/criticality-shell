import QtQuick
import qs.services

// A dark instrument plate with a 1px edge. `accent` draws the coloured tab
// strip across the top, the way the control-board panels mark their role.
Rectangle {
    id: root

    property color accent: "transparent"
    property real accentSize: 2
    property bool ticks: false

    color: Colours.plate
    border.color: Colours.edge
    border.width: 1

    Rectangle {
        visible: root.accent.a > 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.accentSize
        color: root.accent
    }

    CornerTicks {
        visible: root.ticks
        arm: 5
        inset: 3
    }
}
