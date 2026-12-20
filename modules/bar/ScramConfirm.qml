// modules/bar/ScramConfirm.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services
import qs.components

// The last word before a SCRAM from the bar's guarded button: a small
// confirm plate over a dimmed screen. YES trips the plant (Session.scram);
// NO, Escape or a click off the plate stands down. Only made while asked
// (Scram's `confirming`), so it costs nothing the rest of the time.
PanelWindow {
    id: root

    signal answered(bool yes)

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }
    WlrLayershell.namespace: "criticality-scram-confirm"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.crust, 0.55)

        MouseArea {
            anchors.fill: parent
            onClicked: root.answered(false)
        }
    }

    Item {
        id: plate

        anchors.centerIn: parent
        width: Math.max(Tokens.s(320), body.implicitWidth + Tokens.s(22) * 2)
        height: body.implicitHeight + Tokens.s(22) * 2
        focus: true

        Keys.onEscapePressed: root.answered(false)
        Keys.onReturnPressed: root.answered(true)
        Keys.onEnterPressed: root.answered(true)

        // swallow clicks so they don't reach the dim behind
        MouseArea {
            anchors.fill: parent
        }

        HazardStripes {
            anchors.fill: parent
            frameWidth: Tokens.s(8)
            stripe: Tokens.s(6)
            colour: Colours.hazard
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: Tokens.s(8)
            color: Colours.plate
            border.color: Colours.edgeStrong
            border.width: 1
        }

        Column {
            id: body

            anchors.centerIn: parent
            spacing: Tokens.s(10)

            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "REACTOR TRIP"
                label: true
                color: Colours.accent
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.tracking * 2
            }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Are you sure? The machine will shut down."
                color: Colours.bright
                font.pixelSize: Tokens.font.body
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Tokens.s(14)

                Key {
                    width: Tokens.s(96)
                    text: "YES"
                    led: true
                    lit: true
                    lamp: Colours.accent
                    onClicked: root.answered(true)
                }
                Key {
                    width: Tokens.s(96)
                    text: "NO"
                    onClicked: root.answered(false)
                }
            }
        }
    }
}
