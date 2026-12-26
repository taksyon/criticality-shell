// modules/assistant/Pick.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// Makes the Txt it is put in selectable: a TextEdit that can't be typed
// in, over it, with the same words laid out the same way and drawn in
// no colour, so only its selection shows, on the Txt's own words. The
// Txt stays what is seen: its ellipsis and its line limit are kept, and
// what is cut off can't be selected. Not for a Txt elided at the left
// or in the middle (the words would not be where the Txt has them).
// `glass`: on the display glass.
TextEdit {
    id: pick

    required property PaneState pane

    property Text of: parent as Text
    property bool glass: false

    anchors.fill: parent
    clip: true
    textFormat: TextEdit.PlainText
    // (capitals as the Txt shows them: the same widths, and what is
    // copied is what is read)
    text: !pick.of ? "" : pick.of.font.capitalization === Font.AllUppercase ? pick.of.text.toUpperCase() : pick.of.text
    font: pick.of?.font ?? Qt.font({})
    wrapMode: pick.of?.wrapMode ?? TextEdit.NoWrap
    horizontalAlignment: pick.of?.horizontalAlignment ?? TextEdit.AlignLeft
    verticalAlignment: pick.of?.verticalAlignment ?? TextEdit.AlignTop
    renderType: pick.of?.renderType ?? TextEdit.NativeRendering
    color: "transparent"
    selectedTextColor: "transparent"
    selectionColor: Colours.alpha(pick.glass ? Colours.displayCoolant : Colours.coolant, 0.35)
    readOnly: true
    selectByMouse: true

    TapHandler {
        onTapped: pick.pane.tapped(pick)
    }
}
