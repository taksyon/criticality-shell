// modules/assistant/Sweep.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// A rod with no level to show (a workflow that does not say how far it
// has got): a few lit cells go along it a step at a time, drawn as
// RodBar draws (no fades: each step is a frame of the window it is
// in, about eight a second). With animation off
// (appearance.animationSpeed 0) it stands still, dimly lit all along.
Item {
    id: sweep

    property int cells: 20
    property int lit: 4
    property bool running: true
    property color colour: Colours.hazard
    property color offColour: Colours.surface0
    property real gap: 2
    property int at: 0
    readonly property bool moving: Tokens.anim.speed > 0

    Timer {
        running: sweep.running && sweep.visible && sweep.moving
        interval: Math.max(60, 120 * Tokens.anim.speed)
        repeat: true
        onTriggered: sweep.at = (sweep.at + 1) % (sweep.cells + sweep.lit)
    }
    Repeater {
        model: sweep.cells

        Rectangle {
            required property int index
            readonly property real cellSize: (sweep.width - sweep.gap * (sweep.cells - 1)) / sweep.cells
            readonly property bool on: sweep.moving && index < sweep.at && index >= sweep.at - sweep.lit

            x: index * (cellSize + sweep.gap)
            width: cellSize
            height: sweep.height
            color: on ? sweep.colour : sweep.moving ? sweep.offColour : Colours.alpha(sweep.colour, 0.3)
        }
    }
}
