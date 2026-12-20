// modules/apps/Apparatus.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The apparatus rack: every one of the shell's own apps and instruments as
// a big key on a plate driven up out of the bottom frame near the left
// corner, on the other side of the launcher from the control panel. Touch
// the bottom edge under it to bring it up (as the control panel does);
// opened by its shortcut or IPC it stays up, with the keyboard: type to
// pick out keys by name, arrows move between them, Enter starts one,
// Escape or a click elsewhere puts it away.
//   crit-shell ipc call apps toggle | open | close
// A key puts the rack away and opens its app the way the app's own
// shortcut or IPC does (ShellState and the services).
Item {
    id: root

    required property real thickness
    // The bar is on this edge (bar.side): the hover strip lies along its
    // inner edge, which the pointer crosses on its way to the bar's items,
    // so it opens only once the pointer rests there (`dwell` ms).
    property bool underBar: false
    readonly property int dwell: 350
    // No plate of its own: under a bottom bar the launcher takes this
    // corner, and the rack is its APPARATUS tab instead.
    property bool docked: false
    readonly property bool on: Config.apps.enabled && !docked
    required property real leftEdge
    // where the launcher's strip of bottom edge starts: this one's own
    // strip stops short of it, so the two never share the edge
    property real limitX: width

    property bool isOpen: false
    property bool pinned: false
    readonly property alias hitbox: clipper
    readonly property alias trigger: trigger
    readonly property bool triggerHovered: triggerHover.hovered
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: height - thickness
    // the plate's left end, in from the corner (the control panel's
    // `rightX`, mirrored)
    readonly property real leftX: leftEdge + gusset + Tokens.s(28)

    // 0 in the frame .. 1 up; driven by `Drive`, never bound
    property real reveal: 0
    readonly property real bodyWidth: keys.gridWidth + gap * 2
    // the title line, the keys (or the line saying none were found) and
    // the margins; no taller than the screen leaves above the frame
    readonly property real keysHeight: keys.implicitHeight
    readonly property real bodyHeight: Math.min(head.height + Tokens.s(10) + keysHeight + gap * 2, frameEdge - Tokens.s(24))

    // the keys, five to a row
    readonly property int columns: 5

    // the key picked by the keyboard, in `shown`
    property alias current: keys.current
    property string query: ""

    // the apps, the ones the line finds, and how to start them
    readonly property AppRack rack: AppRack {
        query: root.query
    }
    readonly property var apps: rack.apps
    readonly property var shown: rack.shown

    function open(pin: bool): void {
        if (!root.on)
            return;
        closeTimer.stop();
        isOpen = true;
        if (pin) {
            pinned = true;
            search.forceActiveFocus();
        }
    }

    function close(): void {
        closeTimer.stop();
        pinned = false;
        isOpen = false;
        query = "";
        search.text = "";
        current = 0;
    }

    function toggle(): void {
        if (isOpen)
            close();
        else
            open(true);
    }

    function move(dx: int, dy: int): void {
        keys.move(dx, dy);
    }

    // put the rack away and start an app
    function launch(key: string): void {
        close();
        rack.launch(key);
    }

    Drive {
        target: root
        sound: "controls"
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        // the control panel's pair of sounds: it's the same kind of plate
        soundOut: "panel-out"
        soundIn: "panel-in"
        kick: kick
        axis: "y"
        outward: -1
    }

    Timer {
        id: closeTimer

        interval: 300
        onTriggered: if (!root.pinned && !triggerHover.hovered && !plateHover.hovered)
            root.close()
    }


    // ---- where it lives: a mark in the bottom frame ----
    Rectangle {
        x: root.leftX + root.bodyWidth / 2 - width / 2
        y: root.height - root.thickness / 2 - height / 2
        width: Tokens.s(34)
        height: 2
        visible: root.on && root.thickness > 2
        color: Colours.overlay0
        opacity: 0.7
    }

    // the strip of bottom frame that brings it up, short of the launcher's
    Item {
        id: trigger

        readonly property real want: Math.max(Tokens.s(160), root.bodyWidth * 0.6)

        x: Math.max(root.leftEdge, root.leftX + root.bodyWidth / 2 - want / 2)
        y: root.height - height
        // zero-sized when off, so the input mask lets the edge through
        width: visible ? Math.max(0, Math.min(root.leftX + root.bodyWidth / 2 + want / 2, root.limitX - Tokens.s(8)) - x) : 0
        height: visible ? Math.max(Tokens.s(4), root.thickness) : 0
        visible: root.on && Config.apps.showOnHover && root.thickness > 0

        HoverHandler {
            id: triggerHover

            onHoveredChanged: {
                if (hovered && root.underBar) {
                    dwellTimer.restart();
                } else if (hovered) {
                    root.open(false);
                } else {
                    dwellTimer.stop();
                    if (!root.pinned)
                        closeTimer.restart();
                }
            }
        }
    }

    Timer {
        id: dwellTimer

        interval: root.dwell
        onTriggered: if (triggerHover.hovered)
            root.open(false)
    }

    Item {
        id: clipper

        x: root.leftX - root.gusset - 1
        width: root.bodyWidth + root.gusset * 2 + 2
        height: (root.bodyHeight + 2) * root.reveal
        y: root.frameEdge + 1 - height
        clip: true
        visible: root.reveal > 0

        HoverHandler {
            id: plateHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!root.pinned)
                    closeTimer.restart();
            }
        }

        Item {
            id: drawer

            x: 1
            // its frame side stays on the frame edge; the rest slides up
            y: root.frameEdge - root.bodyHeight * root.reveal - clipper.y
            width: root.bodyWidth + root.gusset * 2
            height: root.bodyHeight

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it, and keeps
            // the frame's own row its colour through the knock (as the
            // control panel does; only over an opaque frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                y: root.bodyHeight - 0.25
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                y: root.frameEdge - clipper.y - drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            MachinedPlate {
                edge: "bottom"
                along: root.bodyWidth
                out: root.bodyHeight
                gusset: root.gusset
                cutStart: Tokens.s(22)
                cutEnd: Tokens.s(12)
                notchAt: 0.3
                accent: Colours.hazard
            }

            Item {
                x: root.gusset + root.gap
                y: root.gap
                width: keys.gridWidth
                height: root.bodyHeight - root.gap * 2

                // the title and the search line
                Item {
                    id: head

                    width: keys.gridWidth
                    height: Math.max(title.implicitHeight, Tokens.s(34), search.implicitHeight + Tokens.s(12))

                    Row {
                        id: title

                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s(8)

                        Txt {
                            text: "APPARATUS"
                            label: true
                            color: Colours.text
                            font.letterSpacing: Tokens.font.trackingWide
                        }
                        Txt {
                            text: root.shown.length + " UNITS"
                            label: true
                            color: Colours.engraving
                        }
                    }

                    Item {
                        id: field

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(Tokens.s(120), parent.width - title.width - Tokens.s(16))
                        height: parent.height

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.s(6)
                            br: Tokens.s(6)
                            color: Colours.frame
                            borderColor: search.activeFocus ? Colours.alpha(Colours.hazard, 0.6) : Colours.edgeStrong
                        }

                        Txt {
                            id: prompt

                            x: Tokens.s(10)
                            anchors.verticalCenter: parent.verticalCenter
                            text: ">"
                            color: Colours.hazard
                            font.weight: Font.Bold
                        }

                        TextInput {
                            TextScroll {}
                            id: search

                            anchors.left: prompt.right
                            anchors.leftMargin: Tokens.s(8)
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(10)
                            anchors.verticalCenter: parent.verticalCenter
                            color: Colours.bright
                            selectionColor: Colours.alpha(Colours.hazard, 0.4)
                            selectedTextColor: Colours.bright
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                            clip: true
                            onTextChanged: {
                                root.query = text;
                                root.current = 0;
                            }

                            Keys.onPressed: event => {
                                const ctrl = event.modifiers & Qt.ControlModifier;
                                if (event.key === Qt.Key_Escape)
                                    root.close();
                                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    const a = root.shown[root.current];
                                    if (a)
                                        root.launch(a.key);
                                } else if (event.key === Qt.Key_Right && (search.cursorPosition === search.text.length) || (ctrl && event.key === Qt.Key_L))
                                    root.move(1, 0);
                                else if (event.key === Qt.Key_Left && search.cursorPosition === 0 || (ctrl && event.key === Qt.Key_H))
                                    root.move(-1, 0);
                                else if (event.key === Qt.Key_Down || (ctrl && (event.key === Qt.Key_J || event.key === Qt.Key_N)))
                                    root.move(0, 1);
                                else if (event.key === Qt.Key_Up || (ctrl && (event.key === Qt.Key_K || event.key === Qt.Key_P)))
                                    root.move(0, -1);
                                else if (event.key === Qt.Key_Tab)
                                    root.move(1, 0);
                                else if (event.key === Qt.Key_Backtab)
                                    root.move(-1, 0);
                                else
                                    return;
                                event.accepted = true;
                            }

                            Txt {
                                visible: search.text.length === 0
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                elide: Text.ElideRight
                                text: root.pinned ? "TYPE TO FIND" : "CLICK TO FIND"
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                        }

                        // opened by the edge, the rack hasn't the keyboard:
                        // a click on the line takes it
                        MouseArea {
                            anchors.fill: parent
                            visible: !root.pinned
                            cursorShape: Qt.IBeamCursor
                            onClicked: root.open(true)
                        }
                    }
                }

                RackKeys {
                    id: keys

                    y: head.height + Tokens.s(10)
                    width: keys.gridWidth
                    height: Math.max(0, parent.height - y)
                    rack: root.rack
                    columns: root.columns
                    showPick: root.pinned
                    onLaunched: key => root.launch(key)
                }
            }
        }
    }
}
