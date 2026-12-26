// components/PlainRing.qml
import QtQuick
import qs.config
import qs.services

// The plain look's focus ring: round the control the keyboard is on, clear
// of it by a little. `round` is that control's own radius.
Rectangle {
    property bool on: false
    property real round: Look.keyRadius

    anchors.fill: parent
    anchors.margins: -Tokens.s(3)
    visible: on
    radius: round + Tokens.s(3)
    color: "transparent"
    border.width: 2
    border.color: Look.active
}
