// modules/popouts/Stat.qml
import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services
import qs.components

// One reading in a row of them on a bar panel: its name engraved small,
// and the value under it. The row's width is shared out among them.
Column {
    property string label
    property var value

    Layout.fillWidth: true
    spacing: 1

    Txt {
        text: parent.label
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny - 1
    }
    Txt {
        text: parent.value
        font.pixelSize: Tokens.font.small
    }
}
