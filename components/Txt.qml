// components/Txt.qml
import QtQuick
import qs.config
import qs.services

// Text in the control-room face. `label: true` gives the small, wide-tracked
// capitals used for engraved panel legends, and `panelTitle: true` those of a
// panel's own name. Write both as a sentence is written ("Keep awake"): the
// capitals are the look's, and the plain look (services/Look) has none.
// Always plain text. Much of what the shell shows was written by something
// else (a window's title, a network's name, a track, a calendar entry), and
// Text's own default would take any of it that looks like HTML as HTML:
// styled as it likes, and with pictures fetched from wherever it says.
Text {
    id: txt

    property bool label: false
    property bool panelTitle: false
    // A change of colour fades. Off where the colour goes with a reading
    // that is always changing, or flashes: each fade is a run of full-rate
    // frames over the whole window.
    property bool fades: true
    readonly property LookSet look: Look.of(txt)

    textFormat: Text.PlainText

    color: label && !panelTitle ? Colours.label : look.text
    font.family: look.face
    font.pixelSize: panelTitle ? look.title : label ? look.label : Tokens.font.body
    font.weight: panelTitle && !look.engraved ? Font.DemiBold : Font.Medium
    font.letterSpacing: !look.engraved ? 0 : panelTitle ? Tokens.font.trackingWide : label ? Tokens.font.tracking : 0
    font.capitalization: look.engraved && (label || panelTitle) ? Font.AllUppercase : Font.MixedCase
    // drawn for the screen's pixels; from outlines in a zoomed app window
    renderType: Zoom.renderType(txt)
    verticalAlignment: Text.AlignVCenter

    Behavior on color {
        // only while shown: hidden, it would still redraw the window
        enabled: txt.visible && txt.fades
        CAnim {}
    }
}
