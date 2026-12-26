// components/Icon.qml
import QtQuick
import qs.config
import qs.services

// A Material Symbols glyph by ligature name ("volume_up", "wifi", ...).
// `size` is in px at ui 1: the glyph is drawn at Tokens.s(size), so callers
// give the plain size and never scale it themselves.
Text {
    id: glyph

    textFormat: Text.PlainText
    property real fill: 0
    property int size: 18
    readonly property int px: Tokens.s(size)
    readonly property LookSet look: Look.of(glyph)

    color: Colours.text
    font.family: look.iconFace
    font.pixelSize: px
    font.variableAxes: ({
            "FILL": fill,
            "wght": 500,
            "opsz": px
        })
    // drawn for the screen's pixels; from outlines in a zoomed app window
    renderType: Zoom.renderType(glyph)
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter

    Behavior on color {
        // only while shown: hidden, it would still redraw the window
        enabled: glyph.visible
        CAnim {}
    }
}
