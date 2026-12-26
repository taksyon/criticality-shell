// components/PlainSwitch.qml
import QtQuick
import qs.config
import qs.services

// The plain look's switch: a knob that slides along a track, which fills
// with the active colour while it is on. Only drawn: LeverSwitch takes the
// click.
Rectangle {
    id: root

    property bool checked: false
    property bool hovered: false
    property bool alarm: false
    readonly property color lit: alarm ? Look.alarm : hovered ? Look.activeHover : Look.active

    implicitWidth: Tokens.s(44)
    implicitHeight: Tokens.s(26)
    radius: height / 2
    color: checked ? lit : hovered ? Look.keyHover : Look.key

    Behavior on color {
        enabled: root.visible
        CAnim {
            duration: Tokens.anim.fast
        }
    }

    Rectangle {
        readonly property real rim: Tokens.s(4)

        x: root.checked ? root.width - width - rim : rim
        y: rim
        width: root.height - rim * 2
        height: width
        radius: width / 2
        color: root.checked ? Look.ink : Look.dim

        Behavior on x {
            enabled: root.visible
            Anim {
                duration: Look.plain.quick
                easing.bezierCurve: Look.plain.curve
            }
        }
    }
}
