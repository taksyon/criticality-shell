import QtQuick
import qs.config
import qs.services

// Text in the control-room face. `label: true` gives the small, wide-tracked
// capitals used for engraved panel legends.
Text {
    id: txt

    property bool label: false

    color: label ? Colours.label : Colours.text
    font.family: Tokens.font.mono
    font.pixelSize: label ? Tokens.font.small : Tokens.font.body
    font.weight: Font.Medium
    font.letterSpacing: label ? Tokens.font.tracking : 0
    font.capitalization: label ? Font.AllUppercase : Font.MixedCase
    renderType: Text.NativeRendering
    verticalAlignment: Text.AlignVCenter

    Behavior on color {
        // only while shown: hidden, it would still redraw the window
        enabled: txt.visible
        CAnim {}
    }
}
