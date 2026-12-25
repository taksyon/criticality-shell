// components/SlotTag.qml
import QtQuick
import qs.config
import qs.services

// A tiny plate out of the right frame beside a FrameSlot (down out of the
// top frame under one lying `across` it), with a symbol for
// what the slot opens: out while the pointer is on the slot, silently.
// Give its geometry to the frame's `openings`, as for any plate.
Item {
    id: root

    required property FrameSlot slot
    required property string icon
    property color accent: Colours.hazard
    // not while what the slot opens is out
    property bool suppressed: false
    // shown mirrored (see the drawers' `mirrored`): the symbol flipped back
    property bool mirrored: false

    readonly property real gusset: Tokens.s(6)
    readonly property real out: Tokens.s(34)
    readonly property real along: Tokens.s(30)
    property real reveal: slot.on && slot.hovered && !suppressed ? 1 : 0

    Behavior on reveal {
        Anim {
            duration: Tokens.anim.fast
        }
    }

    readonly property bool down: slot.across

    x: down ? Math.round(slot.x + slot.width / 2 - width / 2) : slot.x + 1 - width
    y: down ? slot.y + slot.height - 1 : Math.round(slot.y + slot.height / 2 - height / 2)
    width: down ? along + gusset * 2 : (out + 1) * reveal
    height: down ? (out + 1) * reveal : along + gusset * 2
    clip: true
    visible: reveal > 0

    Item {
        x: root.down ? 0 : root.width - root.out
        y: root.down ? root.height - root.out : 0
        width: root.down ? parent.width : root.out
        height: root.down ? root.out : parent.height

        MachinedPlate {
            edge: root.down ? "top" : "right"
            along: root.along
            out: root.out
            gusset: root.gusset
            cutStart: Tokens.s(6)
            cutEnd: Tokens.s(6)
            accent: root.accent
        }
        Icon {
            id: symbol

            anchors.centerIn: parent
            anchors.horizontalCenterOffset: -1
            text: root.icon
            size: 18
            color: root.accent
            transform: Scale {
                origin.x: symbol.width / 2
                xScale: root.mirrored ? -1 : 1
            }
        }
    }
}
