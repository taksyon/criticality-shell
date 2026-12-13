import QtQuick
import Quickshell.Services.UPower
import qs.config
import qs.services
import qs.components

// The battery as a fuel rod: a column of cells that empties top-down, with
// the percentage under it. Green when healthy, amber below 30%, red below
// 15%; teal and rising while charging.
Item {
    id: root

    readonly property UPowerDevice dev: UPower.displayDevice
    readonly property real level: dev?.percentage ?? 0
    readonly property bool charging: dev?.state === UPowerDeviceState.Charging || dev?.state === UPowerDeviceState.PendingCharge
    readonly property bool full: dev?.state === UPowerDeviceState.FullyCharged
    readonly property bool low: !charging && !full && level < 0.15
    readonly property color tone: charging || full ? Colours.coolant : low ? Colours.accent : level < 0.3 ? Colours.hazard : Colours.uranium
    readonly property bool hovered: mouse.containsMouse

    property real chargeSweep: 0
    property bool flash: true

    implicitWidth: Tokens.bar.inner - 6
    implicitHeight: 52

    Rectangle {
        anchors.fill: parent
        color: root.low && root.flash ? Colours.lampFill(Colours.accent) : root.hovered ? Colours.plateRaised : "transparent"
        border.color: root.low && root.flash ? Colours.accent : root.hovered ? Colours.edgeStrong : "transparent"
        border.width: 1
    }

    // the rod: 6 cells in a slim housing
    Rectangle {
        id: housing

        anchors.horizontalCenter: parent.horizontalCenter
        y: 5
        width: 14
        height: 30
        color: Colours.crust
        border.color: Colours.edgeStrong
        border.width: 1

        // terminal cap
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top
            width: 6
            height: 2
            color: Colours.edgeStrong
        }

        RodBar {
            anchors.fill: parent
            anchors.margins: 2
            vertical: true
            cells: 6
            gap: 1
            // while charging, a sweep of light climbs the rod
            value: root.charging ? Math.max(root.level, root.chargeSweep) : root.level
            colour: root.tone
            offColour: Colours.surface0
        }
    }

    Txt {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: housing.bottom
        anchors.topMargin: 3
        text: Math.round(root.level * 100)
        color: root.tone
        font.pixelSize: Tokens.font.tiny + 1
        font.weight: Font.Bold
    }

    NumberAnimation on chargeSweep {
        running: root.charging
        loops: Animation.Infinite
        from: 0
        to: 1
        duration: 1800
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
    }
}
