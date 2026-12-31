// modules/notifications/Log.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.config
import qs.services
import qs.components

// The event log: a tall plate driven out of the top right corner of the
// frame, joined to the top edge as well as the side, with every notification on record, newest first, a SILENCE key that holds
// the popups back (critical ones still come) and CLEAR ALL. Opening it marks
// everything read. Opened with criticality:sidebar, `ipc call notifs
// toggle`, the bar's notification lamp or the lit slot at the top of the
// right frame; Escape or a click elsewhere puts it away.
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
    // border.tools "dark": the pointer is against this edge of the frame
    // (the window says), which wakes the slot
    property bool edgeAwake: false
    // where the slot in the frame starts: just under the top corner
    property real handleY: thickness + gusset + Tokens.s(10)
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real margin: Tokens.s(20)
    readonly property real frameEdge: width - thickness

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    // notifications.logWidth wide and as tall as the frame, unless the
    // operator dragged its free edge or its foot (the frame's grips,
    // through its `sizing`; kept in PlateSizes). Never narrower than 300
    // units or wider than half the screen, nor shorter than 200
    readonly property real widest: Math.max(Tokens.s(300), (width - thickness * 2) * 0.5)
    readonly property real tallest: Math.max(Tokens.s(200), height - thickness * 2 - gusset - margin)
    readonly property real bodyWidth: Math.max(Tokens.s(300), Math.min(PlateSizes.width("log", Tokens.s(Math.max(300, Config.notifications.logWidth))), widest)) + gap * 2
    readonly property real bodyHeight: Math.max(Tokens.s(200), Math.min(PlateSizes.height("log", tallest), tallest))
    // A width set in the settings after one was dragged is the newer
    // word: the dragged one is let go, or the setting would do nothing
    Connections {
        target: Config.notifications

        function onLogWidthChanged(): void {
            PlateSizes.reset("log", "w");
        }
    }
    // for the frame's grips (its `sizing` in ShellPlates): the free edge
    // gives the width, the foot the height (its top stays in the corner).
    // The body lies past the corner's gusset at the top and the one into
    // the frame at its foot
    readonly property var sizing: ({
            box: clipper,
            margins: {
                left: gusset + 1,
                top: gusset + 1,
                right: 1,
                bottom: gusset
            },
            edges: {
                left: 1,
                bottom: 1
            },
            width: bodyWidth - gap * 2,
            height: bodyHeight,
            least: [Tokens.s(300), Tokens.s(200)],
            most: [widest, tallest]
        })
    // how far it reaches along the top frame: the body and its gusset
    readonly property real reach: bodyWidth + gusset

    property real now: Date.now()

    function open(): void {
        if (!Notifs.serving)
            return;
        now = Date.now();
        isOpen = true;
        Stacking.raise("log");
        keys.forceActiveFocus();
    }

    function close(): void {
        isOpen = false;
    }

    function toggle(): void {
        if (isOpen)
            close();
        else
            open();
    }

    onIsOpenChanged: Notifs.logOpen = isOpen

    Drive {
        target: root
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        // it opens as the bar's popouts do
        soundOut: "glitch"
        soundOutGain: 0.7
        kick: kick
        axis: "x"
        outward: -1
    }

    Timer {
        running: root.reveal > 0
        interval: 30000
        repeat: true
        onTriggered: root.now = Date.now()
    }

    Item {
        id: clipper

        x: root.frameEdge + 1 - width
        // (from a pixel inside the top frame: the frame's hairline stops
        // across it)
        y: root.thickness - 1
        width: (root.reach + 2) * root.reveal
        height: root.bodyHeight + root.gusset + 1
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: root.frameEdge - root.reach * root.reveal - clipper.x
            y: 1
            width: root.reach
            height: parent.height - 1

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                x: root.reach - 0.25
                width: 1.5
                height: parent.height
                color: Colours.frame
            }
            // and keeps the frame's own column the frame's colour while the
            // plate moves: its knock at the end stop would otherwise push
            // the plate's edge into the frame for an instant (a grey strip)
            // (only over an opaque frame: on a see-through one it would
            // darken that column for good)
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
                corner: true
                cutEnd: Tokens.s(12)
                notchAt: 0.3
                accent: Colours.hazard
            }

            Item {
                id: content

                // (the window lays this module out mirrored, for the left
                // frame: what is read stays the right way round)
                transform: Scale {
                    origin.x: content.width / 2
                    xScale: root.mirrored ? -1 : 1
                }

                x: root.gusset + root.gap
                y: root.gap
                width: root.bodyWidth - root.gap * 2
                height: root.bodyHeight - root.gap * 2

                // EVENT LOG ............................ 12 EVENTS
                Item {
                    id: header

                    width: parent.width
                    height: Tokens.s(20)

                    Rectangle {
                        width: Tokens.s(3)
                        height: parent.height
                        color: Colours.hazard
                    }
                    Txt {
                        x: Tokens.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "EVENT LOG"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: Notifs.history.count === 1 ? "1 EVENT" : Notifs.history.count + " EVENTS"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Row {
                    id: switches

                    y: header.height + Tokens.s(10)
                    width: parent.width
                    spacing: Tokens.s(8)

                    Key {
                        width: (parent.width - parent.spacing) / 2
                        height: Tokens.s(34)
                        text: Notifs.silenced ? "SILENCED" : "SILENCE"
                        fontSize: Tokens.font.tiny
                        latch: true
                        led: true
                        lit: Notifs.silenced
                        lamp: Colours.hazard
                        onClicked: Notifs.setSilenced(!Notifs.silenced)
                    }
                    Key {
                        width: (parent.width - parent.spacing) / 2
                        height: Tokens.s(34)
                        text: "CLEAR ALL"
                        fontSize: Tokens.font.tiny
                        enabled: Notifs.history.count > 0
                        onClicked: Notifs.clear()
                    }
                }

                Item {
                    id: listBox

                    y: switches.y + switches.height + Tokens.s(12)
                    width: parent.width
                    height: parent.height - y

                    ListView {
                        id: list

                        anchors.fill: parent
                        clip: true
                        spacing: Tokens.s(8)
                        boundsBehavior: Flickable.StopAtBounds
                        // (a model: a new event is a row inserted, and only
                        // the cards in view are made, then handed on as the
                        // log scrolls)
                        model: Notifs.history
                        reuseItems: true

                        // (`entry` is the model's role)
                        delegate: Card {
                            id: card

                            // (its row: -1 once out of the record)
                            required property int index

                            // set aside to be handed on: the list only
                            // culls it, so it is hidden here too (a search
                            // of what is on show would find it otherwise)
                            property bool pooled: false

                            visible: !pooled
                            width: list.width - Tokens.s(6)
                            now: root.now

                            ListView.onPooled: card.pooled = true
                            // handed on after its own was swiped or slid
                            // away, a card starts in place
                            ListView.onReused: {
                                card.pooled = false;
                                card.x = 0;
                                card.reset();
                            }
                        }

                        remove: Transition {
                            NumberAnimation {
                                property: "x"
                                to: list.width
                                duration: Tokens.anim.retract
                                easing.type: Easing.InCubic
                            }
                        }
                        displaced: Transition {
                            NumberAnimation {
                                property: "y"
                                duration: Tokens.anim.normal
                                easing.type: Easing.OutCubic
                            }
                        }

                        Coast {
                            target: list
                        }
                    }

                    // how far down the log you are
                    Rectangle {
                        visible: list.contentHeight > list.height
                        x: parent.width - 2
                        y: list.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(Tokens.s(12), list.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.hazard, 0.6)
                    }

                    Column {
                        anchors.centerIn: parent
                        visible: Notifs.history.count === 0
                        spacing: Tokens.s(10)

                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Notifs.silenced ? "notifications_off" : "notifications"
                            size: 40
                            color: Colours.surface2
                        }
                        Txt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "NO EVENTS ON RECORD"
                            label: true
                            font.pixelSize: Tokens.font.small
                            color: Colours.engraving
                        }
                        Txt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "ALL SYSTEMS NOMINAL"
                            label: true
                            font.pixelSize: Tokens.font.tiny
                            color: Colours.surface2
                        }
                    }
                }
            }
        }
    }

    // the slot in the right frame that brings it out: amber while some wait
    // unread, flashing red for a critical one, dim otherwise
    FrameSlot {
        id: handle

        x: root.width - width
        y: Math.min(root.handleY, root.height - root.thickness - height - Tokens.s(8))
        thickness: root.thickness
        // (the service bay has its key instead: border.tools "bay")
        on: Config.notifications.handle && Notifs.serving && root.thickness > 2 && !FrameTools.bay && FrameTools.has("log")
        lamp: Notifs.alarm ? Colours.accent : Colours.hazard
        lit: root.isOpen || Notifs.unread > 0
        open: root.isOpen
        awake: root.edgeAwake
        flashing: Notifs.alarm
        onClicked: ShellState.logRequested(true)
    }
    // what the slot is, while the pointer is on it
    SlotTag {
        id: tag

        slot: handle
        icon: "receipt_long"
        accent: handle.lamp
        suppressed: root.reveal > 0
        mirrored: root.mirrored
    }

    Item {
        id: keys

        focus: root.isOpen
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape)
                root.close();
            else if (event.key === Qt.Key_Delete && Notifs.history.count > 0)
                Notifs.clear();
            else
                return;
            event.accepted = true;
        }
    }
}
