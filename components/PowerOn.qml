import QtQuick
import qs.config

// A display powering on: `target` strikes, drops out, then holds, like a
// tube warming up. Run it when content appears.
SequentialAnimation {
    id: root

    property QtObject target

    PropertyAction { target: root.target; property: "opacity"; value: 0 }
    NumberAnimation { target: root.target; property: "opacity"; to: 0.85; duration: 45 * Tokens.anim.speed }
    NumberAnimation { target: root.target; property: "opacity"; to: 0.15; duration: 40 * Tokens.anim.speed }
    PauseAnimation { duration: 30 * Tokens.anim.speed }
    NumberAnimation { target: root.target; property: "opacity"; to: 1; duration: 70 * Tokens.anim.speed }
}
