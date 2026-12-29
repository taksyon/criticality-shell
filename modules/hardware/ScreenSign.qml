// modules/hardware/ScreenSign.qml
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services
import qs.components

// A sign at the top of one screen, "this is DP-2", while a desktop's
// calibration asks which port that screen's cable is in: two screens of one
// model have the same name. Clicks go through it.
PanelWindow {
    id: root

    required property string connector

    anchors.top: true
    margins.top: Tokens.t(40)
    implicitWidth: words.width + Tokens.t(60)
    implicitHeight: words.height + Tokens.t(28)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region {}
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "criticality-screen-sign"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    CutBox {
        anchors.fill: parent
        cut: Tokens.t(10)
        color: Colours.plate
        borderColor: Colours.ion
        borderWidth: 2
    }
    Column {
        id: words

        anchors.centerIn: parent
        spacing: Tokens.t(2)

        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.connector
            color: Colours.bright
            font.pixelSize: Tokens.font.huge
            font.weight: Font.Bold
        }
        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "The screen being asked about"
            color: Colours.text
            font.pixelSize: Tokens.font.small
        }
    }
}
