// modules/lock/Console.qml
import QtQuick
import QtQuick.Layouts
import Criticality
import qs.config
import qs.services
import qs.components

// OPERATOR CONSOLE: the shift clock, who's on shift, the passkey field and
// an annunciator row, as on the greeter.
Panel {
    id: root

    required property Auth auth
    property bool focused: true

    title: "Operator Console"
    tag: auth.phase === "granted" ? "ACCESS GRANTED" : "CONTAINMENT SEALED"
    accent: auth.fault ? Colours.accent : auth.phase === "granted" ? Colours.uranium : Colours.hazard
    padding: Tokens.s(22)

    // (the lamp changes with a key, and a key says somebody is here: not
    // read while the lock is left alone)
    LockKeys {
        id: locks

        running: ShellState.lockAttended && !Idle.screensOff
    }

    // an annunciator window: dark until its condition holds
    component Tile: Rectangle {
        id: tile

        property string text
        property color lamp: Colours.coolant
        property bool lit: false
        property bool alarm: false
        readonly property bool showLit: lit && (!alarm || (Pulse.resting && Pulse.running ? Pulse.beat % 2 === 0 : blink.phase))

        Layout.fillWidth: true
        implicitHeight: Tokens.s(46)
        color: showLit ? Colours.lampFill(lamp) : "transparent"
        border.color: showLit ? lamp : Colours.edge
        border.width: 1

        Txt {
            anchors.fill: parent
            anchors.margins: Tokens.s(4)
            text: tile.text
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            color: tile.showLit ? Qt.lighter(tile.lamp, 1.2) : Colours.engraving
            font.pixelSize: Tokens.font.tiny
            font.weight: Font.Bold
            font.letterSpacing: 1.4
        }

        Timer {
            id: blink

            property bool phase: true

            // (left alone it flashes by the second, with the rest)
            running: tile.lit && tile.alarm && !Idle.unattended
            interval: 520
            repeat: true
            onRunningChanged: phase = true
            onTriggered: phase = !phase
        }
    }

    ColumnLayout {
        width: Tokens.s(520)
        spacing: Tokens.s(16)

        SecondsReader {
            on: root.visible
        }

        // shift clock
        Display {
            Layout.alignment: Qt.AlignHCenter
            padX: Tokens.s(18)
            padY: Tokens.s(12)
            cut: Tokens.s(6)

            Row {
                spacing: Tokens.s(12)

                SevenSegment {
                    height: Tokens.s(78)
                    width: implicitWidth
                    text: Time.hours + ":" + Time.minutes
                    color: Colours.displayAccent
                    glow: Tokens.s(14)
                }
                SevenSegment {
                    anchors.bottom: parent.bottom
                    height: Tokens.s(36)
                    width: implicitWidth
                    text: Time.seconds
                    color: Colours.displayHazard
                    glow: Tokens.s(8)
                }
                Txt {
                    visible: !Time.twentyFour
                    anchors.top: parent.top
                    text: Time.amPm
                    label: true
                    color: Colours.displayHazard
                }
            }
        }
        Txt {
            Layout.alignment: Qt.AlignHCenter
            text: Time.format("ddd  dd  MMM  yyyy")
            label: true
            font.pixelSize: Tokens.font.body
            font.letterSpacing: 6
        }

        Divider {
            Layout.fillWidth: true
        }

        OperatorBadge {
            Layout.fillWidth: true
        }

        Passkey {
            Layout.fillWidth: true
            auth: root.auth
            focused: root.focused
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: Tokens.s(8)
            rowSpacing: Tokens.s(8)

            Tile {
                text: "AUTH IN\nPROGRESS"
                // from the first key until PAM answers, not just the check
                lit: root.auth.buffer.length > 0 || root.auth.phase === "checking" || root.auth.phase === "prompt"
            }
            Tile {
                text: root.auth.phase === "lockout" ? "OPERATOR\nLOCKED OUT" : root.auth.phase === "error" ? "AUTH\nSYSTEM FAULT" : root.auth.faults > 1 ? "PASSKEY FAULT\n× " + root.auth.faults : "PASSKEY\nFAULT"
                lamp: Colours.accent
                lit: root.auth.fault
                alarm: true
            }
            Tile {
                text: "CAPS LOCK\nON"
                lamp: Colours.hazard
                lit: locks.capsLock
            }
            Tile {
                text: "KBD LAYOUT\n" + (Hypr.kbLayout || "—")
                lit: Hypr.kbLayout.length > 0
            }
        }

        // what PAM had to say (a lockout notice, a second prompt)
        Txt {
            Layout.fillWidth: true
            visible: root.auth.message.length > 0
            text: root.auth.message
            wrapMode: Text.WordWrap
            color: Colours.hazard
            font.pixelSize: Tokens.font.small
            font.letterSpacing: 1.4
        }

        // the fingerprint reader or the camera, when they're off
        Txt {
            Layout.fillWidth: true
            visible: root.auth.biometricNotice.length > 0
            text: root.auth.biometricNotice
            wrapMode: Text.WordWrap
            color: Colours.hazard
            font.pixelSize: Tokens.font.small
            font.letterSpacing: 1.4
        }

        Txt {
            Layout.alignment: Qt.AlignHCenter
            text: "ENTER  UNSEAL   ·   ESC  CLEAR"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }
}
