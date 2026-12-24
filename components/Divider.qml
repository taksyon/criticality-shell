// components/Divider.qml
import QtQuick
import qs.services

// A hairline between two things, lying or `vertical`, in the edge colour.
Rectangle {
    property bool vertical: false

    implicitWidth: vertical ? 1 : 0
    implicitHeight: vertical ? 0 : 1
    color: Colours.edge
}
