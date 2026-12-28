// components/Display.qml
import QtQuick
import qs.config
import qs.services

// A display window: the smoked glass a clock's digits, a counter or a chart
// trace sit behind. It stays dark in every scheme (Colours.display), so
// readouts are lit on glass even on a pale plate. Put Colours.display*
// colours on it (displayAccent, displayHazard, displayText, ...), not the
// plate's, which on a light scheme are printed ink.
//
// Sizes itself to its children plus `padding` (`padX`/`padY` apiece), or
// takes a size from its parent. The glass clips what's behind it, so a
// segment's glow stops at the bezel instead of smudging the plate.
Item {
    id: root

    property real padding: Tokens.s(6)
    property real padX: padding
    property real padY: padding
    property real cut: Tokens.s(4)
    // a text field on the glass: all of the glass is its box (TextReach)
    property Item field: null
    default property alias content: body.data

    implicitWidth: body.childrenRect.width + padX * 2
    implicitHeight: body.childrenRect.height + padY * 2

    CutBox {
        anchors.fill: parent
        tl: root.cut
        br: root.cut
        tr: 0
        bl: 0
        color: Colours.display
        borderColor: Colours.displayEdge
    }

    Item {
        anchors.fill: parent
        anchors.margins: 1
        clip: true

        // the glass: a faint sheen across its top edge
        Rectangle {
            width: parent.width
            height: Math.min(parent.height / 2, Tokens.s(10))
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.rgba(1, 1, 1, 0.05)
                }
                GradientStop {
                    position: 1
                    color: "transparent"
                }
            }
        }

        Loader {
            active: root.field !== null
            anchors.fill: parent
            sourceComponent: TextReach {
                field: root.field
            }
        }

        Item {
            id: body

            x: root.padX - 1
            y: root.padY - 1
            width: parent.width - x * 2
            height: parent.height - y * 2
        }
    }
}
