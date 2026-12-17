import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A tab. Across the top of a page it is a legend with a bar under the one
// that is open; `vertical`, it is a row down the side with an icon, a bar
// at its left, and `note` (a count) at its right.
T.TabButton {
    id: root

    property bool vertical: false
    property string glyph: ""
    property string note: ""
    property color tone: Colours.coolant

    implicitWidth: vertical ? Tokens.s(180) : face.implicitWidth + Tokens.s(14) * 2
    implicitHeight: vertical ? Tokens.s(30) : Tokens.s(28)
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus

    contentItem: Item {
        Row {
            id: face

            x: root.vertical ? Tokens.s(12) : Math.round((parent.width - width) / 2)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.s(8)

            Icon {
                visible: root.glyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.glyph
                size: 16
                fill: root.checked ? 1 : 0
                color: root.checked ? root.tone : root.hovered ? Colours.text : Colours.label
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: root.text
                label: true
                color: root.checked ? Colours.bright : root.hovered ? Colours.text : Colours.label
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 1.3
                font.weight: root.checked ? Font.Bold : Font.Medium
            }
        }
        Txt {
            visible: root.vertical && root.note !== ""
            anchors.right: parent.right
            anchors.rightMargin: Tokens.s(8)
            anchors.verticalCenter: parent.verticalCenter
            text: root.note
            color: Colours.hazard
            font.pixelSize: Tokens.font.tiny
        }
    }
    background: Rectangle {
        color: root.checked ? Colours.surface0 : root.hovered ? Colours.surfaceContainerLow : "transparent"

        Rectangle {
            visible: root.checked
            x: 0
            y: root.vertical ? 0 : parent.height - height
            width: root.vertical ? Tokens.s(3) : parent.width
            height: root.vertical ? parent.height : 2
            color: root.tone
        }
        FocusRing {
            on: root.visualFocus
            anchors.margins: 2
        }
    }
}
