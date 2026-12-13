import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services

// A control-board panel for popouts: header strip with a coloured tab, a
// wide-tracked title, a dim tag on the right, engraved corner ticks, and a
// body that takes the children. Sizes itself to its content.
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

    Rectangle {
        anchors.fill: parent
        color: Colours.plate
        border.color: Colours.edge
        border.width: 1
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
            anchors.rightMargin: 14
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

    CornerTicks {
        arm: 8
        inset: 5
    }
}
