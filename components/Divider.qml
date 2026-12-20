// components/Divider.qml
import QtQuick
import qs.services

Rectangle {
    property bool vertical: false

    implicitWidth: vertical ? 1 : 0
    implicitHeight: vertical ? 0 : 1
    color: Colours.edge
}
