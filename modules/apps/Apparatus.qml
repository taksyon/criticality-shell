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
    required property real leftEdge
    // where the launcher's strip of bottom edge starts: this one's own
    // strip stops short of it, so the two never share the edge
    property real limitX: width

    property bool isOpen: false
    property bool pinned: false
    readonly property alias hitbox: clipper
    readonly property alias trigger: trigger
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    readonly property real frameEdge: height - thickness
    // the plate's left end, in from the corner (the control panel's
    // `rightX`, mirrored)
    readonly property real leftX: leftEdge + gusset + Tokens.s(28)

    // 0 in the frame .. 1 up; driven by `Drive`, never bound
    property real reveal: 0
    readonly property real bodyWidth: grid.width + gap * 2
    // the title line, the keys (or the line saying none were found) and
    // the margins; no taller than the screen leaves above the frame
    readonly property real keysHeight: shown.length > 0 ? grid.height : none.implicitHeight
    readonly property real bodyHeight: Math.min(head.height + Tokens.s(10) + keysHeight + gap * 2, frameEdge - Tokens.s(24))

    // the keys, five to a row
    readonly property int columns: 5
    // a key fits the longest legend at any font scale
    readonly property real tileWidth: Math.max(Tokens.s(88), Math.ceil(widest.implicitWidth) + Tokens.s(16))
    readonly property real tileHeight: Tokens.s(24) + Tokens.s(8) + Math.ceil(widest.implicitHeight) + Tokens.s(12) * 2 + Tokens.s(3)

    // the key picked by the keyboard, in `shown`
    property int current: 0
    property string query: ""

    // Every app the shell has, in the order they stand on the rack. `on`
    // says whether it's there at all (its part of the shell turned on);
    // `words` are more names to find it by.
    readonly property var apps: [
        {
            key: "dashboard",
            icon: "dashboard",
            name: "DASHBOARD",
            words: "overview media performance weather operator",
            lamp: Colours.coolant,
            on: true
        },
        {
            key: "launcher",
            icon: "apps",
            name: "LAUNCHER",
            words: "run programs applications search",
            lamp: Colours.coolant,
            on: Config.launcher.enabled
        },
        {
            key: "files",
            icon: "folder_open",
            name: "FILES",
            words: "file manager folders browse",
            lamp: Colours.hazard,
            on: true
        },
        {
            key: "term",
            icon: "terminal",
            name: "TERMINAL",
            words: "shell console command",
            lamp: Colours.uranium,
            on: Config.terminal.enabled
        },
        {
            key: "settings",
            icon: "settings",
            name: "SETTINGS",
            words: "preferences config options",
            lamp: Colours.overlay0,
            on: true
        },
        {
            key: "grapher",
            icon: "function",
            name: "GRAPHER",
            words: "graph plot graphing calculator maths math",
            lamp: Colours.coolant,
            on: true
        },
        {
            key: "calc",
            icon: "calculate",
            name: "CALCULATOR",
            words: "sums bc maths math",
            lamp: Colours.coolant,
            on: Config.calculator.enabled
        },
        {
            key: "calendar",
            icon: "calendar_month",
            name: "CALENDAR",
            words: "planner agenda events date",
            lamp: Colours.sapphire,
            on: Config.calendar.enabled
        },
        {
            key: "timer",
            icon: "hourglass_top",
            name: "TIMER",
            words: "countdown bell chrono",
            lamp: Colours.sapphire,
            on: Config.timer.enabled
        },
        {
            key: "stopwatch",
            icon: "timer",
            name: "STOPWATCH",
            words: "laps splits chrono",
            lamp: Colours.sky,
            on: Config.timer.enabled
        },
        {
            key: "shiftlog",
            icon: "menu_book",
            name: "SHIFT LOG",
            words: "journal notes diary work orders todo",
            lamp: Colours.peach,
            on: true
        },
        {
            key: "notifs",
            icon: "notifications",
            name: "EVENT LOG",
            words: "notifications messages history",
            lamp: Colours.accent,
            on: true
        },
        {
            key: "alarms",
            icon: "warning",
            name: "ALARMS",
            words: "annunciator alarm history",
            lamp: Colours.accent,
            on: true
        },
        {
            key: "processes",
            icon: "memory",
            name: "PROCESSES",
            words: "tasks task manager kill cpu top",
            lamp: Colours.hazard,
            on: true
        },
        {
            key: "netmon",
            icon: "radar",
            name: "EFFLUENT",
            words: "network monitor traffic connections sockets ports firewall suspicious netstat",
            lamp: Colours.accent,
            on: true
        },
        {
            key: "units",
            icon: "account_tree",
            name: "UNITS",
            words: "systemd services daemons journal",
            lamp: Colours.ion,
            on: true
        },
        {
            key: "storage",
            icon: "storage",
            name: "STORAGE",
            words: "disk usage space drives",
            lamp: Colours.hazard,
            on: true
        },
        {
            key: "displays",
            icon: "desktop_windows",
            name: "DISPLAYS",
            words: "monitors screens resolution scale",
            lamp: Colours.blue,
            on: true
        },
        {
            key: "network",
            icon: "wifi",
            name: "NETWORK",
            words: "wifi wi-fi ethernet vpn",
            lamp: Colours.coolant,
            on: true
        },
        {
            key: "bluetooth",
            icon: "bluetooth",
            name: "BLUETOOTH",
            words: "devices pair headphones",
            lamp: Colours.blue,
            on: true
        },
        {
            key: "plant",
            icon: "factory",
            name: "PLANT ROOM",
            words: "updates nixos rebuild flake",
            lamp: Colours.uranium,
            on: Config.updates.enabled
        },
        {
            key: "mimic",
            icon: "grid_view",
            name: "MIMIC",
            words: "workspaces windows overview",
            lamp: Colours.coolant,
            on: true
        },
        {
            key: "simulator",
            icon: "science",
            name: "SIMULATOR",
            words: "reactor game physics",
            lamp: Colours.uranium,
            on: true
        },
        {
            key: "tools",
            icon: "handyman",
            name: "TOOL RACK",
            words: "tools instruments",
            lamp: Colours.hazard,
            on: Config.tools.enabled
        },
        {
            key: "shot",
            icon: "screenshot_region",
            name: "SCREENSHOT",
            words: "capture region window grab",
            lamp: Colours.accent,
            on: Config.tools.enabled
        },
        {
            key: "archive",
            icon: "photo_library",
            name: "ARCHIVE",
            words: "screenshots recordings pictures videos",
            lamp: Colours.accent,
            on: Config.tools.enabled
        },
        {
            key: "trim",
            icon: "content_cut",
            name: "TRIM",
            words: "video cut crop clip recording editor ends",
            lamp: Colours.uranium,
            on: Config.tools.enabled
        },
        {
            key: "text",
            icon: "document_scanner",
            name: "TEXT GRAB",
            words: "ocr read text",
            lamp: Colours.coolant,
            on: Config.tools.enabled
        },
        {
            key: "colour",
            icon: "colorize",
            name: "COLOUR PICK",
            words: "color picker pixel hex eyedropper",
            lamp: Colours.hazard,
            on: Config.tools.enabled
        },
        {
            key: "clipboard",
            icon: "content_paste",
            name: "CLIPBOARD",
            words: "history copy paste",
            lamp: Colours.ion,
            on: Config.tools.enabled
        },
        {
            key: "emoji",
            icon: "add_reaction",
            name: "EMOJI",
            words: "symbols unicode glyphs",
            lamp: Colours.uranium,
            on: Config.tools.enabled
        },
        {
            key: "cheatsheet",
            icon: "keyboard",
            name: "CHEATSHEET",
            words: "keys keybinds shortcuts gestures help",
            lamp: Colours.blue,
            on: Config.tools.enabled
        },
        {
            key: "keys",
            icon: "keyboard_keys",
            name: "KEY TRACE",
            words: "identify key keycode",
            lamp: Colours.peach,
            on: Config.tools.enabled
        },
        {
            key: "qrread",
            icon: "qr_code_scanner",
            name: "QR READ",
            words: "scan code",
            lamp: Colours.coolant,
            on: Config.tools.enabled
        },
        {
            key: "qrmake",
            icon: "qr_code_2",
            name: "QR MAKE",
            words: "make code clipboard",
            lamp: Colours.ion,
            on: Config.tools.enabled
        },
        {
            key: "ruler",
            icon: "straighten",
            name: "RULER",
            words: "measure pixels distance",
            lamp: Colours.hazard,
            on: Config.tools.enabled
        },
        {
            key: "magnifier",
            icon: "zoom_in",
            name: "MAGNIFIER",
            words: "zoom lens",
            lamp: Colours.sky,
            on: Config.tools.enabled
        },
        {
            key: "osk",
            icon: "keyboard_alt",
            name: "KEYBOARD",
            words: "on-screen osk touch typing",
            lamp: Colours.sky,
            on: Osk.enabled
        }
    ]

    // the keys standing: turned on, and matching what's typed (every word
    // typed somewhere in the name or the other names)
    readonly property var shown: {
        const words = query.toLowerCase().split(/\s+/).filter(w => w.length > 0);
        return apps.filter(a => a.on && words.every(w => (a.name.toLowerCase() + " " + a.key + " " + a.words).includes(w)));
    }
    onShownChanged: current = Math.max(0, Math.min(current, shown.length - 1))

    function open(pin: bool): void {
        if (!Config.apps.enabled)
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
        const n = shown.length;
        if (n === 0)
            return;
        if (dy !== 0) {
            const next = current + dy * columns;
            // up off the top row, down off the bottom: stay put
            if (next >= 0 && next < n)
                current = next;
            else if (dy > 0 && Math.floor(current / columns) < Math.floor((n - 1) / columns))
                current = n - 1; // into a short last row
        } else {
            current = (current + dx + n) % n;
        }
    }

    // put the rack away and start an app
    function launch(key: string): void {
        close();
        // what looks at the screen waits for the plate to be gone
        const delay = Tokens.anim.retract + 120;
        switch (key) {
        case "dashboard":
            ShellState.dashboardRequested(0, false);
            return;
        case "simulator":
            ShellState.dashboardRequested(ShellState.tabIndex("simulator"), false);
            return;
        case "launcher":
            ShellState.launcherRequested(false);
            return;
        case "grapher":
            ShellState.grapherOpen = true;
            return;
        case "calendar":
            ShellState.calendarRequested(false, "");
            return;
        case "shiftlog":
            ShiftLog.show("");
            return;
        case "notifs":
            ShellState.logRequested(false);
            return;
        case "processes":
            Processes.windowOpen = true;
            return;
        case "netmon":
            NetMon.windowOpen = true;
            return;
        case "units":
            Units.show("", null);
            return;
        case "storage":
            Storage.show("");
            return;
        case "tools":
            ShellState.toolsRequested(false, "tools");
            return;
        case "osk":
            Osk.open();
            return;
        default:
            // the rack's tools, the terminal tray and the windows the tool
            // rack also opens (settings, network, files, ...)
            ShellState.toolRunRequested(key, delay);
        }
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

    // the widest legend, for the keys' width
    Txt {
        id: widest

        visible: false
        text: root.apps.reduce((a, b) => b.name.length > a.length ? b.name : a, "")
        label: true
        font.pixelSize: Tokens.font.tiny
        font.weight: Font.Bold
    }

    // ---- where it lives: a mark in the bottom frame ----
    Rectangle {
        x: root.leftX + root.bodyWidth / 2 - width / 2
        y: root.height - root.thickness / 2 - height / 2
        width: Tokens.s(34)
        height: 2
        visible: Config.apps.enabled && root.thickness > 2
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
        visible: Config.apps.enabled && Config.apps.showOnHover && root.thickness > 0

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
                width: grid.width
                height: root.bodyHeight - root.gap * 2

                // the title and the search line
                Item {
                    id: head

                    width: grid.width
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

                // taller than the screen (a large font scale on a short
                // screen): the plate stops at the top and its keys scroll
                Flickable {
                    id: scroller

                    Coast {
                        target: scroller
                    }

                    y: head.height + Tokens.s(10)
                    width: grid.width
                    height: Math.max(0, parent.height - y)
                    contentWidth: grid.width
                    contentHeight: grid.height
                    clip: contentHeight > height
                    interactive: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds

                    Grid {
                        id: grid

                        columns: root.columns
                        spacing: Tokens.s(8)
                        // the full five across, however few are found
                        width: root.tileWidth * root.columns + spacing * (root.columns - 1)

                        Repeater {
                            model: root.shown

                            Item {
                                id: tile

                                required property var modelData
                                required property int index
                                readonly property bool picked: root.pinned && index === root.current
                                readonly property real skirt: Tokens.s(3)
                                readonly property real cut: Tokens.s(8)

                                width: root.tileWidth
                                height: root.tileHeight

                                // the picked key keeps in view in a
                                // scrolling plate
                                onPickedChanged: if (picked && scroller.interactive) {
                                    if (y < scroller.contentY)
                                        scroller.contentY = y;
                                    else if (y + height > scroller.contentY + scroller.height)
                                        scroller.contentY = y + height - scroller.height;
                                }

                                CutBox {
                                    y: tile.skirt
                                    width: parent.width
                                    height: parent.height - tile.skirt
                                    tl: tile.cut
                                    br: tile.cut
                                    color: Colours.crust
                                    borderColor: Colours.edge
                                }

                                Item {
                                    width: parent.width
                                    height: parent.height - tile.skirt
                                    y: mouse.pressed ? tile.skirt : 0

                                    Behavior on y {
                                        Anim { duration: Tokens.anim.fast }
                                    }

                                    CutBox {
                                        anchors.fill: parent
                                        tl: tile.cut
                                        br: tile.cut
                                        color: mouse.pressed ? Colours.surface0 : tile.picked ? Colours.lampFill(tile.modelData.lamp) : Colours.plateRaised
                                        borderColor: tile.picked ? tile.modelData.lamp : mouse.containsMouse ? Colours.edgeStrong : Colours.edge
                                    }

                                    // the lamp strip over the legend
                                    Rectangle {
                                        x: tile.cut + Tokens.s(4)
                                        y: Tokens.s(5)
                                        width: parent.width - tile.cut * 2 - Tokens.s(8)
                                        height: 2
                                        color: tile.picked || mouse.containsMouse ? tile.modelData.lamp : Colours.surface1
                                    }

                                    Column {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: Tokens.s(2)
                                        spacing: Tokens.s(6)

                                        Icon {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: tile.modelData.icon
                                            size: 24
                                            fill: tile.picked ? 1 : 0
                                            color: tile.picked ? Qt.lighter(tile.modelData.lamp, 1.15) : mouse.containsMouse ? Colours.bright : Colours.text
                                        }
                                        Txt {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: Math.min(implicitWidth, root.tileWidth - Tokens.s(8))
                                            elide: Text.ElideRight
                                            horizontalAlignment: Text.AlignHCenter
                                            text: tile.modelData.name
                                            label: true
                                            font.pixelSize: Tokens.font.tiny
                                            font.weight: Font.Bold
                                            color: tile.picked ? Qt.lighter(tile.modelData.lamp, 1.2) : mouse.containsMouse ? Colours.bright : Colours.label
                                        }
                                    }
                                }

                                MouseArea {
                                    id: mouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: Sounds.play("key-down")
                                    onReleased: Sounds.play("key-up")
                                    onClicked: root.launch(tile.modelData.key)
                                }
                            }
                        }
                    }
                }

                // nothing found
                Txt {
                    id: none

                    y: scroller.y
                    visible: root.shown.length === 0
                    text: "NO SUCH APPARATUS"
                    label: true
                    color: Colours.engraving
                }
            }
        }
    }
}
