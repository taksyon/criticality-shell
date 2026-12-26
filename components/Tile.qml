// components/Tile.qml
import QtQuick
import qs.config
import qs.services

// The ground a control or a group of them stands on: a cut-corner plate lit
// by its lamp, or in the plain look a rounded tile, tinted while it is
// itself a switch that is on (`tinted`). Only drawn: what is on it takes the pointer and says what
// it does here (`hovered`, `pressed`).
Item {
    id: root

    property bool on: false
    property bool hovered: false
    property bool pressed: false
    property bool tinted: on
    // the lamp behind it
    property color colour: Colours.coolant
    // something hangs under it: its lower corner is square there
    property bool opened: false
    readonly property LookSet look: Look.of(root)

    CutBox {
        visible: !root.look.plain
        anchors.fill: parent
        tl: Tokens.s(8)
        br: root.opened ? 0 : Tokens.s(8)
        color: root.on ? Colours.lampFill(root.colour) : root.hovered ? Colours.plateRaised : Colours.plate
        borderColor: root.on ? Colours.alpha(root.colour, 0.6) : Colours.edgeStrong
    }
    Rectangle {
        visible: root.look.plain
        anchors.fill: parent
        radius: Look.tileRadius
        color: root.tinted ? (Qt.colorEqual(root.colour, Colours.accent) ? Look.tileAlarm : root.pressed ? Look.tileOnDown : root.hovered ? Look.tileOnHover : Look.tileOn) : root.pressed ? Look.tileDown : root.hovered ? Look.tileHover : Look.tile

        Behavior on color {
            enabled: root.visible && root.look.plain
            CAnim {
                duration: Tokens.anim.fast
            }
        }
    }
}
