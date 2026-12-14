pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Criticality
import qs.config
import qs.services
import qs.components

// POWER SUPPLY: charge on a 7-segment readout, a fuel track, time to
// empty/full, draw, health, and the power-profile selector.
Panel {
    id: root

    readonly property UPowerDevice dev: UPower.displayDevice
    readonly property real level: dev?.percentage ?? 0
    readonly property bool charging: dev?.state === UPowerDeviceState.Charging
    readonly property bool full: dev?.state === UPowerDeviceState.FullyCharged
    readonly property color tone: charging || full ? Colours.coolant : level < 0.15 ? Colours.accent : level < 0.3 ? Colours.hazard : Colours.uranium

    title: "Power Supply"
    tag: UPower.onBattery ? "ISLAND MODE" : "GRID"
    accent: root.tone

    function hm(seconds: real): string {
        if (!seconds || seconds <= 0)
            return "—";
        const h = Math.floor(seconds / 3600);
        const m = Math.round((seconds % 3600) / 60);
        return h > 0 ? `${h} h ${Time.pad(m)} min` : `${m} min`;
    }

    ColumnLayout {
        width: 320
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            Display {
                padX: 10
                padY: 7

                Row {
                    spacing: 4

                    SevenSegment {
                        height: 46
                        width: implicitWidth
                        text: String(Math.round(root.level * 100)).padStart(3, " ")
                        color: Colours.lit(root.tone)
                        glow: 9
                    }
                    Txt {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        text: "%"
                        color: Colours.lit(root.tone)
                        font.pixelSize: Tokens.font.large
                    }
                }
            }
            Item {
                Layout.fillWidth: true
            }
            Column {
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                Txt {
                    anchors.right: parent.right
                    text: root.full ? "FULLY CHARGED" : root.charging ? "CHARGING" : "DISCHARGING"
                    color: root.tone
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.tracking
                }
                Txt {
                    anchors.right: parent.right
                    text: root.charging ? "FULL IN " + root.hm(root.dev?.timeToFull) : root.full ? "" : root.hm(root.dev?.timeToEmpty) + " LEFT"
                    label: true
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }

        RodBar {
            Layout.fillWidth: true
            Layout.preferredHeight: 10
            cells: 24
            value: root.level
            colour: root.tone
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 3
            columnSpacing: 10

            Stat {
                label: "DRAW"
                value: Math.abs(root.dev?.changeRate ?? 0).toFixed(1) + " W"
            }
            Stat {
                label: "ENERGY"
                value: (root.dev?.energy ?? 0).toFixed(1) + " / " + (root.dev?.energyCapacity ?? 0).toFixed(0) + " Wh"
            }
            Stat {
                label: "HEALTH"
                value: root.dev?.healthSupported ? Math.round(root.dev.healthPercentage) + "%" : "—"
            }
        }

        Divider {
            Layout.fillWidth: true
        }

        Txt {
            text: "OPERATING MODE"
            label: true
            font.pixelSize: Tokens.font.tiny
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Mode {
                profile: PowerProfile.PowerSaver
                text: "SAVER"
                icon: "energy_savings_leaf"
                colour: Colours.uranium
            }
            Mode {
                profile: PowerProfile.Balanced
                text: "BALANCED"
                icon: "balance"
                colour: Colours.coolant
            }
            Mode {
                visible: PowerProfiles.hasPerformanceProfile
                profile: PowerProfile.Performance
                text: "BOOST"
                icon: "bolt"
                colour: Colours.hazard
            }
        }
    }

    component Stat: Column {
        property string label
        property string value

        Layout.fillWidth: true
        spacing: 1

        Txt {
            text: parent.label
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny - 1
        }
        Txt {
            text: parent.value
            font.pixelSize: Tokens.font.small
        }
    }

    component Mode: Item {
        id: mode

        property int profile
        property string text
        property string icon
        property color colour
        readonly property bool active: PowerProfiles.profile === profile

        Layout.fillWidth: true
        implicitHeight: 46

        Rectangle {
            anchors.fill: parent
            color: mode.active ? Colours.lampFill(mode.colour) : modeMouse.containsMouse ? Colours.plateRaised : Colours.crust
            border.color: mode.active ? mode.colour : Colours.edgeStrong
            border.width: 1
        }
        Column {
            anchors.centerIn: parent
            spacing: 2

            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                text: mode.icon
                fill: mode.active ? 1 : 0
                color: mode.active ? mode.colour : Colours.label
            }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: mode.text
                label: true
                color: mode.active ? mode.colour : Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
        MouseArea {
            id: modeMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: PowerProfiles.profile = mode.profile
        }
    }
}
