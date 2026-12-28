// modules/hardware/PortRow.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// One port as a line of a list: its kind, its name, what is in it, and
// whatever keys it is given at the right.
Item {
    id: root

    property string icon: "help"
    property string title: ""
    property string doing: ""
    property string note: ""
    property bool live: false
    default property alias keys: right.data

    height: Math.max(words.height, right.height) + Tokens.t(12)

    CutBox {
        anchors.fill: parent
        tr: Tokens.t(6)
        color: Colours.plate
        borderColor: root.live ? Colours.coolant : Colours.edge
    }
    Icon {
        id: glyph

        x: Tokens.t(10)
        anchors.verticalCenter: parent.verticalCenter
        text: root.icon
        size: Tokens.ti(17)
        fill: root.live ? 1 : 0
        color: root.live ? Colours.coolant : Colours.label
    }
    Column {
        id: words

        anchors.left: glyph.right
        anchors.leftMargin: Tokens.t(10)
        anchors.right: right.left
        anchors.rightMargin: Tokens.t(10)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.t(2)

        Txt {
            width: parent.width
            text: root.title + (root.doing ? "  ·  " + root.doing : "")
            elide: Text.ElideRight
            color: root.live ? Colours.bright : Colours.text
            font.pixelSize: Tokens.font.small
            font.weight: root.live ? Font.Bold : Font.Normal
        }
        Txt {
            width: parent.width
            visible: root.note !== ""
            text: root.note
            wrapMode: Text.Wrap
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
    }
    Row {
        id: right

        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(8)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.t(6)
    }
}
