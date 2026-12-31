// components/OrderRow.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services

// A row of a list of things that are shown or left out, in an order: a
// lamp, lit while it is shown, its name, and two arrows that move it a
// place. A click on the row flips it (`picked`). The entries of EDIT BAR
// (modules/popouts/BarEdit.qml) and the tools of EDIT RAIL
// (modules/bay/ServiceBay.qml) are these.
Item {
    id: root

    property string text
    // shown: the lamp is lit, and the arrows are there
    property bool on: false
    // there is a place to go to, towards the start and towards the end
    property bool canUp: false
    property bool canDown: false
    // what the arrows say they do, and their names for the rig
    property string upTip
    property string downTip
    property string upName
    property string downName

    signal picked
    // -1 towards the start, 1 towards the end
    signal shifted(int by)

    implicitHeight: Tokens.s(26)

    Rectangle {
        anchors.fill: parent
        color: pick.containsMouse ? Colours.plateRaised : "transparent"
        border.color: pick.containsMouse ? Colours.edgeStrong : "transparent"
    }
    MouseArea {
        id: pick

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            Sounds.play("tick");
            root.picked();
        }
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Tokens.s(8)
        anchors.rightMargin: Tokens.s(4)
        spacing: Tokens.s(8)

        Rectangle {
            Layout.preferredWidth: Tokens.s(8)
            Layout.preferredHeight: Tokens.s(8)
            color: root.on ? Colours.hazard : Colours.crust
            border.width: 1
            border.color: root.on ? Colours.hazard : Colours.edgeStrong
        }
        Txt {
            Layout.fillWidth: true
            text: root.text
            elide: Text.ElideRight
            color: root.on ? Colours.text : Colours.engraving
        }
        Repeater {
            model: [-1, 1]

            Item {
                id: arrow

                required property int modelData
                readonly property bool can: root.on && (modelData < 0 ? root.canUp : root.canDown)

                objectName: modelData < 0 ? root.upName : root.downName
                visible: root.on
                Layout.preferredWidth: Tokens.s(22)
                Layout.fillHeight: true

                Icon {
                    anchors.centerIn: parent
                    text: arrow.modelData < 0 ? "keyboard_arrow_up" : "keyboard_arrow_down"
                    size: 18
                    color: !arrow.can ? Colours.edgeStrong : step.containsMouse ? Colours.bright : Colours.label
                }
                MouseArea {
                    id: step

                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: arrow.can
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play("tick");
                        root.shifted(arrow.modelData);
                    }
                }
                SetTip {
                    want: step.containsMouse && !step.pressed
                    text: arrow.modelData < 0 ? root.upTip : root.downTip
                }
            }
        }
    }
}
