// components/TileMark.qml
import QtQuick
import qs.config
import qs.services

// The icon at the left end of a row on its Tile: lit by the row's lamp, or
// in the plain look on a round mark (PlainMark). Its words stand LookSet's
// `gap` to the right of it.
Item {
    id: root

    property string icon
    property bool on: false
    property color colour: Colours.coolant
    readonly property LookSet look: Look.of(root)

    x: look.plain ? Tokens.s(12) : Tokens.s(14)
    width: look.plain ? mark.width : glyph.width
    height: look.plain ? mark.height : glyph.height

    Icon {
        id: glyph

        visible: !root.look.plain
        text: root.icon
        size: 22
        fill: root.on ? 1 : 0
        color: root.on ? root.colour : Colours.label
    }
    PlainMark {
        id: mark

        visible: root.look.plain
        icon: root.icon
        on: root.on
    }
}
