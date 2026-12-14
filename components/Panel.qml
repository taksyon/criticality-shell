import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services

// A control-board panel: a cut-corner plate (square at the top left, where
// the coloured tab sits), a wide-tracked title, a dim tag on the right, a
// pair of bolts, and a body that takes the children. Sizes itself to its
// content.
Item {
    id: root

    property string title
    property string tag
    property color accent: Colours.accent
    property int padding: 14
    default property alias content: body.data
    readonly property int headerHeight: 34

    implicitWidth: Math.max(body.childrenRect.width + padding * 2, header.implicitWidth)
    implicitHeight: headerHeight + body.childrenRect.height + padding * 2

    // the top-right cut, and the header clears it
    readonly property real cut: 14

    CutBox {
        anchors.fill: parent
        tr: root.cut
        bl: 8
        color: Colours.plate
        borderColor: Colours.edge
    }

    Item {
        id: header

        width: parent.width
        height: root.headerHeight
        implicitWidth: titleText.implicitWidth + tagText.implicitWidth + 64

        Rectangle {
            width: 3
            height: parent.height
            color: root.accent
        }
        Txt {
            id: titleText

            x: 16
            anchors.verticalCenter: parent.verticalCenter
            text: root.title
            color: Colours.text
            font.pixelSize: Tokens.font.body
            font.letterSpacing: Tokens.font.trackingWide
            font.capitalization: Font.AllUppercase
        }
        Txt {
            id: tagText

            anchors.right: parent.right
            anchors.rightMargin: root.cut + 6
            anchors.verticalCenter: parent.verticalCenter
            text: root.tag
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.edge
        }
    }

    Item {
        id: body

        x: root.padding
        y: root.headerHeight + root.padding
        width: root.width - root.padding * 2
        height: childrenRect.height
    }

    // two bolts in the bottom-right corner
    Repeater {
        model: 2

        Rectangle {
            required property int index

            x: root.width - 9 - index * 9
            y: root.height - 9
            width: 4
            height: 4
            rotation: 45
            color: Colours.surface1
            border.color: Colours.overlay0
            border.width: 0.6
        }
    }
}
