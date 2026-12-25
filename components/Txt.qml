// components/Txt.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// Text in the control-room face. `label: true` gives the small, wide-tracked
// capitals used for engraved panel legends.
// Always plain text. Much of what the shell shows was written by something
// else (a window's title, a network's name, a track, a calendar entry), and
// Text's own default would take any of it that looks like HTML as HTML:
// styled as it likes, and with pictures fetched from wherever it says.
Text {
    id: txt

    property bool label: false

    textFormat: Text.PlainText

    color: label ? Colours.label : Colours.text
    font.family: Tokens.font.mono
    font.pixelSize: label ? Tokens.font.small : Tokens.font.body
    font.weight: Font.Medium
    font.letterSpacing: label ? Tokens.font.tracking : 0
    font.capitalization: label ? Font.AllUppercase : Font.MixedCase
    // Drawn for the screen's pixels; from outlines in a zoomed window
    // (services/Zoom.qml), where type for the pixels would be magnified
    // soft. (Zoom.any first: no other window looks up its window.)
    renderType: Zoom.any && (txt.QsWindow.window?.zoom ?? 1) !== 1 ? Text.CurveRendering : Text.NativeRendering
    verticalAlignment: Text.AlignVCenter

    Behavior on color {
        // only while shown: hidden, it would still redraw the window
        enabled: txt.visible
        CAnim {}
    }
}
