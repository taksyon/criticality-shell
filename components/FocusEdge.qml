// components/FocusEdge.qml
import QtQuick
import qs.config
import qs.services

// The light round the part of an app window that has the keys (or, where
// there are none to have, the part the pointer is in): a thin line along its
// edge and a soft one inside it, faded in and out. Last in the part, over
// what fills it; it takes no input. A part with cut corners lights its own
// CutBox's border instead. HoverFocus says when the pointer comes in.
Item {
    id: root

    property bool on: false
    // (on a Display: Colours.displayCoolant)
    property color tone: Colours.coolant

    anchors.fill: parent
    opacity: on ? 1 : 0
    visible: opacity > 0

    Behavior on opacity {
        enabled: root.parent?.visible ?? false
        NumberAnimation {
            duration: Tokens.anim.fast
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.color: root.tone
        border.width: 1
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        color: "transparent"
        border.color: Colours.alpha(root.tone, 0.18)
        border.width: Tokens.t(3)
    }
}
