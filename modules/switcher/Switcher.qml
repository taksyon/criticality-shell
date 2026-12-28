// modules/switcher/Switcher.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland
import Criticality
import qs.config
import qs.services
import qs.components

// WINDOW CONTROL: the Alt+Tab plate. Every window, the one last used
// first, each with a live picture of itself. Alt+Tab (criticality:switcher)
// brings it up on the window before this one; Tab again steps on, Shift
// the other way, and letting go of Alt goes there. Type to filter by title,
// program or workspace: then it waits for Enter. The arrows move too, a
// click goes to a window, and Escape (or a click elsewhere) leaves things
// as they were. Asked for as a picker (ShellState.pickWindow, the
// recorder's window recording) it says what it picks for, and the window
// picked goes to whoever asked instead of being focused.
//
//   crit-shell ipc call switcher toggle | open | close | next | prev
PanelWindow {
    id: root

    // every window, most recently used first: {address, cls, title, ws, top}
    property var wins: []
    property bool loaded: false
    property string query: ""
    property int current: 0
    // steps taken before the list was in
    property int pending: ShellState.switcherFirst
    // going by the held modifier; typing, or the arrows, let go of that
    property bool held: ShellState.switcherHeld
    // what the window is picked for ("record"), or "" to go to it
    readonly property string purpose: ShellState.switcherPurpose

    readonly property var found: {
        const words = query.toLowerCase().split(/\s+/).filter(w => w.length);
        if (words.length === 0)
            return wins;
        return wins.filter(w => {
            const hay = (w.title + " " + w.cls + " " + w.ws).toLowerCase();
            return words.every(x => hay.includes(x));
        });
    }
    readonly property int columns: Math.max(1, Math.min(found.length, Math.floor((width - Tokens.s(160)) / tileWidth), 5))
    readonly property int tileWidth: Tokens.s(248)
    readonly property int tileHeight: Tokens.s(204)

    function close(): void {
        ShellState.switcherOpen = false;
    }
    function step(by: int): void {
        if (!loaded) {
            pending += by;
            return;
        }
        const n = found.length;
        if (n > 0)
            current = ((current + by) % n + n) % n;
        Sounds.play("tick");
    }
    function commit(): void {
        const w = found[current];
        Sounds.play(w ? "tab" : "dismiss");
        if (w)
            ShellState.switcherGo(w.address);
        else
            close();
    }

    function take(text: string): void {
        let list = [];
        try {
            list = JSON.parse(text);
        } catch (e) {
            Logger.warn("switcher", `can't read hyprctl clients: ${e}`);
        }
        const tops = Hyprland.toplevels.values;
        const out = list.filter(c => c.mapped !== false && !c.hidden && !Hypr.standsIn(c)).sort((a, b) => (a.focusHistoryID ?? 1e6) - (b.focusHistoryID ?? 1e6)).map(c => ({
                    address: c.address,
                    cls: c.class || c.initialClass || "",
                    title: c.title || c.class || "WINDOW",
                    ws: String(c.workspace?.name ?? "").replace(/^special:?/, "S ") || "?",
                    special: String(c.workspace?.name ?? "").startsWith("special"),
                    top: tops.find(t => "0x" + t.address === c.address || t.address === c.address) ?? null
                }));
        wins = out;
        loaded = true;
        // the first is the window in hand (if one is): the step lands on
        // the one before it
        const from = ShellState.switcherFrom;
        const inHand = out.length > 0 && from !== "" && (out[0].address === from || out[0].address === "0x" + from);
        const n = out.length;
        if (n === 0)
            return;
        const first = inHand ? pending : pending > 0 ? pending - 1 : pending;
        current = ((first % n) + n) % n;
    }

    onQueryChanged: {
        held = false;
        current = 0;
    }
    onFoundChanged: if (current >= found.length)
        current = Math.max(0, found.length - 1)

    Process {
        running: true
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: root.take(text)
        }
        onExited: code => {
            if (code !== 0 && !root.loaded)
                root.take("[]");
        }
    }

    Connections {
        target: ShellState

        function onSwitcherStepRequested(by: int): void {
            root.step(by);
        }
        function onSwitcherCommitRequested(): void {
            if (root.held && root.loaded)
                root.commit();
            else if (root.held)
                // let go before the list was in: go as soon as it is
                root.eager = true;
        }
    }
    property bool eager: false
    onLoadedChanged: if (loaded && eager)
        Qt.callLater(commit)

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "criticality-switcher"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    // a click off the plate leaves things as they were
    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    Item {
        id: card

        anchors.centerIn: parent
        width: console_.width + Tokens.s(18) * 2
        height: console_.height + Tokens.s(18) * 2
        visible: root.loaded

        MouseArea {
            anchors.fill: parent
        }

        CutBox {
            anchors.fill: parent
            tl: Tokens.s(22)
            br: Tokens.s(22)
            color: Colours.frame
            borderColor: Colours.edgeStrong
        }

        Item {
            id: console_

            x: Tokens.s(18)
            y: Tokens.s(18)
            width: Math.max(Tokens.s(420), root.columns * root.tileWidth)
            height: header.height + field.height + grid.height + footer.height + Tokens.s(10) * 3

            PowerOn {
                target: console_
                running: root.loaded
            }

            // WINDOW CONTROL ............................ 7 WINDOWS
            Item {
                id: header

                width: parent.width
                height: Tokens.s(20)

                Rectangle {
                    width: Tokens.s(3)
                    height: parent.height
                    color: Colours.accent
                }
                Txt {
                    x: Tokens.s(12)
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.purpose === "record" ? "WINDOW CONTROL · RECORD" : "WINDOW CONTROL"
                    color: Colours.text
                    font.pixelSize: Tokens.font.body
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.wins.length + (root.wins.length === 1 ? " WINDOW" : " WINDOWS")
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }

            // the filter line
            Item {
                id: field

                y: header.height + Tokens.s(10)
                width: parent.width
                height: Tokens.s(38)

                CutBox {
                    anchors.fill: parent
                    tl: Tokens.s(8)
                    br: Tokens.s(8)
                    color: Colours.frame
                    borderColor: root.query !== "" ? Colours.alpha(Colours.accent, 0.6) : Colours.edgeStrong
                }
                TextReach {
                    field: search
                }
                Txt {
                    id: prompt

                    x: Tokens.s(14)
                    anchors.verticalCenter: parent.verticalCenter
                    text: ">"
                    color: Colours.accent
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                }
                TextInput {
                    id: search
                    TextScroll {}

                    Keys.forwardTo: [searchVim]

                    VimField {
                        id: searchVim

                        // held on Alt+Tab, Escape lets go of the switch at once
                        passEscape: root.held
                    }

                    anchors.left: prompt.right
                    anchors.leftMargin: Tokens.s(10)
                    anchors.right: count.left
                    anchors.rightMargin: Tokens.s(10)
                    anchors.verticalCenter: parent.verticalCenter
                    focus: true
                    color: Colours.bright
                    selectionColor: Colours.alpha(Colours.accent, 0.4)
                    selectedTextColor: Colours.bright
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.large
                    clip: true
                    cursorDelegate: Rectangle {
                        width: Tokens.s(9)
                        color: Colours.accent
                        opacity: 0.85
                    }
                    onTextChanged: root.query = text
                    Component.onCompleted: forceActiveFocus()

                    Keys.onPressed: event => {
                        const ctrl = event.modifiers & Qt.ControlModifier;
                        const cols = root.columns;
                        if (event.key === Qt.Key_Escape)
                            root.close();
                        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                            root.commit();
                        else if (event.key === Qt.Key_Tab)
                            root.step(1);
                        else if (event.key === Qt.Key_Backtab)
                            root.step(-1);
                        else if (event.key === Qt.Key_Right || (ctrl && event.key === Qt.Key_N))
                            root.step(1);
                        else if (event.key === Qt.Key_Left || (ctrl && event.key === Qt.Key_P))
                            root.step(-1);
                        else if (event.key === Qt.Key_Down || (ctrl && event.key === Qt.Key_J))
                            root.current = Math.min(root.found.length - 1, root.current + cols);
                        else if (event.key === Qt.Key_Up || (ctrl && event.key === Qt.Key_K))
                            root.current = Math.max(0, root.current - cols);
                        else if (root.held && (event.modifiers & Qt.AltModifier) && event.text.length > 0 && /^[^\x00-\x1f\x7f]+$/.test(event.text)) {
                            // typed with the modifier still down: it goes
                            // on the line all the same
                            search.insert(search.cursorPosition, event.text);
                        } else
                            return;
                        event.accepted = true;
                    }
                    // the modifier let go (the compositor's bind says so
                    // too; this is for one bound some other way)
                    Keys.onReleased: event => {
                        if (root.held && (event.key === Qt.Key_Alt || event.key === Qt.Key_Meta || event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R))
                            root.commit();
                    }

                    Txt {
                        visible: search.text.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: "TYPE TO FILTER"
                        label: true
                        font.pixelSize: Tokens.font.small
                        color: Colours.engraving
                    }
                }
                Txt {
                    id: count

                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.s(14)
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.query === "" ? "" : root.found.length === 0 ? "NO MATCH" : root.found.length + " FOUND"
                    label: true
                    color: root.found.length === 0 ? Colours.accent : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }

            Item {
                id: grid

                readonly property int rows: Math.max(1, Math.ceil(root.found.length / root.columns))
                // no more rows than fit the screen: the rest scroll
                readonly property int fit: Math.max(1, Math.floor((root.height - Tokens.s(260)) / root.tileHeight))

                y: field.y + field.height + Tokens.s(10)
                width: parent.width
                height: root.tileHeight * Math.min(rows, fit)

                GridView {
                    id: view

                    Coast {
                        target: view
                    }

                    anchors.fill: parent
                    clip: true
                    cellWidth: root.tileWidth
                    cellHeight: root.tileHeight
                    model: root.found
                    currentIndex: root.current
                    boundsBehavior: Flickable.StopAtBounds
                    highlightFollowsCurrentItem: false
                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, GridView.Contain)

                    delegate: Tile {}
                }
                Txt {
                    anchors.centerIn: parent
                    visible: root.found.length === 0
                    text: root.wins.length === 0 ? "NO WINDOW OPEN" : "NO WINDOW ON FILE"
                    label: true
                    font.pixelSize: Tokens.font.small
                    color: Colours.engraving
                }
            }

            Item {
                id: footer

                y: grid.y + grid.height + Tokens.s(10)
                width: parent.width
                height: Tokens.s(14)

                Rectangle {
                    y: -Tokens.s(5)
                    width: parent.width
                    height: 1
                    color: Colours.edge
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.held ? "TAB NEXT   ⇧TAB BACK   RELEASE TO GO   ESC ABORT" : "TAB ←→↑↓ SELECT   " + (root.purpose === "record" ? "↵ RECORD" : "↵ GO") + "   ESC ABORT"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.found.length > 0
                    text: "WINDOW " + (root.current + 1).toString().padStart(2, "0")
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }
    }

    component Tile: Item {
        id: tile

        required property var modelData
        required property int index
        readonly property bool current: index === root.current
        readonly property string iconPath: Quickshell.iconPath(DesktopEntries.heuristicLookup(modelData.cls)?.icon ?? "", true)

        width: root.tileWidth
        height: root.tileHeight

        Rectangle {
            anchors.fill: parent
            anchors.margins: Tokens.s(4)
            color: tile.current ? Colours.alpha(Colours.accent, 0.1) : "transparent"
            border.color: tile.current ? Colours.alpha(Colours.accent, 0.55) : Colours.alpha(Colours.edge, 0.6)
            border.width: 1
        }
        Rectangle {
            visible: tile.current
            x: Tokens.s(4)
            y: Tokens.s(4)
            width: parent.width - Tokens.s(8)
            height: 2
            color: Colours.accent
        }

        // the window itself, live
        Item {
            id: picture

            x: Tokens.s(12)
            y: Tokens.s(14)
            width: parent.width - Tokens.s(24)
            height: Tokens.s(132)

            Rectangle {
                anchors.fill: parent
                color: Colours.crust
            }
            ScreencopyView {
                id: shot

                anchors.centerIn: parent
                captureSource: tile.modelData.top?.wayland ?? null
                live: true
                paintCursor: false
                constraintSize: Qt.size(picture.width, picture.height)
            }
            // no picture (yet, or none to be had): its icon stands in
            IconImage {
                anchors.centerIn: parent
                visible: !shot.hasContent && tile.iconPath.length > 0
                implicitSize: Tokens.s(48)
                source: tile.iconPath
                asynchronous: false
            }
            Icon {
                anchors.centerIn: parent
                visible: !shot.hasContent && tile.iconPath.length === 0
                text: "web_asset"
                size: 40
                color: Colours.label
            }
        }

        IconImage {
            id: badge

            x: Tokens.s(12)
            y: picture.y + picture.height + Tokens.s(10)
            visible: tile.iconPath.length > 0
            implicitSize: Tokens.s(24)
            source: tile.iconPath
            asynchronous: false
        }
        Column {
            anchors.left: parent.left
            anchors.leftMargin: Tokens.s(12) + (badge.visible ? Tokens.s(24) + Tokens.s(8) : 0)
            anchors.right: parent.right
            anchors.rightMargin: Tokens.s(12)
            y: picture.y + picture.height + Tokens.s(8)
            spacing: 1

            Txt {
                width: parent.width
                text: tile.modelData.title
                elide: Text.ElideRight
                font.family: Tokens.font.sans
                font.weight: Font.Normal
                font.pixelSize: Tokens.font.small
                color: tile.current ? Colours.bright : Colours.text
            }
            Txt {
                width: parent.width
                text: tile.modelData.cls + "  ·  WS " + tile.modelData.ws
                elide: Text.ElideRight
                label: true
                font.pixelSize: Tokens.font.tiny
                color: tile.current ? Colours.alpha(Colours.accent, 0.9) : Colours.engraving
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // (a real move only: the plate coming up under a still
            // pointer mustn't pick)
            property point last: Qt.point(-1, -1)
            onPositionChanged: m => {
                const p = mapToItem(null, m.x, m.y);
                if (last.x >= 0 && (Math.abs(p.x - last.x) >= 1 || Math.abs(p.y - last.y) >= 1))
                    root.current = tile.index;
                last = p;
            }
            onClicked: {
                root.current = tile.index;
                root.commit();
            }
        }
    }
}
