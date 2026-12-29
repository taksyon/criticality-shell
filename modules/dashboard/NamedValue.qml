// modules/dashboard/NamedValue.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// A line of a record on the dashboard (the operator's badge, the shift):
// its name engraved small, and the value under it in bold.
Column {
    property string name
    property string value
    property color colour: Colours.text

    spacing: 2

    Txt {
        text: parent.name
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
    Txt {
        text: parent.value
        color: parent.colour
        font.pixelSize: Tokens.font.body
        font.weight: Font.Bold
    }
}
