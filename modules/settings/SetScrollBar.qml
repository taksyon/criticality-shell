// modules/settings/SetScrollBar.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services

// A scroll bar: a slim rail, its slider lit while it is held.
T.ScrollBar {
    id: root

    implicitWidth: orientation === Qt.Vertical ? Tokens.t(10) : Tokens.t(40)
    implicitHeight: orientation === Qt.Vertical ? Tokens.t(40) : Tokens.t(10)
    padding: 2
    minimumSize: 0.08
    hoverEnabled: true
    visible: policy === T.ScrollBar.AlwaysOn || (policy !== T.ScrollBar.AlwaysOff && size < 1)

    contentItem: Rectangle {
        implicitWidth: Tokens.t(6)
        implicitHeight: Tokens.t(6)
        color: root.pressed ? Colours.coolant : root.hovered ? Colours.overlay1 : Colours.surface2
    }
    background: Rectangle {
        color: Colours.crust
        border.width: 1
        border.color: Colours.surface0
    }
}
