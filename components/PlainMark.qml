// components/PlainMark.qml
import QtQuick
import qs.config
import qs.services

// The round mark at the left of a control in the plain look: its icon on a
// disc, filled with the active colour while the control is on. It says on
// and off by its fill and not by its hue alone.
Rectangle {
    id: root

    property string icon
    property bool on: false
    property bool alarm: false

    implicitWidth: Tokens.s(36)
    implicitHeight: Tokens.s(36)
    radius: width / 2
    color: alarm ? Look.alarm : on ? Look.active : Look.key

    Behavior on color {
        enabled: root.visible
        CAnim {
            duration: Tokens.anim.fast
        }
    }

    Icon {
        anchors.centerIn: parent
        text: root.icon
        size: 20
        fill: root.on ? 1 : 0
        color: root.alarm || root.on ? Look.ink : Look.text
    }
}
