// modules/bar/BatteryRod.qml
import QtQuick
import Quickshell.Services.UPower
import qs.config
import qs.services
import qs.components

// The battery as a fuel rod: a column of cells that empties top-down, with
// the percentage under it. Green when healthy, amber below 30%, red below
// 15%; teal and rising while charging. `horizontal` (a wide bar) lays it
// on its side: the cells fill left to right, the terminal to the right,
// the percentage under it.
Item {
    id: root

    readonly property UPowerDevice dev: UPower.displayDevice
    readonly property real level: dev?.percentage ?? 0
    readonly property bool charging: dev?.state === UPowerDeviceState.Charging || dev?.state === UPowerDeviceState.PendingCharge
    readonly property bool full: dev?.state === UPowerDeviceState.FullyCharged
    readonly property bool low: !charging && !full && level < 0.15
    readonly property color tone: charging || full ? Colours.coolant : low ? Colours.accent : level < 0.3 ? Colours.hazard : Colours.uranium
    readonly property bool hovered: mouse.containsMouse
    property bool horizontal: false

    signal clicked()

    // the sweep up the rod while charging, on the shared ambient tick
    readonly property real chargeSweep: charging && Pulse.running ? (Pulse.time % 1.8) / 1.8 : 0
    property bool flash: true

    implicitWidth: Tokens.bar.inner - Tokens.s(3) * 2
    implicitHeight: horizontal ? lift.implicitHeight : Tokens.s(52)

    // while it flashes or the charge sweeps, a small window of its own
    // draws it, so that redraws those few pixels and not the screen
    Lift {
        id: lift

        anchors.fill: parent
        active: root.low || (root.charging && Pulse.running)
        face: Component {
            Item {
                implicitHeight: Tokens.s(5) + housing.height + Tokens.s(3) + percent.implicitHeight + Tokens.s(4)

                Rectangle {
                    anchors.fill: parent
                    color: root.low && root.flash ? Colours.lampFill(Colours.accent) : root.hovered ? Colours.plateRaised : "transparent"
                    border.color: root.low && root.flash ? Colours.accent : root.hovered ? Colours.edgeStrong : "transparent"
                    border.width: 1
                }

                // the rod: 6 cells in a slim housing
                Rectangle {
                    id: housing

                    // lying down it leaves room on the right for its terminal
                    x: root.horizontal ? Tokens.s(5) : (parent.width - width) / 2
                    y: Tokens.s(5)
                    width: root.horizontal ? parent.width - Tokens.s(5) * 2 - 3 : Tokens.s(14)
                    height: root.horizontal ? Tokens.s(16) : Tokens.s(30)
                    color: Colours.crust
                    border.color: Colours.edgeStrong
                    border.width: 1

                    // terminal cap
                    Rectangle {
                        x: root.horizontal ? parent.width : (parent.width - width) / 2
                        y: root.horizontal ? (parent.height - height) / 2 : -height
                        width: root.horizontal ? 2 : Tokens.s(6)
                        height: root.horizontal ? Tokens.s(6) : 2
                        color: Colours.edgeStrong
                    }

                    RodBar {
                        anchors.fill: parent
                        anchors.margins: 2
                        vertical: !root.horizontal
                        cells: root.horizontal ? 8 : 6
                        gap: 1
                        // while charging, a sweep of light climbs the rod
                        value: root.charging ? Math.max(root.level, root.chargeSweep) : root.level
                        colour: root.tone
                        // the sweep steps on the ambient tick: no fade per step
                        animate: !root.charging
                        offColour: Colours.surface0
                    }
                }

                FitTxt {
                    id: percent

                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: housing.bottom
                    anchors.topMargin: Tokens.s(3)
                    text: Math.round(root.level * 100)
                    color: root.tone
                    room: root.width - 2 * 2
                    size: Tokens.font.tiny + 1
                    weight: Font.Bold
                }
            }
        }
    }

    Timer {
        running: root.low
        repeat: true
        interval: 520
        onTriggered: root.flash = !root.flash
        onRunningChanged: root.flash = true
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.clicked()
    }
}
