// components/Icon.qml
import QtQuick
import Quickshell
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

    color: Colours.text
    font.family: Tokens.font.icon
    font.pixelSize: px
    font.variableAxes: ({
            "FILL": fill,
            "wght": 500,
            "opsz": px
        })
    // Drawn for the screen's pixels; from outlines in a zoomed window
    // (services/Zoom.qml), where type for the pixels would be magnified
    // soft. (Zoom.any first: no other window looks up its window.)
    renderType: Zoom.any && (glyph.QsWindow.window?.zoom ?? 1) !== 1 ? Text.CurveRendering : Text.NativeRendering
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter

    Behavior on color {
        // only while shown: hidden, it would still redraw the window
        enabled: glyph.visible
        CAnim {}
    }
}
