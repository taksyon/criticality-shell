// modules/tools/Legend.qml
import qs.config
import qs.services
import qs.components

// The small line over a tool window's box: what is in it, or what is wrong
// with it.
Txt {
    label: true
    color: Colours.label
    font.pixelSize: Tokens.font.tiny
    font.letterSpacing: Tokens.font.tracking
}
