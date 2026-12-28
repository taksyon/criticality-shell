// modules/apps/Apparatus.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The apparatus rack: every one of the shell's own apps and instruments as
// a big key on a plate driven out of a corner of the frame. Like the
// control panel it lives in a hot corner with no mark (`fromTop`,
// `atRight`: the window picks the corner from bar.side): the pointer in the
// corner brings it out, a finger's stroke in from there or a tap too;
// opened by its shortcut or IPC it stays up, with the keyboard: type to
// pick out keys by name, arrows move between them, Enter starts one,
// Escape or a click elsewhere puts it away.
//   crit-shell ipc call apps toggle | open | close
// A key puts the rack away and opens its app the way the app's own
// shortcut or IPC does (ShellState and the services).
// The lock key in the title line keeps it out: a key started leaves it
// there with a fresh line, for the next one; Escape, a click elsewhere and
// another plate coming out only take the keyboard away, and a click on its
// line brings it back. Its own shortcut, IPC, a stroke back toward the
// frame and a fullscreen window still put it away (and unlock it).
Item {
    id: root

    // a small key of the title line: an icon, and a legend when it has one;
    // `lit` while what it sets is on
    component HeadKey: Item {
        id: key

        property string icon
        property string text
        property string trailing
        property bool lit: false
        property real textWidth: 0

        signal clicked

        anchors.verticalCenter: parent.verticalCenter
        width: inner.implicitWidth + Tokens.s(16)
        height: Math.min(parent.height, Math.max(Tokens.s(28), inner.implicitHeight + Tokens.s(10)))

        CutBox {
            anchors.fill: parent
            tl: Tokens.s(5)
            br: Tokens.s(5)
            color: key.lit ? Colours.lampFill(Colours.hazard) : keyMouse.containsMouse ? Colours.plateRaised : Colours.frame
            borderColor: key.lit ? Colours.alpha(Colours.hazard, 0.7) : keyMouse.containsMouse ? Colours.edgeStrong : Colours.edge
        }
        Row {
            id: inner

            anchors.centerIn: parent
            spacing: Tokens.s(6)

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                text: key.icon
                size: 16
                fill: key.lit ? 1 : 0
                color: key.lit ? Colours.hazard : keyMouse.containsMouse ? Colours.bright : Colours.label
            }
            Txt {
                visible: key.text.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(key.textWidth, implicitWidth)
                text: key.text
                label: true
                font.pixelSize: Tokens.font.tiny
                font.weight: Font.Bold
                color: key.lit || keyMouse.containsMouse ? Colours.bright : Colours.label
            }
            Icon {
                visible: key.trailing.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: key.trailing
                size: 16
                color: Colours.label
            }
        }
        MouseArea {
            id: keyMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // (a flat key, which only lights: no tick as it is let go)
            onPressed: Sounds.play("key-down")
            onClicked: key.clicked()
        }
    }

    required property real thickness
    // its corner: driven down out of the top frame rather than up out of
    // the bottom, in the right corner or the left
    property bool fromTop: false
    property bool atRight: false
    readonly property bool on: Config.apps.enabled

    property bool isOpen: false
    property bool pinned: false
    // Held out while the pointer is on what lies over its side frame
    // beside the plate (the service bay's edge, and its rail once out:
    // ContentWindow), as it is on its own corner: the bay's rail comes out
    // over the plate and the plate stays. Leaving that, it goes as from
    // its corner.
    property bool edgeHeld: false
    onEdgeHeldChanged: if (!edgeHeld && isOpen && !pinned)
        closeTimer.restart()
    // held out by the lock key
    property bool locked: false
    readonly property alias hitbox: clipper
    // a stroke on the plate back toward the frame puts it away, unless its
    // keys would scroll that way instead (ContentWindow)
    readonly property bool canStow: fromTop ? keys.atEnd : keys.atStart
    // the hot corner's legs, in the top or bottom frame and the side frame
    readonly property alias trigger: corner.along
    readonly property alias triggerSide: corner.side
    readonly property bool triggerHovered: corner.hovered
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: height - thickness
    // in the corner: no gusset at the side frame, one bracing it into the
    // side frame instead, so much more plate across the edge it comes out of
    readonly property real brace: gusset

    // 0 in the frame .. 1 up; driven by `Drive`, never bound
    property real reveal: 0
    readonly property real bodyWidth: keys.gridWidth + gap * 2
    // the title line, the keys (or the line saying none were found) and
    // the margins; no taller than the screen leaves above the frame
    readonly property real keysHeight: keys.implicitHeight
    readonly property real bodyHeight: Math.min(head.height + Tokens.s(10) + keysHeight + gap * 2, height - thickness * 2 - brace - Tokens.s(24))

    // the keys, five to a row
    readonly property int columns: 5

    // the key picked by the keyboard, in `shown`
    property alias current: keys.current
    property string query: ""
    // the drop-down of orders is down
    property bool sortOpen: false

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
        Stacking.raise("apps");
        if (pin) {
            pinned = true;
            search.forceActiveFocus();
        }
    }

    // `force`: put it away even when locked (its own shortcut, IPC, a
    // stroke back, fullscreen); otherwise a locked rack only lets go of
    // the keyboard
    function close(force = false): void {
        closeTimer.stop();
        sortOpen = false;
        if (locked && !force) {
            pinned = false;
            return;
        }
        locked = false;
        pinned = false;
        isOpen = false;
        query = "";
        search.text = "";
        current = 0;
    }

    function toggle(): void {
        if (isOpen)
            close(true);
        else
            open(true);
    }

    function move(dx: int, dy: int): void {
        keys.move(dx, dy);
    }

    // put the rack away and start an app
    // (locked, it stays, with a fresh line)
    function launch(key: string): void {
        if (locked) {
            sortOpen = false;
            search.text = "";
            current = 0;
        } else {
            close();
        }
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
        outward: root.fromTop ? 1 : -1
    }

    Timer {
        id: closeTimer

        interval: 300
        onTriggered: if (!root.pinned && !root.locked && !root.edgeHeld && !corner.hovered && !plateHover.hovered)
            root.close()
    }

    // ---- where it lives: a corner, unmarked ----
    CornerTrigger {
        id: corner

        thickness: root.thickness
        fromTop: root.fromTop
        atRight: root.atRight
        // out, the frame the plate stands on is its own as far as it goes
        alongReach: root.isOpen ? root.thickness + root.bodyWidth + root.gusset : 0
        sideReach: root.isOpen ? root.thickness + root.bodyHeight + root.brace : 0
        on: root.on && Config.apps.showOnHover && root.thickness > 0

        onHoveredChanged: {
            if (hovered) {
                root.open(false);
            } else if (!root.pinned) {
                closeTimer.restart();
            }
        }
    }

    Item {
        id: clipper

        // from a pixel inside the side frame: its hairline stops across it
        x: root.atRight ? root.width - root.thickness + 1 - width : root.thickness - 1
        width: root.bodyWidth + root.gusset + 2
        height: (root.bodyHeight + root.brace + 2) * root.reveal
        y: root.fromTop ? root.thickness - 1 : root.frameEdge + 1 - height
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
            // its frame side stays on the frame edge; the rest slides out
            y: root.fromTop ? 1 - (root.bodyHeight + root.brace) * (1 - Math.min(1, root.reveal)) : root.frameEdge - (root.bodyHeight + root.brace) * root.reveal - clipper.y
            width: root.bodyWidth + root.gusset
            height: root.bodyHeight + root.brace

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it, and keeps
            // the frame's own row its colour through the knock (as the
            // control panel does; only over an opaque frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                y: root.fromTop ? -1 : drawer.height - 0.25
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                y: root.fromTop ? -drawer.y - kick.y : root.frameEdge - clipper.y - drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            // and the side frame's hairline, where the plate joins it
            Rectangle {
                visible: Colours.panelOpacity >= 1
                x: root.atRight ? drawer.width - 0.5 : -1
                width: 1.5
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: root.fromTop ? "top" : "bottom"
                corner: true
                reversed: root.atRight
                along: root.bodyWidth
                out: root.bodyHeight
                gusset: root.gusset
                cutStart: Tokens.s(22)
                cutEnd: Tokens.s(12)
                notchAt: 0.3
                accent: Colours.hazard
            }

            Item {
                // clear of the far end's gusset, and of the brace under a
                // plate from the bottom
                x: (root.atRight ? root.gusset : 0) + root.gap
                y: root.gap + (root.fromTop ? 0 : root.brace)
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
                        anchors.rightMargin: tools.width + Tokens.s(8)
                        width: Math.max(Tokens.s(120), parent.width - title.width - tools.width - Tokens.s(24))
                        height: parent.height

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.s(6)
                            br: Tokens.s(6)
                            color: Colours.frame
                            borderColor: search.activeFocus ? Colours.alpha(Colours.hazard, 0.6) : Colours.edgeStrong
                        }

                        TextReach {
                            field: search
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
                            id: search
                            TextScroll {}

                            Keys.forwardTo: [searchVim]

                            VimField {
                                id: searchVim

                                out: root.isOpen
                                // (Escape puts the order's menu away, the first time)
                                passEscape: root.sortOpen
                            }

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
                                if (event.key === Qt.Key_Escape) {
                                    if (root.sortOpen)
                                        root.sortOpen = false;
                                    else
                                        root.close();
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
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
                                else if (ctrl && event.key === Qt.Key_S) {
                                    RackState.cycleSort();
                                    root.current = 0;
                                } else if (ctrl && event.key === Qt.Key_T) {
                                    RackState.setView(RackState.view === "list" ? "grid" : "list");
                                    root.current = 0;
                                } else if (event.key === Qt.Key_Tab)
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

                    // the order the keys stand in (a drop-down), and the
                    // two ways to show them: keys in a grid, rows in a list
                    Row {
                        id: tools

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: parent.height
                        spacing: Tokens.s(6)

                        HeadKey {
                            id: sortKey

                            objectName: "rack-sort"
                            icon: "sort"
                            text: RackState.sortName
                            lit: root.sortOpen
                            trailing: root.sortOpen ? "arrow_drop_up" : "arrow_drop_down"
                            // as wide as the longest order, so it doesn't
                            // jump as the order changes
                            textWidth: Math.ceil(longest.implicitWidth)
                            onClicked: root.sortOpen = !root.sortOpen

                            Txt {
                                id: longest

                                visible: false
                                text: RackState.sorts.reduce((a, b) => b.name.length > a.length ? b.name : a, "")
                                label: true
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Bold
                            }
                        }
                        HeadKey {
                            objectName: "rack-view-grid"
                            icon: "grid_view"
                            lit: RackState.view === "grid"
                            onClicked: {
                                RackState.setView("grid");
                                root.current = 0;
                            }
                        }
                        HeadKey {
                            objectName: "rack-view-list"
                            icon: "view_list"
                            lit: RackState.view === "list"
                            onClicked: {
                                RackState.setView("list");
                                root.current = 0;
                            }
                        }
                        // the lock: a latching key that keeps the plate out
                        HeadKey {
                            objectName: "rack-lock"
                            icon: root.locked ? "lock" : "lock_open"
                            lit: root.locked
                            onClicked: {
                                root.locked = !root.locked;
                                if (root.locked)
                                    root.open(true);
                            }
                        }
                    }
                }

                // a click anywhere else puts the drop-down back up
                MouseArea {
                    visible: root.sortOpen
                    z: 19
                    x: -root.gap
                    y: -root.gap
                    width: parent.width + root.gap * 2
                    height: parent.height + root.gap * 2
                    onClicked: root.sortOpen = false
                }

                // the orders, hanging under their key
                Item {
                    id: menu

                    visible: root.sortOpen
                    z: 20
                    x: tools.x + sortKey.x + sortKey.width - width
                    y: head.height + Tokens.s(4)
                    width: sortKey.width
                    height: choices.implicitHeight + Tokens.s(12)

                    CutBox {
                        anchors.fill: parent
                        br: Tokens.s(8)
                        color: Colours.frame
                        borderColor: Colours.edgeStrong
                    }

                    Column {
                        id: choices

                        x: Tokens.s(6)
                        y: Tokens.s(6)
                        spacing: Tokens.s(2)

                        Repeater {
                            model: RackState.sorts

                            Item {
                                id: choice

                                required property var modelData
                                readonly property bool on: RackState.sort === modelData.key

                                objectName: "rack-sort-" + modelData.key
                                width: menu.width - Tokens.s(12)
                                height: Math.max(Tokens.s(28), word.implicitHeight + Tokens.s(10))

                                Rectangle {
                                    anchors.fill: parent
                                    color: choice.on ? Colours.lampFill(Colours.hazard) : choiceMouse.containsMouse ? Colours.plateRaised : "transparent"
                                }
                                Rectangle {
                                    visible: choice.on
                                    width: 2
                                    height: parent.height
                                    color: Colours.hazard
                                }
                                Txt {
                                    id: word

                                    x: Tokens.s(10)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: choice.modelData.name
                                    label: true
                                    font.pixelSize: Tokens.font.tiny
                                    font.weight: Font.Bold
                                    color: choice.on || choiceMouse.containsMouse ? Colours.bright : Colours.label
                                }
                                Icon {
                                    visible: choice.on
                                    anchors.right: parent.right
                                    anchors.rightMargin: Tokens.s(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "check"
                                    size: 14
                                    color: Colours.hazard
                                }
                                MouseArea {
                                    id: choiceMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tick");
                                        RackState.setSort(choice.modelData.key);
                                        root.current = 0;
                                        root.sortOpen = false;
                                    }
                                }
                            }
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
                    list: RackState.view === "list"
                    showPick: root.pinned
                    onLaunched: key => root.launch(key)
                }
            }
        }
    }
}
