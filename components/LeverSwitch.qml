import QtQuick
import qs.config
import qs.services

// A console toggle on its own tile: what it controls engraved on the left,
// and a bat-handle lever in a slot on the right that throws up for ON (a
// lamp over the slot lights) and down for OFF. The whole tile is the hit
// area. `busy` dims it while a change is under way.
Item {
    id: root

    property bool checked: false
    property bool busy: false
    property string icon
    property string label
    property string onText: "ON"
    property string offText: "OFF"
    property color colour: Colours.coolant
    // a wide, low tile: the icon beside the legend instead of above it
    property bool inline: false

    signal toggled(bool checked)

    implicitWidth: 170
    // the icon on a line of its own, the legend under it: they never meet
    implicitHeight: inline ? Math.max(60, legend.height + 24) : Math.max(84, glyph.y + glyph.height + 8 + legend.height + 12)
    opacity: enabled ? (busy ? 0.7 : 1) : 0.4

    CutBox {
        anchors.fill: parent
        tl: 8
        br: 8
        color: root.checked ? Colours.lampFill(root.colour) : mouse.containsMouse ? Colours.plateRaised : Colours.plate
        borderColor: root.checked ? Colours.alpha(root.colour, 0.6) : mouse.containsMouse ? Colours.overlay0 : Colours.edgeStrong
    }

    Icon {
        id: glyph

        x: 14
        y: root.inline ? (root.height - height) / 2 : 12
        text: root.icon
        size: 22
        fill: root.checked ? 1 : 0
        color: root.checked ? root.colour : Colours.label
    }
    Column {
        id: legend

        x: root.inline ? glyph.x + glyph.width + 14 : 14
        y: root.inline ? (root.height - height) / 2 : root.height - height - 12
        width: lever.x - x - 10
        spacing: 4

        Txt {
            width: parent.width
            text: root.label
            label: true
            elide: Text.ElideRight
            color: root.checked ? Colours.bright : Colours.text
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            width: parent.width
            text: root.checked ? root.onText : root.offText
            label: true
            elide: Text.ElideRight
            color: root.checked ? root.colour : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    // the lever: a slot, the bat handle thrown up or down, a lamp above
    Item {
        id: lever

        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        width: 16
        height: 52

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 0
            width: 6
            height: 6
            rotation: 45
            color: root.checked ? root.colour : Colours.surface1
            border.color: root.checked ? root.colour : Colours.overlay0
            border.width: 1
        }
        // the slot
        Rectangle {
            id: slot

            anchors.horizontalCenter: parent.horizontalCenter
            y: 12
            width: 8
            height: 40
            radius: 1
            color: Colours.crust
            border.color: Colours.edgeStrong
            border.width: 1
        }
        // the handle, from the pivot at the middle of the slot
        Rectangle {
            id: handle

            anchors.horizontalCenter: parent.horizontalCenter
            y: root.checked ? slot.y - 2 : slot.y + slot.height - height + 2
            width: 14
            height: 13
            radius: 2
            color: root.checked ? Colours.bright : Colours.overlay1
            border.color: Colours.crust
            border.width: 1

            Behavior on y {
                Anim { duration: Tokens.anim.fast }
            }

            // grip lines
            Column {
                anchors.centerIn: parent
                spacing: 2

                Repeater {
                    model: 3

                    Rectangle {
                        width: 8
                        height: 1
                        color: Colours.alpha(Colours.crust, 0.6)
                    }
                }
            }
        }
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled(!root.checked)
    }
}
