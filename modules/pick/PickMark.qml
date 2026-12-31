// modules/pick/PickMark.qml
import QtQuick
import qs.config
import qs.services

// The pick mode's outline round a thing (services/PickMode.qml): a thin
// cyan line round what the pointer is on, and a heavier one with a faint
// wash and ticks at its corners round what is held (`locked`). `around` is
// the thing's place in whatever this is put in. The namer never takes it
// for what the pointer is on: it goes by the objectName.
Item {
    id: root

    property rect around
    property bool locked: false
    readonly property real line: Tokens.s(locked ? 2 : 1)
    readonly property real arm: Math.min(Tokens.s(8), width / 2, height / 2)

    objectName: "pickMark"
    x: Math.round(around.x) - line
    y: Math.round(around.y) - line
    width: Math.round(around.width) + line * 2
    height: Math.round(around.height) + line * 2

    Rectangle {
        objectName: "pickMark"
        anchors.fill: parent
        color: root.locked ? Colours.alpha(Colours.cyan, 0.1) : "transparent"
        border.width: root.line
        border.color: root.locked ? Colours.cyan : Colours.alpha(Colours.cyan, 0.75)
    }
    // the corners of what is held, standing out past its line
    Repeater {
        model: root.locked ? 4 : 0

        Item {
            id: corner

            required property int index
            readonly property bool atRight: index % 2 === 1
            readonly property bool atFoot: index >= 2

            objectName: "pickMark"
            x: atRight ? root.width - root.arm + root.line : -root.line
            y: atFoot ? root.height - root.arm + root.line : -root.line
            width: root.arm
            height: root.arm

            Rectangle {
                y: corner.atFoot ? parent.height - height : 0
                width: parent.width
                height: root.line
                color: Colours.bright
            }
            Rectangle {
                x: corner.atRight ? parent.width - width : 0
                width: root.line
                height: parent.height
                color: Colours.bright
            }
        }
    }
}
