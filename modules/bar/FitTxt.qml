// modules/bar/FitTxt.qml
import QtQuick
import qs.config
import qs.components

// A legend that has to fit across the bar. Drawn at `size`; where that is
// wider than `room` (large text on a bar held to its width by a small
// screen), at the largest size that fits.
Txt {
    id: root

    property int size: Tokens.font.tiny
    property real room: Tokens.bar.inner - Tokens.s(4) * 2
    // set these and not font.*: the measure below can't read the font the
    // size it gives is written to
    property int weight: Font.Medium
    property real tracking: label ? Tokens.font.tracking : 0
    property int capitals: label ? Font.AllUppercase : Font.MixedCase
    // the tracking doesn't shrink with the letters
    readonly property real tracked: text.length * tracking

    font.weight: weight
    font.letterSpacing: tracking
    font.capitalization: capitals

    font.pixelSize: natural.advanceWidth <= room ? size : Math.max(6, Math.floor(size * (room - tracked) / (natural.advanceWidth - tracked)))

    TextMetrics {
        id: natural

        text: root.text
        font.family: Tokens.font.mono
        font.pixelSize: root.size
        font.weight: root.weight
        font.letterSpacing: root.tracking
        font.capitalization: root.capitals
    }
}
