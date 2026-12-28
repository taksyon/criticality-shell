// modules/shutter/PixelEraserMark.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The sign on the darkroom's pixel eraser key: the object eraser's, with
// pixels coming off beside it.
Item {
    id: root

    property color color: Colours.text
    property real fill: 0
    readonly property int dot: Math.max(2, Tokens.s(3))

    // (for the rig, to find: two keys share the group)
    objectName: "pixelEraserMark"
    width: Tokens.s(26)
    height: Tokens.s(20)

    Icon {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: "ink_eraser"
        size: 20
        fill: root.fill
        color: root.color
    }
    // a chequer of them, two across
    Repeater {
        model: 4

        Rectangle {
            required property int index

            x: root.width - root.dot * (index % 2 ? 1 : 2)
            y: Math.round(root.height * 0.2) + index * root.dot
            width: root.dot
            height: root.dot
            color: root.color
        }
    }
}
