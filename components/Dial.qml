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
    // what it really reads ("CPU LOAD"), in the dial's colour
    property string tag
    property color colour: Colours.coolant
    property bool dim: false
    property real shown: value

    implicitWidth: 132
    implicitHeight: tag ? 136 : 122
    opacity: dim ? 0.45 : 1

    Behavior on shown {
        // only while shown: an animation runs (and redraws the whole
        // window, every frame) even for an item nobody can see
        enabled: root.visible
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
            font.pixelSize: Tokens.font.px(17)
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
        id: legend

        anchors.horizontalCenter: parent.horizontalCenter
        y: dial.height + 8
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: root.label
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
    // the tag, on a small plate in the dial's colour
    Item {
        visible: !!root.tag
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: legend.bottom
        anchors.topMargin: 3
        width: tagText.implicitWidth + 12
        height: tagText.implicitHeight + 2

        CutBox {
            anchors.fill: parent
            tr: 3
            bl: 3
            color: Colours.alpha(root.colour, 0.14)
            borderColor: Colours.alpha(root.colour, 0.5)
        }
        Txt {
            id: tagText

            anchors.centerIn: parent
            text: root.tag
            label: true
            color: root.colour
            font.pixelSize: Tokens.font.tiny - 1
            font.weight: Font.Bold
        }
    }
}
