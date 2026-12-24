// modules/settings/SetCheck.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A checkbox: a square window, ticked when on.
T.CheckBox {
    id: root

    property color tone: Colours.coolant

    implicitWidth: indicator.width + Tokens.t(8) + legend.implicitWidth
    implicitHeight: Math.max(Tokens.t(22), legend.implicitHeight + Tokens.t(4))
    onToggled: Sounds.play("tick")
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : 0.45

    indicator: Rectangle {
        width: Tokens.t(16)
        height: Tokens.t(16)
        y: Math.round((root.height - height) / 2)
        color: root.down ? Colours.surface0 : Colours.crust
        border.width: 1
        border.color: root.visualFocus || root.checked ? root.tone : root.hovered ? Colours.edgeStrong : Colours.edge

        Icon {
            anchors.centerIn: parent
            visible: root.checked
            text: "check"
            size: Tokens.ti(14)
            color: root.tone
        }
        FocusRing {
            on: root.visualFocus
        }
    }
    contentItem: Txt {
        id: legend

        leftPadding: root.indicator.width + Tokens.t(8)
        text: root.text
        color: root.hovered ? Colours.bright : Colours.text
        font.pixelSize: Tokens.font.small
        wrapMode: Text.Wrap
    }
}
