// modules/simulator/SimWindow.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// One window of the simulator's own annunciator, styled after the shell's:
// dark when normal, lit in its colour when its condition holds, and
// flashing until acknowledged. `flash` is the panel's shared blink phase.
Item {
    id: root

    property string text
    property bool on: false
    property bool acked: false
    property bool flash: true
    property color colour: Colours.hazard

    readonly property bool shown: on && (acked || flash)

    // a window that goes dark is ready to flash again
    onOnChanged: if (!on)
        acked = false

    implicitWidth: Tokens.s(132)
    // two lines of its legend, at any font scale
    implicitHeight: Math.max(Tokens.s(36), Math.ceil(legend.implicitHeight) + Tokens.s(8))

    CutBox {
        anchors.fill: parent
        tl: Tokens.s(4)
        br: Tokens.s(4)
        color: root.shown ? Qt.alpha(root.colour, 0.22) : Colours.crust
        borderColor: root.shown ? root.colour : Colours.edge
    }

    Txt {
        id: legend

        anchors.fill: parent
        anchors.margins: Tokens.s(4)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: root.text
        label: true
        font.pixelSize: Tokens.font.tiny
        color: root.shown ? root.colour : Colours.engraving
    }
}
