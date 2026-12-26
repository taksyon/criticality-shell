// modules/assistant/Pip.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// A small lamp: steady, or blinking while something is under way.
Rectangle {
    id: pip

    property bool blink: false

    width: Tokens.s(6)
    height: Tokens.s(6)

    SequentialAnimation on opacity {
        running: pip.blink && pip.visible
        loops: Animation.Infinite
        alwaysRunToEnd: true

        NumberAnimation {
            to: 0.25
            duration: 450
        }
        NumberAnimation {
            to: 1
            duration: 450
        }
    }
}
