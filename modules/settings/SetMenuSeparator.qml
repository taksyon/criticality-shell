// modules/settings/SetMenuSeparator.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services

// The rule between two groups of rows in a SetMenu.
T.MenuSeparator {
    implicitWidth: Tokens.t(250)
    implicitHeight: Tokens.t(9)
    padding: Tokens.t(4)

    contentItem: Rectangle {
        implicitHeight: 1
        color: Colours.edge
    }
}
