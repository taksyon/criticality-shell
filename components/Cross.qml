// components/Cross.qml
import QtQuick
import qs.services

// A ✕, the mark of a key that shuts, removes or dismisses: every one in the
// shell glows alarm red while the pointer is on its key (`hot`: the hover of
// whatever takes its press), and is `ink` at rest. An Icon, so `size`,
// anchors and the rest are as an Icon's; the light behind it is a CrossGlow.
// A ✕ is never written as a bare Icon (check_static holds that).
Icon {
    id: root

    // the pointer is on its key
    property bool hot: false
    // its colour at rest, and lit
    property color ink: Colours.label
    property color tone: Colours.accent
    readonly property alias glow: light

    text: "close"
    color: hot ? tone : ink

    CrossGlow {
        id: light

        mark: root
        on: root.hot
        tone: root.tone
    }
}
