// components/CornerTicks.qml
import QtQuick
import qs.config
import qs.services

// Engraved L-ticks in the bottom (and optionally top) corners of a plate,
// as on the SDDM control board.
Item {
    id: root

    property real arm: Tokens.s(8)
    property real weight: 1
    property real inset: Tokens.s(4)
    property color color: Colours.edgeStrong
    property bool atTop: false
    property bool atBottom: true

    anchors.fill: parent

    component Tick: Item {
        id: tick

        property bool onRight
        property bool down

        x: onRight ? root.width - root.inset - root.arm : root.inset
        y: down ? root.height - root.inset - root.arm : root.inset
        width: root.arm
        height: root.arm

        Rectangle {
            y: tick.down ? parent.height - height : 0
            width: parent.width
            height: root.weight
            color: root.color
        }
        Rectangle {
            x: tick.onRight ? parent.width - width : 0
            width: root.weight
            height: parent.height
            color: root.color
        }
    }

    Tick {
        visible: root.atBottom
        down: true
        onRight: false
    }
    Tick {
        visible: root.atBottom
        down: true
        onRight: true
    }
    Tick {
        visible: root.atTop
        down: false
        onRight: false
    }
    Tick {
        visible: root.atTop
        down: false
        onRight: true
    }
}
