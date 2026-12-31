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
// A touchpad pinch over it magnifies what is on it about the pointer, as
// in the window (components/PinchLens.qml): the plate itself stays as it
// is, and it comes out at life size the next time.
//
// The editor's key left of the tabs (`benchOut`) slides the text editor out
// from under the plate (the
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
            // (a code tab closed since: the pane goes to the first, once
            // the conversations are read)
            if (Assistant.tabFor(was.tab) !== "")
                tab = Assistant.tabFor(was.tab);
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
    // the window beside this): the editor's key, or the window's own
    // requests; it goes back in when the plate goes away (not when a
    // locked plate only lets go of the keyboard)
    property bool benchOut: false
    // the bench's key is on the plate (editor.bench)
    readonly property bool benchOn: Config.editor.enabled && Config.editor.bench
    // border.tools "dark": the pointer is against this edge of the frame
    // (the window says), which wakes the slot
    property bool edgeAwake: false
    // where the slot in the frame starts (the window sets it)
    property real handleY: height * 0.27
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    // (from the plate's edge: its bezel and some room inside it)
    readonly property real gap: bezel + Tokens.s(10)
    // the steel round the plate, and round the bench beside it
    readonly property real bezel: Tokens.s(8)
    readonly property real frameEdge: width - thickness

    // what is on it, the pinch's lens over that and the pinch: for the
    // rig, by the names an app window has them under
    readonly property Item zoomStage: stage
    readonly property PinchLens lens: glass
    readonly property PinchHandler pinch: pincher

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    // (away, not on its way: it would jump as it goes)
    onRevealChanged: if (reveal <= 0)
        glass.reset()
    // wide enough for a line of prose and most lines of code, and never
    // more than half the screen; dragged wider or narrower (its free
    // edge, the frame's grips), as the operator left it (PlateSizes)
    readonly property real widest: Math.max(Tokens.s(320), (width - thickness * 2) * 0.5)
    readonly property real tallest: Math.max(Tokens.s(260), height - thickness * 2 - gusset * 2 - Tokens.s(48))
    readonly property real bodyWidth: Math.max(Tokens.s(320), Math.min(PlateSizes.width("assistant", Tokens.s(Math.max(320, Config.assistant.width))), widest)) + gap * 2
    readonly property real bodyHeight: Math.max(Tokens.s(260), Math.min(PlateSizes.height("assistant", Math.min(Tokens.s(860), tallest)), tallest))
    // A width set in the settings after one was dragged is the newer
    // word: the dragged one is let go, or the setting would do nothing
    Connections {
        target: Config.assistant

        function onWidthChanged(): void {
            PlateSizes.reset("assistant", "w");
        }
    }
    // for the frame's grips (its `sizing` in ShellPlates): the free edge
    // gives the width, top and bottom the height (both edges move, as the
    // plate stays level with its slot)
    readonly property var sizing: ({
            box: clipper,
            inset: gusset,
            edges: {
                left: 1,
                top: 2,
                bottom: 2
            },
            width: bodyWidth - gap * 2,
            height: bodyHeight,
            least: [Tokens.s(320), Tokens.s(260)],
            most: [widest, tallest]
        })
    // by itself, level with its slot; dragged along the frame, where the
    // operator left it (the frame's mover, through its `placing`; kept in
    // PlateSizes); either way as far as the frame allows
    // (a dragged one clear of its cut corners)
    readonly property real homeY: Math.max(thickness + Tokens.s(8), Math.min(height - thickness - Tokens.s(8) - bodyHeight - gusset * 2, handle.y + handle.height / 2 - bodyHeight / 2 - gusset))
    readonly property real endGap: PlateSizes.endGap(height - thickness * 2 - bodyHeight - gusset * 2, Tokens.s(8))
    readonly property real leastY: Math.min(homeY, thickness + endGap)
    readonly property real mostY: Math.max(homeY, height - thickness - endGap - bodyHeight - gusset * 2)
    readonly property real plateY: PlateSizes.place("assistant", "y", leastY, mostY, homeY)
    readonly property var placing: ({
            axis: "y",
            edge: "right",
            at: plateY,
            from: leastY,
            to: mostY,
            home: homeY,
            press: () => engage()
        })

    // a tab's key: "chat", "code", "codeb" ...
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
        if (Assistant.tabFor(which) !== "")
            tab = Assistant.tabFor(which);
        else if (!isOpen)
            // (the tab last on show, here, in the window or before the shell restarted)
            tab = Assistant.lastTab;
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

    // the bench out or back in, by its key; back in,
    // the keys go to the box to type in again (a press on the plate is
    // asking for it, locked or not). The editor in a process of its own
    // can't come out here: its window
    function toggleBench(): void {
        if (Procedures.apart) {
            Procedures.toggle();
            return;
        }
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
        pane.noteReading();
        Assistant.handOver("window", tab, pane.takeDraft(), pane.takeOtherDrafts());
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
                bezel: root.bezel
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

                PinchLens {
                    id: glass

                    anchors.fill: parent
                    framed: true
                }

                // laid out at the plate's size whatever the pinch is at
                Item {
                    id: stage

                    // (how text on it knows that it is magnified)
                    readonly property PinchLens framedLens: glass

                    parent: glass.pane
                    x: glass.shiftX
                    y: glass.shiftY
                    width: glass.width
                    height: glass.height
                    scale: glass.power
                    transformOrigin: Item.TopLeft

                    // (about the pointer, whose place is told in the frame's
                    // window: the lens is a part of it, and stands still)
                    PinchHandler {
                        id: pincher

                        target: null
                        onActiveChanged: if (!active)
                            glass.settle()
                        onScaleChanged: delta => {
                            glass.by(delta, glass.mapFromItem(null, centroid.scenePosition));
                            readout.show();
                        }
                    }
                    // Ctrl+0 ends it, as in the window
                    Keys.onPressed: e => {
                        if (!glass.on || e.key !== Qt.Key_0 || (e.modifiers & ~Qt.KeypadModifier) !== Qt.ControlModifier)
                            return;
                        e.accepted = true;
                        glass.reset();
                        readout.show();
                    }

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

                ZoomReadout {
                    id: readout

                    zoom: glass.power
                    held: pincher.active
                }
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
        on: Config.assistant.enabled && Config.assistant.handle && root.thickness > 2 && !FrameTools.bay && FrameTools.has("assistant")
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
