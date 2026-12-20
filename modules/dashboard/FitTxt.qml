// modules/dashboard/FitTxt.qml
import QtQuick
import qs.config
import qs.components

// A legend for a place of fixed width. Where it fits it is a plain Txt, at
// its own width. Where it doesn't it takes `room` and closes up its tracking
// (down to `least`) before it elides: at a larger font scale the letters
// grow and the plate, up to a point, does not.
//
// Set `px`, `weight`, `caps` and `tracking` here, not the font's own
// properties: the measuring is done from these (reading them back off the
// font would loop, as its letterSpacing is what this sets).
Txt {
    id: root

    // the width it may take
    property real room: Infinity
    property int px: label ? Tokens.font.small : Tokens.font.body
    property int weight: Font.Medium
    property bool caps: label
    // its letterSpacing where there is room for it
    property real tracking: label ? Tokens.font.tracking : 0
    property real least: 0.4
    // its width at full tracking
    readonly property real natural: metrics.advanceWidth
    readonly property bool tight: natural > room

    // (undefined: back to its own width)
    width: tight ? Math.max(0, room) : undefined
    elide: tight ? Text.ElideRight : Text.ElideNone
    // (a px under the room: exactly its width, and it would elide all the same)
    font.pixelSize: px
    font.weight: weight
    font.capitalization: caps ? Font.AllUppercase : Font.MixedCase
    font.letterSpacing: tight ? Math.max(Math.min(least, tracking), tracking - (natural - room + 1) / Math.max(1, text.length)) : tracking

    TextMetrics {
        id: metrics

        text: root.caps ? root.text.toUpperCase() : root.text
        font.family: Tokens.font.mono
        font.pixelSize: root.px
        font.weight: root.weight
        font.letterSpacing: root.tracking
    }
}
