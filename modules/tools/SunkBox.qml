// modules/tools/SunkBox.qml
import QtQuick
import qs.services

// The dark box a tool window has its text in, typed or worked out: what is
// longer than it is cut at its edge.
Rectangle {
    color: Colours.crust
    border.color: Colours.edge
    clip: true
}
