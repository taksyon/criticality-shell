// components/PlainToggle.qml
import QtQuick
import qs.config
import qs.services

// LeverSwitch in the plain look: a tile with a round mark, the name and the
// state under it. The whole tile is the switch and is tinted while it is
// on; a full-width one (`inline`) also shows a switch at its right end, and
// `bare` is that switch alone. Only drawn: LeverSwitch takes the click.
Item {
    id: root

    property bool checked: false
    property bool alarm: false
    property bool hovered: false
    property bool pressed: false
    property bool focused: false
    property bool inline: false
    property bool bare: false
    property string icon
    property string label
    property string status

    Tile {
        visible: !root.bare
        anchors.fill: parent
        on: root.checked
        colour: root.alarm ? Colours.accent : Colours.coolant
        hovered: root.hovered
        pressed: root.pressed
    }
    PlainRing {
        on: root.focused && !root.bare
        round: Look.tileRadius
    }

    PlainMark {
        id: mark

        visible: !root.bare
        x: Tokens.s(12)
        anchors.verticalCenter: parent.verticalCenter
        icon: root.icon
        on: root.checked
        alarm: root.alarm
    }
    Column {
        id: words

        visible: !root.bare
        x: mark.x + mark.width + Look.plain.gap
        anchors.verticalCenter: parent.verticalCenter
        width: (root.inline ? knob.x : root.width) - x - Tokens.s(10)
        spacing: Look.plain.lines

        Txt {
            width: parent.width
            text: root.label
            elide: Text.ElideRight
            font.pixelSize: Look.plain.legend
        }
        Txt {
            width: parent.width
            visible: text !== ""
            text: root.status
            elide: Text.ElideRight
            color: root.alarm ? Look.alarm : Look.dim
            font.pixelSize: Look.plain.note
            font.weight: Font.Normal
        }
    }
    PlainSwitch {
        id: knob

        visible: root.inline || root.bare
        x: root.bare ? (root.width - width) / 2 : root.width - width - Tokens.s(14)
        anchors.verticalCenter: parent.verticalCenter
        checked: root.checked
        alarm: root.alarm
        hovered: root.hovered

        PlainRing {
            on: root.focused && root.bare
            round: knob.radius
        }
    }
}
