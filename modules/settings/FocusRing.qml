// modules/settings/FocusRing.qml
import QtQuick
import qs.config
import qs.services

// The focus indicator: a teal outline round whichever control the keyboard
// is on. `on` is that control's visualFocus (or activeFocus, for a field).
Rectangle {
    property bool on: false

    anchors.fill: parent
    anchors.margins: -Tokens.t(3)
    visible: on
    color: "transparent"
    border.width: 1
    border.color: Colours.coolant
}
