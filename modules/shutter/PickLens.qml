// modules/shutter/PickLens.qml
import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components

// The darkroom's colour picker's lens, round the pointer: the pixels there
// magnified, the one a click takes boxed in the middle, its colour as the
// lens's rim and in figures at its foot.
Item {
    id: root

    property alias desk: glass.desk
    readonly property color colour: glass.colour
    // how large a pixel of the shot is in it
    readonly property int cell: Tokens.s(8)
    readonly property int rim: Tokens.s(6)

    // (for the rig, to find)
    objectName: "pickLens"
    width: Tokens.s(132)
    height: width

    // the rim: the colour, between two dark lines so that it is an edge on
    // a shot of the same colour
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: root.colour
        border.width: 1
        border.color: "black"
    }
    Rectangle {
        anchors.fill: glass
        anchors.margins: -1
        radius: width / 2
        color: "black"
    }
    RetouchLens {
        id: glass

        // an odd number of cells and their halves either side: the middle
        // one is whole pixels of the screen from the edges
        anchors.fill: parent
        anchors.margins: root.rim
        cell: root.cell
    }
    // the pixel under the pointer: light inside dark, to show on any
    Rectangle {
        anchors.centerIn: parent
        width: root.cell + 4
        height: width
        color: "transparent"
        border.width: 1
        border.color: "black"

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            color: "transparent"
            border.width: 1
            border.color: "white"
        }
    }
    CutBox {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        width: reading.implicitWidth + Tokens.s(16)
        height: Math.max(Tokens.s(20), reading.implicitHeight + Tokens.s(4))
        tl: Tokens.s(5)
        br: Tokens.s(5)
        color: Colours.crust
        borderColor: Colours.edgeStrong

        Txt {
            id: reading

            objectName: "pickReading"
            anchors.centerIn: parent
            text: root.colour.toString().toUpperCase()
            color: Colours.bright
            font.pixelSize: Tokens.font.tiny
        }
    }
}
