// modules/assistant/DeskHead.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// A heading in a column of the assistant's desk (SideColumn, WorkColumn):
// engraved words, a hairline to the far end, and a word there if it has one.
Item {
    id: head

    property string text
    property string more

    implicitHeight: words.implicitHeight + Tokens.s(8)

    Txt {
        id: words

        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, parent.width - (tail.visible ? tail.width + Tokens.s(16) : 0))
        elide: Text.ElideRight
        text: head.text
        label: true
        color: Colours.label
        font.pixelSize: Tokens.font.tiny
    }
    Rectangle {
        anchors.left: words.right
        anchors.leftMargin: Tokens.s(8)
        anchors.right: tail.visible ? tail.left : parent.right
        anchors.rightMargin: tail.visible ? Tokens.s(8) : 0
        anchors.verticalCenter: parent.verticalCenter
        visible: width > 0
        height: 1
        color: Colours.edge
    }
    Txt {
        id: tail

        visible: text !== ""
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: head.more
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
}
