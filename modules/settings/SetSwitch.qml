import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A toggle switch: a slide in a slot, with a lamp that is lit while on.
T.Switch {
    id: root

    property color tone: Colours.uranium

    implicitWidth: indicator.width + (text ? Tokens.s(8) + legend.implicitWidth : 0)
    implicitHeight: Tokens.s(22)
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : 0.45

    indicator: Rectangle {
        width: Tokens.s(44)
        height: Tokens.s(20)
        y: Math.round((root.height - height) / 2)
        color: Colours.crust
        border.width: 1
        border.color: root.visualFocus ? Colours.coolant : root.hovered ? Colours.edgeStrong : Colours.edge

        Txt {
            x: root.checked ? Tokens.s(6) : parent.width - width - Tokens.s(5)
            anchors.verticalCenter: parent.verticalCenter
            text: root.checked ? "ON" : "OFF"
            color: root.checked ? root.tone : Colours.engraving
            font.pixelSize: Tokens.font.tiny - 2
            font.weight: Font.Bold
        }
        Rectangle {
            x: Math.round(2 + root.visualPosition * (parent.width - width - 4))
            y: 2
            width: Tokens.s(18)
            height: parent.height - 4
            color: root.down ? Colours.surface2 : Colours.surface1
            border.width: 1
            border.color: Colours.edgeStrong

            Behavior on x {
                enabled: !root.down
                Anim {
                    duration: Tokens.anim.fast
                }
            }

            Rectangle {
                anchors.centerIn: parent
                width: 2
                height: parent.height - Tokens.s(6)
                color: root.checked ? root.tone : Colours.engraving
            }
        }
        FocusRing {
            on: root.visualFocus
        }
    }
    contentItem: Txt {
        id: legend

        leftPadding: root.indicator.width + Tokens.s(8)
        text: root.text
        font.pixelSize: Tokens.font.small
    }
}
