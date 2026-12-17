import QtQuick
import QtQuick.Shapes
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A dial: a knob with a pointer, in a ring of ticks that lights up to
// where it points. Drag round it, or use the wheel and the arrow keys.
T.Dial {
    id: root

    property real number: 0
    property color tone: Colours.hazard
    signal picked(real number)

    function sync(): void {
        if (!pressed && Math.abs(value - number) > 1e-9)
            value = number;
    }
    onNumberChanged: sync()
    Component.onCompleted: sync()
    onPressedChanged: sync()
    onMoved: picked(value)

    implicitWidth: Tokens.s(64)
    implicitHeight: Tokens.s(64)
    snapMode: T.Dial.SnapAlways
    inputMode: T.Dial.Vertical
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    wheelEnabled: true
    opacity: enabled ? 1 : 0.45

    background: Item {
        implicitWidth: Tokens.s(64)
        implicitHeight: Tokens.s(64)

        // the scale: 21 ticks over the knob's 280 degrees
        Repeater {
            model: 21

            Item {
                id: tick

                required property int index
                readonly property bool lit: index / 20 <= root.position + 0.001

                anchors.centerIn: parent
                width: 1
                height: parent.height
                rotation: -140 + index * 14

                Rectangle {
                    width: tick.index % 5 === 0 ? 2 : 1
                    x: -width / 2
                    height: tick.index % 5 === 0 ? Tokens.s(6) : Tokens.s(4)
                    color: tick.lit ? root.tone : Colours.overlay0
                }
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: parent.width - Tokens.s(18)
            height: width
            radius: width / 2
            color: root.pressed ? Colours.surface1 : Colours.surface0
            border.width: 1
            border.color: root.visualFocus ? Colours.coolant : root.hovered ? Colours.overlay0 : Colours.edgeStrong

            Rectangle {
                anchors.centerIn: parent
                width: parent.width - Tokens.s(10)
                height: width
                radius: width / 2
                color: Colours.base
                border.width: 1
                border.color: Colours.edge
            }
        }
        FocusRing {
            on: root.visualFocus
        }
    }
    handle: Item {
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        width: 2
        height: root.height - Tokens.s(20)
        rotation: root.angle

        Rectangle {
            width: 2
            height: Tokens.s(12)
            color: root.tone
        }
    }
}
