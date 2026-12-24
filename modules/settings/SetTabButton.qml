// modules/settings/SetTabButton.qml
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

    implicitWidth: vertical ? Tokens.t(180) : face.implicitWidth + Tokens.t(14) * 2
    implicitHeight: vertical ? Tokens.t(30) : Tokens.t(28)
    onClicked: Sounds.play("tab")
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus

    contentItem: Item {
        Row {
            id: face

            x: root.vertical ? Tokens.t(12) : Math.round((parent.width - width) / 2)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(8)

            Icon {
                id: glyphIcon

                visible: root.glyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.glyph
                size: Tokens.ti(16)
                fill: root.checked ? 1 : 0
                color: root.checked ? root.tone : root.hovered ? Colours.text : Colours.label
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                // down the side, it stops short of the note
                width: root.vertical ? Math.min(implicitWidth, Math.max(0, root.width - face.x - (glyphIcon.visible ? glyphIcon.width + face.spacing : 0) - (noteText.visible ? noteText.width + Tokens.t(8) * 2 : Tokens.t(8)))) : implicitWidth
                elide: Text.ElideRight
                text: root.text
                label: true
                color: root.checked ? Colours.bright : root.hovered ? Colours.text : Colours.label
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 1.3
                font.weight: root.checked ? Font.Bold : Font.Medium
            }
        }
        Txt {
            id: noteText

            visible: root.vertical && root.note !== ""
            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(8)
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
            width: root.vertical ? Tokens.t(3) : parent.width
            height: root.vertical ? parent.height : 2
            color: root.tone
        }
        FocusRing {
            on: root.visualFocus
            anchors.margins: 2
        }
    }
}
