// components/SlotTag.qml
import QtQuick
import qs.config
import qs.services

// A tiny plate out of the right frame beside a FrameSlot, with a symbol for
// what the slot opens: out while the pointer is on the slot, silently.
// Give its geometry to the frame's `openings`, as for any plate.
Item {
    id: root

    required property FrameSlot slot
    required property string icon
    property color accent: Colours.hazard
    // not while what the slot opens is out
    property bool suppressed: false

    readonly property real gusset: Tokens.s(6)
    readonly property real out: Tokens.s(34)
    readonly property real along: Tokens.s(30)
    property real reveal: slot.on && slot.hovered && !suppressed ? 1 : 0

    Behavior on reveal {
        Anim { duration: Tokens.anim.fast }
    }

    x: slot.x + 1 - width
    y: Math.round(slot.y + slot.height / 2 - height / 2)
    width: (out + 1) * reveal
    height: along + gusset * 2
    clip: true
    visible: reveal > 0

    Item {
        x: root.width - root.out
        width: root.out
        height: parent.height

        MachinedPlate {
            edge: "right"
            along: root.along
            out: root.out
            gusset: root.gusset
            cutStart: Tokens.s(6)
            cutEnd: Tokens.s(6)
            accent: root.accent
        }
        Icon {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: -1
            text: root.icon
            size: 18
            color: root.accent
        }
    }
}
