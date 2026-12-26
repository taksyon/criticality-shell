// components/PlainSlider.qml
import QtQuick
import qs.config
import qs.services

// RodBar in the plain look: a thin track, filled up to a round knob that
// grows a little under the pointer. Past `overFrom` (the volume over 100%)
// the fill is the warning colour, and a notch marks the place. Only drawn:
// RodBar takes the pointer; `ends` is how far the knob's middle stays from
// each end.
Item {
    id: root

    property real value: 0
    property real overFrom: 1
    property bool idle: false
    property bool hovered: false
    property bool pressed: false
    property bool focused: false
    readonly property real ends: Tokens.s(9)
    readonly property real run: width - ends * 2
    readonly property real at: ends + run * Math.max(0, Math.min(1, value))
    readonly property real over: ends + run * overFrom
    readonly property color fill: idle ? Look.dim : Look.active

    Rectangle {
        id: track

        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Tokens.s(6)
        radius: height / 2
        color: Look.keyHover
    }
    // the warning's fill lies under the other, which stops at the notch
    Rectangle {
        visible: root.value > root.overFrom
        y: track.y
        width: root.at
        height: track.height
        radius: track.radius
        color: root.idle ? Look.dim : Look.warn
    }
    Rectangle {
        y: track.y
        width: Math.min(root.at, root.over)
        height: track.height
        radius: track.radius
        color: root.fill
    }
    Rectangle {
        visible: root.overFrom < 1
        x: root.over - 1
        anchors.verticalCenter: parent.verticalCenter
        width: 2
        height: Tokens.s(12)
        radius: 1
        color: Look.dim
    }
    Rectangle {
        id: knob

        x: root.at - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: root.ends * 2
        height: width
        radius: width / 2
        color: root.value > root.overFrom && !root.idle ? Look.warn : root.fill
        border.width: Tokens.s(3)
        border.color: Look.tile
        scale: root.pressed ? 1.25 : root.hovered ? 1.12 : 1

        Behavior on scale {
            enabled: root.visible
            Anim {
                duration: Tokens.anim.fast
                easing.bezierCurve: Look.plain.curve
            }
        }

        PlainRing {
            on: root.focused
            round: knob.radius
        }
    }
}
