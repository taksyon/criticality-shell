import QtQuick
import Criticality
import qs.config
import qs.services

// A 270° instrument dial with its reading under the hub and an engraved
// legend at the foot. The needle is driven by a servo, so it swings and
// stops rather than gliding.
Item {
    id: root

    property real value
    property real to: 100
    property real warn: 1e9
    property var readout
    property string unit
    property string label
    property color colour: Colours.coolant
    property bool dim: false
    property real shown: value

    implicitWidth: 132
    implicitHeight: 122
    opacity: dim ? 0.45 : 1

    Behavior on shown {
        Anim { duration: 700 * Tokens.anim.speed }
    }

    ArcGauge {
        id: dial

        anchors.horizontalCenter: parent.horizontalCenter
        width: 112
        height: 96
        value: root.shown
        to: root.to
        warn: root.warn
        color: root.colour
        warnColor: Colours.hazard
        trackColor: Colours.surface1
        tickColor: Colours.overlay0
        needleColor: Colours.bright
        hubColor: Colours.accent
        lineWidth: 4
    }
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: dial.height - 18
        spacing: 3

        Txt {
            id: reading

            text: root.readout
            color: dial.hot ? Colours.hazard : Colours.bright
            font.pixelSize: 17
            font.weight: Font.Bold
        }
        Txt {
            anchors.baseline: reading.baseline
            text: root.unit
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
    }
    Txt {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: root.label
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
}
