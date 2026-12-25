// components/KeySwitch.qml
import QtQuick
import qs.config
import qs.services

// A two-position panel switch: a lit window when on, dark when off.
Item {
    id: root

    property bool checked
    property string onText: "ON"
    property string offText: "OFF"
    property color colour: Colours.coolant

    signal toggled(bool checked)

    implicitWidth: Tokens.s(64)
    implicitHeight: Tokens.s(24)

    Rectangle {
        anchors.fill: parent
        color: root.checked ? Colours.lampFill(root.colour) : Colours.crust
        border.color: root.checked ? root.colour : mouse.containsMouse ? Colours.overlay0 : Colours.edgeStrong
        border.width: 1

        Behavior on color {
            CAnim {
                duration: Tokens.anim.fast
            }
        }
    }
    // the "pip" that moves to the active side
    Rectangle {
        width: Tokens.s(3)
        height: parent.height - Tokens.s(4) * 2
        y: Tokens.s(4)
        x: root.checked ? parent.width - width - Tokens.s(4) : Tokens.s(4)
        color: root.checked ? root.colour : Colours.overlay0

        Behavior on x {
            Anim {
                duration: Tokens.anim.fast
            }
        }
    }
    Txt {
        anchors.centerIn: parent
        text: root.checked ? root.onText : root.offText
        color: root.checked ? Qt.lighter(root.colour, 1.2) : Colours.engraving
        font.pixelSize: Tokens.font.tiny
        font.weight: Font.Bold
        font.letterSpacing: Tokens.font.tracking
    }
    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            Sounds.play(root.checked ? "lever-off" : "lever-on", 0.6);
            root.toggled(!root.checked);
        }
    }
}
