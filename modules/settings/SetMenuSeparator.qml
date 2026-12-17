import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services

T.MenuSeparator {
    implicitWidth: Tokens.s(250)
    implicitHeight: Tokens.s(9)
    padding: Tokens.s(4)

    contentItem: Rectangle {
        implicitHeight: 1
        color: Colours.edge
    }
}
