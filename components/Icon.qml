import QtQuick
import qs.config
import qs.services

// A Material Symbols glyph by ligature name ("volume_up", "wifi", ...).
Text {
    id: glyph

    property real fill: 0
    property int size: 18

    color: Colours.text
    font.family: Tokens.font.icon
    font.pixelSize: size
    font.variableAxes: ({ "FILL": fill, "wght": 500, "opsz": size })
    renderType: Text.NativeRendering
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter

    Behavior on color {
        // only while shown: hidden, it would still redraw the window
        enabled: glyph.visible
        CAnim {}
    }
}
