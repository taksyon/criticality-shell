// modules/shutter/TextBoxMark.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The sign on the darkroom's text box key: a dotted square with Aa in it.
Item {
    id: root

    property color color: Colours.text
    readonly property real dot: Math.max(1, Tokens.s(2))
    // dots along a side, corners and all
    readonly property int along: 6

    // (for the rig, to find: three keys share the group)
    objectName: "textBoxMark"
    width: Tokens.s(24)
    height: width

    Repeater {
        model: (root.along - 1) * 4

        Rectangle {
            required property int index
            readonly property int side: Math.floor(index / (root.along - 1))
            readonly property real far: root.width - root.dot
            // how far along its side, clockwise from the top left corner
            readonly property real at: Math.round((index % (root.along - 1)) * far / (root.along - 1))

            x: side === 0 ? at : side === 1 ? far : side === 2 ? far - at : 0
            y: side === 0 ? 0 : side === 1 ? at : side === 2 ? far : far - at
            width: root.dot
            height: root.dot
            color: root.color
        }
    }
    Txt {
        anchors.centerIn: parent
        text: "Aa"
        color: root.color
        font.pixelSize: Math.round(root.width * 0.5)
        font.weight: Font.Bold
    }
}
