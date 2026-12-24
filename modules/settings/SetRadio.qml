// modules/settings/SetRadio.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A radio button: a round lamp, one lit to a group.
T.RadioButton {
    id: root

    property color tone: Colours.hazard

    implicitWidth: indicator.width + Tokens.t(7) + legend.implicitWidth
    implicitHeight: Tokens.t(22)
    onToggled: Sounds.play("tick")
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : 0.45

    indicator: Rectangle {
        width: Tokens.t(16)
        height: Tokens.t(16)
        radius: width / 2
        y: Math.round((root.height - height) / 2)
        color: Colours.crust
        border.width: 1
        border.color: root.visualFocus || root.checked ? root.tone : root.hovered ? Colours.edgeStrong : Colours.edge

        Rectangle {
            anchors.centerIn: parent
            width: Tokens.t(8)
            height: Tokens.t(8)
            radius: width / 2
            visible: root.checked
            color: root.tone
        }
        FocusRing {
            on: root.visualFocus
            radius: width / 2
        }
    }
    contentItem: Txt {
        id: legend

        leftPadding: root.indicator.width + Tokens.t(7)
        text: root.text
        color: root.checked ? Colours.bright : Colours.text
        font.pixelSize: Tokens.font.small
    }
}
