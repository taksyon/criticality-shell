// modules/settings/SetGroup.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A group box: a frame round related controls, its name engraved in a gap
// in the top edge. The frame is lit while the pointer is in it.
T.GroupBox {
    id: root

    property color tone: Colours.label
    // (a property: among the children it would be the content's, and know
    // nothing of the name and the margins)
    readonly property HoverHandler over: HoverHandler {
        parent: root
    }

    implicitWidth: Math.max(implicitBackgroundWidth, implicitContentWidth + leftPadding + rightPadding)
    implicitHeight: implicitContentHeight + topPadding + bottomPadding
    padding: Tokens.t(14)
    topPadding: Tokens.t(22)
    bottomPadding: Tokens.t(12)

    label: Item {
        x: Tokens.t(12)
        width: name.implicitWidth + Tokens.t(12)
        height: name.implicitHeight

        // (as deep as the light inside the frame's line)
        Rectangle {
            y: Math.round(parent.height / 2) - 1
            width: parent.width
            height: Tokens.t(3) + 3
            color: Colours.plate
        }
        Txt {
            id: name

            x: Tokens.t(6)
            text: root.title
            label: true
            color: root.tone
            font.pixelSize: Tokens.font.tiny
            font.weight: Font.Bold
        }
    }
    background: Rectangle {
        y: Math.round(root.label.height / 2)
        width: root.width
        height: root.height - y
        color: "transparent"
        border.width: 1
        border.color: Colours.edge

        FocusEdge {
            objectName: "groupEdge"
            on: root.over.hovered
        }
    }
}
