// modules/assistant/AssistantPlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The assistant: a tall plate driven out of the right side of the frame,
// with Claude on it (AssistantPane.qml is what it shows: the two tabs, the
// conversation, the keys and the box to type in; services/Assistant.qml,
// through the Claude Code CLI and its sign-in). The same pane stands in a
// window of its own too (AssistantWindow.qml): the key in the plate's
// header sends it there.
//
// Opened with criticality:assistant, `ipc call assistant toggle` or the lit
// slot in the frame. Escape clears what is typed, then puts the plate away,
// and so does a click elsewhere. The lock key in the header keeps it out
// through both; a click elsewhere then only takes the keyboard away, and a
// click on the plate brings it back.
//
// The EDITOR key beside the tabs, or the slot half way down the free edge
// (`benchOut`), slides the text editor out from under the plate (the
// bench: modules/editor/EditorBench.qml, which the window lays beside
// this); it goes back in when the plate goes away.
Item {
    id: root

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
    property alias locked: pane.locked
    // it has the keyboard: always while unlocked, and while locked until
    // a click elsewhere
    property alias engaged: pane.engaged
    onEngagedChanged: keep()
    onLockedChanged: keep()
    // the screen it is on (the window says), and whether it has looked
    // for what the shell before it left (Assistant.plateKept): out when
    // the shell restarted, it is out again at once, as it was
    property string screenName: ""
    property bool settled: false

    function keep(): void {
        if (!settled)
            return;
        if (isOpen)
            Assistant.keepPlate({
                screen: screenName,
                tab: tab,
                locked: locked,
                engaged: engaged
            });
        else
            Assistant.dropPlate(screenName);
    }

    Component.onCompleted: {
        const was = Assistant.plateKept();
        if (was && was.screen === screenName && Config.assistant.enabled) {
            if (was.tab === "chat" || was.tab === "code")
                tab = was.tab;
            locked = was.locked === true;
            // (a locked plate without the keyboard doesn't take it)
            engaged = !locked || was.engaged === true;
            Assistant.check();
            drive.instant = true;
            isOpen = true;
            drive.instant = false;
            Stacking.raise("assistant");
            if (engaged)
                pane.focusEntry();
            Assistant.plateOut = was;
        }
        settled = true;
        keep();
    }
    readonly property bool wantsKeyboard: isOpen && (!locked || engaged)
    // the keys are in the box to type to Claude (the bench beside it lets
    // go of them then)
    readonly property bool typing: pane.typing
    // the editor's bench is out from under the free edge (EditorBench, in
    // the window beside this): the slot on that edge, or the window's own
    // requests; it goes back in when the plate goes away (not when a
    // locked plate only lets go of the keyboard)
    property bool benchOut: false
    // the bench's key and slot are on the plate (editor.bench)
    readonly property bool benchOn: Config.editor.enabled && Config.editor.bench
    // border.tools "dark": the pointer is against this edge of the frame
    // (the window says), which wakes the slot
    property bool edgeAwake: false
    // where the slot in the frame starts (the window sets it)
    property real handleY: height * 0.27
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: width - thickness

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    // wide enough for a line of prose and most lines of code, and never
    // more than half the screen
    readonly property real bodyWidth: Math.min(Tokens.s(Math.max(320, Config.assistant.width)), (width - thickness * 2) * 0.5) + gap * 2
    readonly property real bodyHeight: Math.max(Tokens.s(260), Math.min(Tokens.s(860), height - thickness * 2 - gusset * 2 - Tokens.s(48)))
    // level with its slot, as far as the frame allows
    readonly property real plateY: Math.max(thickness + Tokens.s(8), Math.min(height - thickness - Tokens.s(8) - bodyHeight - gusset * 2, handle.y + handle.height / 2 - bodyHeight / 2 - gusset))

    // "chat" or "code"
    property alias tab: pane.tab
    onTabChanged: keep()
    onIsOpenChanged: {
        if (!isOpen) {
            pane.sheet = "";
            benchOut = false;
        }
        keep();
    }

    function open(which = ""): void {
        if (!Config.assistant.enabled)
            return;
        if (which === "chat" || which === "code")
            tab = which;
        Assistant.check();
        isOpen = true;
        Stacking.raise("assistant");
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
    }

    function toggle(which = ""): void {
        if (isOpen && (which === "" || which === tab))
            close(true);
        else
            open(which);
    }

    // the bench out or back in, by its key or the edge slot alike; back in,
    // the keys go to the box to type in again (a press on the plate is
    // asking for it, locked or not)
    function toggleBench(): void {
        benchOut = !benchOut;
        if (!benchOut)
            engage();
    }

    function engage(): void {
        pane.engage();
    }

    // out into the window of its own, with the tab and what is typed: the
    // plate goes away
    function popOut(): void {
        Assistant.handOver("window", tab, pane.takeDraft());
        close(true);
        Assistant.summonWindow(false, tab);
    }

    Drive {
        id: drive

        target: root
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        soundOut: "panel-out"
        soundIn: "panel-in"
        kick: kick
        axis: "x"
        outward: -1
    }

    Item {
        id: clipper

        x: root.frameEdge + 1 - width
        y: root.plateY
        width: (root.bodyWidth + 2) * root.reveal
        height: root.bodyHeight + root.gusset * 2
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: root.frameEdge - root.bodyWidth * root.reveal - clipper.x
            width: root.bodyWidth
            height: parent.height

            transform: Translate {
                id: kick
            }

            // keeps the frame's own column the frame's colour while the
            // plate knocks at its end stop (only over an opaque frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                x: root.frameEdge - clipper.x - drawer.x - kick.x
                width: 1
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: "right"
                along: root.bodyHeight
                out: root.bodyWidth
                gusset: root.gusset
                cutStart: Tokens.s(18)
                cutEnd: Tokens.s(10)
                notchAt: 0.2
                accent: Colours.peach
            }

            // a click on the plate gives a locked assistant the keyboard back
            MouseArea {
                anchors.fill: parent
                onPressed: root.engage()
            }

            Item {
                id: content

                // (the window lays this module out mirrored, for the left
                // frame: what is read stays the right way round)
                transform: Scale {
                    origin.x: content.width / 2
                    xScale: root.mirrored ? -1 : 1
                }

                x: root.gap
                y: root.gusset + root.gap
                width: root.bodyWidth - root.gap * 2
                height: root.bodyHeight - root.gap * 2

                AssistantPane {
                    id: pane

                    anchors.fill: parent
                    place: "plate"
                    shown: root.isOpen
                    benchOn: root.benchOn
                    benchOut: root.benchOut
                    onBenchToggled: root.toggleBench()
                    onDismissed: root.close()
                    onPopRequested: root.popOut()
                }
            }

            // the slot on the free edge that slides the editor out from
            // under it (the bench: modules/editor/EditorBench.qml), and back;
            // lit while it is out. Over the plate's own click, which would
            // take the keys to the box to type in.
            FrameSlot {
                id: benchSlot

                objectName: "benchSlot"
                x: Tokens.s(2)
                y: root.gusset + root.bodyHeight / 2 - height / 2
                height: on ? Tokens.s(72) : 0
                thickness: Tokens.s(10)
                on: root.benchOn
                lamp: Colours.coolant
                // (dark: lit softly while the plate is out, which is when it
                // is there at all. Unlit at rest as the frame's own slots
                // are, it was a strip nobody could find.)
                awake: true
                lit: root.benchOut
                open: root.benchOut
                onClicked: root.toggleBench()
            }
        }
    }

    // the slot in the right frame that brings it out: lit teal while a
    // reply is coming (or agents work on), flashing while leave is asked,
    // and orange while the plate is out or a finished reply waits to be
    // read, steadily (dark too)
    FrameSlot {
        id: handle

        x: root.width - width
        y: Math.max(root.thickness + Tokens.s(8), Math.min(root.handleY, root.height - root.thickness - height - Tokens.s(8)))
        thickness: root.thickness
        // (the service bay has its key instead: border.tools "bay")
        on: Config.assistant.enabled && Config.assistant.handle && root.thickness > 2 && !FrameTools.bay
        lamp: Assistant.asking ? Colours.accent : root.isOpen || Assistant.unseen ? Colours.peach : Colours.coolant
        lit: root.isOpen || Assistant.busy || Assistant.agentsRunning > 0 || Assistant.lingering || Assistant.unseen
        open: root.isOpen
        // dark: waiting for leave is a steady light, not a flashing one;
        // so is a reply waiting to be read
        caution: Assistant.asking || Assistant.unseen
        awake: root.edgeAwake
        flashing: Assistant.asking && !root.isOpen && !FrameTools.dark
        // (onto the tab that wants looking at)
        onClicked: ShellState.assistantRequested(true, Assistant.wanted)
    }
    // what the slot is, while the pointer is on it
    SlotTag {
        id: tag

        slot: handle
        icon: "forum"
        accent: handle.lamp
        suppressed: root.reveal > 0
        mirrored: root.mirrored
    }
}
