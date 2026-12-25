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
// the percentage under it. `inline` (a bar along the top or bottom of the
// screen, only a lamp tall) puts the percentage beside the rod instead,
// and the rod is as long as it needs, not as wide as the bar.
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
    // lying down, with the percentage beside it; `across` is the height
    // it has
    property bool inline: false
    property real across: Tokens.s(24)

    signal clicked()

    // the sweep up the rod while charging, on the shared ambient tick
    readonly property real chargeSweep: charging && Pulse.running ? (Pulse.time % 1.8) / 1.8 : 0
    property bool flash: true
    // keeps the shared tick going while the sweep shows
    readonly property bool onPulse: charging && visible
    property bool pulseCounted: false
    function countPulse(): void {
        if (pulseCounted === onPulse)
            return;
        pulseCounted = onPulse;
        Pulse.users += onPulse ? 1 : -1;
    }
    onOnPulseChanged: countPulse()
    Component.onCompleted: countPulse()
    Component.onDestruction: if (pulseCounted)
        Pulse.users--

    // standing in a side bar (lying down on a wide one, as wide as the two
    // columns of lamps over it): the bar's width, not its height along an
    // edge (`horizontal` here is the rod lying down, not the bar)
    implicitWidth: inline ? lift.implicitWidth : Tokens.bar.innerOf(false) - Tokens.s(3) * 2
    implicitHeight: inline ? across : horizontal ? lift.implicitHeight : Tokens.s(52)

    // while it flashes or the charge sweeps, a small window of its own
    // draws it, so that redraws those few pixels and not the screen
    Lift {
        id: lift

        anchors.fill: parent
        active: root.low || (root.charging && Pulse.running)
        face: Component {
            Item {
                implicitWidth: root.inline ? Tokens.s(5) + housing.width + 3 + Tokens.s(5) + percent.implicitWidth + Tokens.s(5) : 0
                implicitHeight: root.inline ? root.across : Tokens.s(5) + housing.height + Tokens.s(3) + percent.implicitHeight + Tokens.s(4)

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
                    x: root.horizontal || root.inline ? Tokens.s(5) : (parent.width - width) / 2
                    y: root.inline ? (parent.height - height) / 2 : Tokens.s(5)
                    width: root.inline ? Tokens.s(40) : root.horizontal ? parent.width - Tokens.s(5) * 2 - 3 : Tokens.s(14)
                    height: root.inline ? Math.min(Tokens.s(14), root.across - Tokens.s(6)) : root.horizontal ? Tokens.s(16) : Tokens.s(30)
                    color: Colours.crust
                    border.color: Colours.edgeStrong
                    border.width: 1

                    // terminal cap
                    Rectangle {
                        x: root.horizontal || root.inline ? parent.width : (parent.width - width) / 2
                        y: root.horizontal || root.inline ? (parent.height - height) / 2 : -height
                        width: root.horizontal || root.inline ? 2 : Tokens.s(6)
                        height: root.horizontal || root.inline ? Tokens.s(6) : 2
                        color: Colours.edgeStrong
                    }

                    RodBar {
                        anchors.fill: parent
                        anchors.margins: 2
                        vertical: !root.horizontal && !root.inline
                        cells: root.horizontal || root.inline ? 8 : 6
                        gap: 1
                        // while charging, a sweep of light climbs the rod
                        value: root.charging ? Math.max(root.level, root.chargeSweep) : root.level
                        colour: root.tone
                        // the sweep steps on the ambient tick: no fade per step
                        animate: !root.charging
                        offColour: Colours.surface0
                    }
                }

                // under the rod, or (inline) beside it
                FitTxt {
                    id: percent

                    x: root.inline ? housing.x + housing.width + 3 + Tokens.s(5) : (parent.width - width) / 2
                    y: root.inline ? (parent.height - height) / 2 : housing.y + housing.height + Tokens.s(3)
                    text: Math.round(root.level * 100)
                    color: root.tone
                    room: root.inline ? Tokens.s(60) : root.width - 2 * 2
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
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
