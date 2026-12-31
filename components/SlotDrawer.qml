// components/SlotDrawer.qml
import QtQuick
import qs.config
import qs.services

// A tool's plate driven out of the tool edge of the frame from a lit slot
// of its own: the calculator, the chronometer and the checklist. It has
// all that is the same for them: the slot and its tag, where the plate
// stands and how far it can be dragged, the way out and in, the top-left
// corner, the lock and the keyboard. The tool gives its size (`bodyWidth`;
// the height follows), what is in its header beside the lock (`header`)
// and what lies under that (`body`), one below the other. Its keys are
// taken with Keys.onPressed on the drawer itself (`keysTo` names a field
// of the tool's that is typed in, which then has them first). It is a
// plate of the frame: `key` is its key in services/ShellPlates.qml.
Item {
    id: root

    required property string key
    required property real bodyWidth
    property color accent: Colours.hazard
    // the drawer's own pair of sounds (Drive's `sound`)
    property string sound: ""
    // the tool is switched on, and so is its slot
    property bool available: true
    property bool slotted: true
    // its name among the frame's tools (border.toolsOrder), where that is
    // not its key: left out there, it has no slot
    property string tool: key
    // the symbol beside the slot, and the slot's light
    required property string icon
    property color slotLamp: accent
    property bool slotLit: isOpen
    property bool slotFlashing: false

    property alias header: headerRow.data
    property alias body: content.data
    // what the header's own keys stand to the left of
    readonly property alias lockKey: lockKey

    // a hand on the plate: pressed, or taken hold of to be moved
    signal touched
    // it was put away
    signal stowed
    signal slotClicked

    required property real thickness
    // laid out for the right frame and shown mirrored in the left one (a
    // bar on the right): the window flips this whole item, and what is
    // read on the plate is flipped back
    property bool mirrored: false

    property bool isOpen: false
    readonly property alias hitbox: clipper
    readonly property alias handle: handle
    readonly property alias tag: tag
    // held out by the lock key
    property bool locked: false
    // it has the keyboard: always while unlocked, and while locked until
    // a click elsewhere
    property bool engaged: true
    readonly property bool wantsKeyboard: isOpen && (!locked || engaged)
    // a field of the tool's that is typed in: it has the keyboard while
    // the plate does (what it leaves alone still comes to the drawer)
    property Item keysTo: null
    // border.tools "dark": the pointer is against this edge of the frame
    // (the window says), which wakes the slot
    property bool edgeAwake: false
    // where the slot in the frame starts (the window puts one under the
    // other, below the gauges' drawer)
    property real handleY: height / 2
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: width - thickness
    // In the top frame instead (along a bottom bar): its slot lies along
    // the top frame at `slotX`, and the plate comes down out of it.
    property bool atTop: false
    property real slotX: thickness

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0

    readonly property real bodyHeight: content.implicitHeight + gap * 2
    // by itself, level with its slot; dragged along the frame, where the
    // operator left it (the frame's mover, through its `placing`; kept in
    // PlateSizes, the side's place and the top's apart); either way as far
    // as the frame allows (a dragged one clear of its cut corners)
    readonly property real homeY: Math.max(thickness + Tokens.s(8), Math.min(height - thickness - Tokens.s(8) - bodyHeight - gusset * 2, handle.y + handle.height / 2 - bodyHeight / 2 - gusset))
    readonly property real endGap: PlateSizes.endGap(height - thickness * 2 - bodyHeight - gusset * 2, Tokens.s(8))
    readonly property real leastY: Math.min(homeY, thickness + endGap)
    readonly property real mostY: Math.max(homeY, height - thickness - endGap - bodyHeight - gusset * 2)
    readonly property real plateY: PlateSizes.place(key, "y", leastY, mostY, homeY)
    // across, out of the top: under its slot, or where it was left (its
    // body against the left frame at the least)
    readonly property real leastX: thickness - gusset
    readonly property real mostX: Math.max(leastX, width - thickness - Math.max(Tokens.s(8), Tokens.border.rounding) - bodyWidth - gusset * 2)
    readonly property real homeX: Math.min(width - thickness - Tokens.s(8) - bodyWidth - gusset * 2, handle.x + handle.width / 2 - bodyWidth / 2 - gusset)
    readonly property real wantX: PlateSizes.place(key, "x", leastX, mostX, homeX)
    readonly property real plateX: inCorner ? thickness - 1 : wantX
    // pushed into the top-left corner: joined to the left frame as well
    // (MachinedPlate's corner), braced into it below
    readonly property bool inCorner: atTop && wantX < thickness + Tokens.s(40)
    readonly property var placing: atTop ? {
        axis: "x",
        edge: "top",
        // (in the corner its body is against the left frame, however near
        // to it that was asked for)
        at: inCorner ? leastX : wantX,
        from: leastX,
        to: mostX,
        home: homeX < thickness + Tokens.s(40) ? leastX : homeX,
        corner: inCorner,
        press: () => grabbed()
    } : {
        axis: "y",
        edge: "right",
        at: plateY,
        from: leastY,
        to: mostY,
        home: homeY,
        press: () => grabbed()
    }
    readonly property real brace: inCorner ? gusset : 0

    function open(): void {
        if (!available)
            return;
        isOpen = true;
        Stacking.raise(key);
        engage();
    }

    // `force`: close even when locked (its own shortcut, slot or IPC,
    // fullscreen)
    function close(force = false): void {
        if (locked && !force) {
            engaged = false;
            return;
        }
        locked = false;
        isOpen = false;
        stowed();
    }

    function toggle(): void {
        if (isOpen)
            close(true);
        else
            open();
    }

    function engage(): void {
        engaged = true;
        (keysTo ?? keys).forceActiveFocus();
    }

    // taken hold of to be moved: as a press on its plate
    function grabbed(): void {
        touched();
        engage();
    }

    Drive {
        target: root
        sound: root.sound
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        soundOut: "panel-out"
        soundIn: "panel-in"
        kick: kick
        axis: root.atTop ? "y" : "x"
        outward: root.atTop ? 1 : -1
    }

    Item {
        id: clipper

        x: root.atTop ? root.plateX : root.frameEdge + 1 - width
        y: root.atTop ? root.thickness - 1 : root.plateY
        // (a corner plate's window reaches a pixel into the left frame, over
        // its hairline: the frame leaves the line out where a window crosses it)
        width: root.atTop ? root.bodyWidth + root.gusset * (root.inCorner ? 1 : 2) + (root.inCorner ? 1 : 0) : (root.bodyWidth + 2) * root.reveal
        height: root.atTop ? (root.bodyHeight + root.brace + 2) * root.reveal : root.bodyHeight + root.gusset * 2
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: root.atTop ? (root.inCorner ? 1 : 0) : root.frameEdge - root.bodyWidth * root.reveal - clipper.x
            y: root.atTop ? 1 - root.bodyHeight * (1 - Math.min(1, root.reveal)) : 0
            width: root.atTop ? parent.width - x : root.bodyWidth
            height: root.atTop ? root.bodyHeight + root.brace : parent.height

            transform: Translate {
                id: kick
            }

            // keeps the frame's own column the frame's colour while the
            // plate knocks at its end stop (only over an opaque frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                x: root.atTop ? 0 : root.frameEdge - clipper.x - drawer.x - kick.x
                y: root.atTop ? -drawer.y - kick.y : 0
                width: root.atTop ? parent.width : 1
                height: root.atTop ? 1 : parent.height
                color: Colours.frame
            }

            // the left frame's hairline, where a corner plate joins it
            Rectangle {
                visible: root.inCorner && Colours.panelOpacity >= 1
                x: -1
                width: 1.5
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: root.atTop ? "top" : "right"
                corner: root.inCorner
                along: root.atTop ? root.bodyWidth : root.bodyHeight
                out: root.atTop ? root.bodyHeight : root.bodyWidth
                gusset: root.gusset
                cutStart: Tokens.s(18)
                cutEnd: Tokens.s(10)
                notchAt: 0.7
                accent: root.accent
            }

            // a click on the plate gives a locked one the keyboard back
            MouseArea {
                anchors.fill: parent
                onPressed: root.grabbed()
            }

            Column {
                id: content

                // (the window lays this module out mirrored, for the left
                // frame: what is read stays the right way round)
                transform: Scale {
                    origin.x: content.width / 2
                    xScale: root.mirrored ? -1 : 1
                }

                x: root.atTop ? (root.inCorner ? 0 : root.gusset) + root.gap : root.gap
                y: root.atTop ? root.gap : root.gusset + root.gap
                width: root.bodyWidth - root.gap * 2
                spacing: Tokens.s(10)

                Item {
                    id: headerRow

                    width: parent.width
                    height: Tokens.s(22)

                    Rectangle {
                        width: Tokens.s(3)
                        height: parent.height
                        color: root.accent
                    }
                    // the lock: a latching key that keeps the plate out
                    Key {
                        id: lockKey

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        width: Tokens.s(22)
                        height: Tokens.s(22)
                        cut: Tokens.s(4)
                        latch: true
                        lit: root.locked
                        icon: root.locked ? "lock" : "lock_open"
                        tip: root.locked ? "Let it go away again" : "Keep it out"
                        iconSize: 12
                        onClicked: {
                            root.locked = !root.locked;
                            root.engage();
                        }
                    }
                }
            }
        }
    }

    // the slot in the right frame (or the top) that brings it out
    FrameSlot {
        id: handle

        x: root.atTop ? root.slotX : root.width - width
        y: root.atTop ? 0 : Math.min(root.handleY, root.height - root.thickness - height - Tokens.s(8))
        thickness: root.thickness
        across: root.atTop
        // (the service bay has its key instead: border.tools "bay")
        on: root.available && root.slotted && root.thickness > 2 && !FrameTools.bay && FrameTools.has(root.tool)
        lamp: root.slotLamp
        lit: root.slotLit
        open: root.isOpen
        awake: root.edgeAwake
        flashing: root.slotFlashing
        onClicked: root.slotClicked()
    }
    // what the slot is, while the pointer is on it
    SlotTag {
        id: tag

        slot: handle
        icon: root.icon
        accent: root.accent
        suppressed: root.reveal > 0
        mirrored: root.mirrored
    }

    // has the keyboard while the plate is out: what is keyed goes on from
    // here to the tool's Keys on the drawer itself
    Item {
        id: keys

        focus: root.isOpen
    }
}
