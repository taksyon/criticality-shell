// modules/idle/Vigilance.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services
import qs.components

// The vigilance device (services/Idle.qml): nobody has touched the console
// for a while, so a plate comes down on every screen and counts to the lock.
// Any key, touch or move of the pointer acknowledges it (the compositor's
// idle state clears, and the plate goes); so does its key. It takes no
// keyboard: a key pressed for it still reaches the window you were in.
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: win

        required property ShellScreen modelData

        screen: modelData
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "criticality-vigilance"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        // how much of the warning is gone, 0..1
        readonly property real spent: Idle.warning > 0 ? 1 - Idle.left / Math.max(1, Idle.warning) : 1

        // the room darkens as the count runs down
        Rectangle {
            anchors.fill: parent
            color: Colours.alpha(Colours.crust, 0.25 + 0.45 * win.spent)

            Behavior on color {
                ColorAnimation {
                    duration: 900
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            onPressed: {
                Sounds.play("ack");
                Idle.acknowledge();
            }
        }

        Item {
            id: plate

            anchors.centerIn: parent
            width: Tokens.s(460)
            height: column.implicitHeight + Tokens.s(26) * 2

            PowerOn {
                running: true
                target: plate
            }

            CutBox {
                anchors.fill: parent
                tl: Tokens.s(16)
                br: Tokens.s(16)
                color: Colours.plate
                borderColor: Colours.hazard
            }
            HazardStripes {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Tokens.s(2)
                height: Tokens.s(8)
            }

            Column {
                id: column

                anchors.centerIn: parent
                width: parent.width - Tokens.s(32) * 2
                spacing: Tokens.s(10)

                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "VIGILANCE"
                    color: Colours.hazard
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "NO OPERATOR INPUT · CONTAINMENT SEALS IN"
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: String(Idle.left).padStart(2, "0")
                    color: Idle.left <= 5 ? Colours.accent : Colours.bright
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.px(64)
                    font.weight: Font.Bold
                }
                // the count, as a rod running out
                Rectangle {
                    width: parent.width
                    height: Tokens.s(6)
                    color: Colours.crust
                    border.color: Colours.edgeStrong
                    border.width: 1

                    Rectangle {
                        x: 1
                        y: 1
                        height: parent.height - 2
                        width: Math.max(0, (parent.width - 2) * (1 - win.spent))
                        color: Idle.left <= 5 ? Colours.accent : Colours.hazard

                        Behavior on width {
                            NumberAnimation {
                                duration: 240
                            }
                        }
                    }
                }
                Key {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Tokens.s(220)
                    height: Tokens.s(34)
                    text: "ACKNOWLEDGE"
                    lamp: Colours.coolant
                    onClicked: Idle.acknowledge()
                }
                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "ANY KEY OR MOVEMENT ACKNOWLEDGES"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }
    }
}
