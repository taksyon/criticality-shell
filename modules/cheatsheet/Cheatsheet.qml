// modules/cheatsheet/Cheatsheet.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Criticality
import qs.config
import qs.services
import qs.components

// OPERATING PROCEDURES: the keybind and gesture cheatsheet, as the laminated
// card of key controls taped up beside a control desk. One control-board
// panel per section, each with its own coloured tab; keys as keycaps,
// touchpad gestures as lit annunciator chips. Type to filter (the filter is
// typed onto a display window); Escape clears it, then closes; so does a
// click outside or the toggle again.
//
// The sections zoom: a two-finger pinch on the card, Ctrl + scroll, or
// Ctrl with + and - (Ctrl+0 for life size). Like a browser's pinch, it
// magnifies round the pointer without laying the card out again; zoomed
// in, it scrolls both ways. The zoom is kept in ShellState, so the card
// comes back as it was left.
//
// The list is read from $XDG_RUNTIME_DIR/hypr-cheatsheet.json, and re-read
// whenever it changes:
//
//   { "sections": [
//       { "title": "Windows", "kind": "keys",
//         "items": [ { "keys": [["Super", "Q"], ["Alt", "F4"]], "desc": "Close window" } ] },
//       { "title": "Touchpad", "kind": "gestures",
//         "items": [ { "mods": ["Super"], "fingers": 3, "motion": "swipe", "desc": "Move window" } ] } ] }
//
// `keys` is a list of alternative combos, each a list of key names. A
// Hyprland config can write it on every reload, so the card follows your
// binds (see the README).
//
// The card has a second page, the shell's own IPC calls ("crit-shell ipc
// call" and one of its lines): a panel for each target, tabbed in the
// colour of its group on the crit-shell page, the call in the display's
// type over what it does. Tab turns the page; `ipcref` over IPC, or its
// shortcut, opens the card on it. The list is assets/ipc.json, which
// tools/check-ipc.py makes with docs/crit-shell.txt, so it is the list of
// the build that is running.
OverlayWindow {
    id: root

    property var sections: []
    // the second page's: a section for each IPC target
    property var ipcSections: []
    readonly property bool ipc: ShellState.cheatsheetPage === "ipc"
    // those of the page that is up
    readonly property var pageSections: ipc ? ipcSections : sections
    property string query: ""
    readonly property string file: (Quickshell.env("XDG_RUNTIME_DIR") ?? "/tmp") + "/hypr-cheatsheet.json"
    // a tab colour per section, round the lamps
    readonly property list<color> tabs: [Colours.accent, Colours.hazard, Colours.coolant, Colours.uranium, Colours.ion, Colours.blue, Colours.peach]

    // The sections zoom the way a browser's pinch does: what is laid out
    // at life size is magnified round the pointer, and never laid out
    // again, so nothing moves about or rewraps. Zoomed in, it scrolls both
    // ways. The type on the sections is drawn from outlines (curve
    // rendering), so it stays sharp at any size without being redrawn.
    readonly property real zoom: ShellState.cheatsheetZoom
    readonly property real magnify: zoom
    readonly property int textRender: Text.CurveRendering

    function close(): void {
        ShellState.cheatsheetOpen = false;
    }

    // a length on the sections, at the UI scale (the zoom only magnifies)
    function sz(n: real): int {
        return Math.round(n * Tokens.ui);
    }

    // type on the sections: it carries fontScale already (and an Icon's
    // size, which Icon scales itself)
    function fz(n: real): int {
        return Math.round(n);
    }

    // zoom to `to`, keeping the point `at` (on the body) where it is
    function zoomTo(to: real, at: point): void {
        const cur = zoom;
        const z = Math.max(0.6, Math.min(3, to));
        const lx = (body.contentX + at.x - columns.x) / cur;
        const ly = (body.contentY + at.y) / cur;
        ShellState.cheatsheetZoom = z;
        body.contentX = Math.max(0, Math.min(body.contentWidth - body.width, lx * z - at.x));
        body.contentY = Math.max(0, Math.min(body.contentHeight - body.height, ly * z - at.y));
    }
    function zoomBy(step: real): void {
        zoomTo(step === 0 ? 1 : zoom + step, Qt.point(body.width / 2, body.height / 2));
    }

    function itemText(sec: var, it: var): string {
        let s = sec.title + " " + it.desc;
        if (it.call)
            s += " " + it.call + " " + sec.group;
        if (it.keys)
            s += " " + it.keys.map(c => c.join(" ")).join(" ");
        if (it.mods)
            s += " " + it.mods.join(" ") + " " + it.fingers + " finger " + it.motion;
        return s.toLowerCase();
    }

    readonly property var filtered: {
        const words = query.toLowerCase().split(/\s+/).filter(w => w.length);
        const out = [];
        pageSections.forEach((sec, i) => {
            const items = (sec.items ?? []).filter(it => words.every(w => itemText(sec, it).includes(w)));
            if (items.length)
                out.push({
                    title: sec.title,
                    kind: sec.kind,
                    group: sec.group ?? "",
                    items: items,
                    // (an IPC target's is its group's)
                    tab: tabs[(sec.tab ?? i) % tabs.length]
                });
        });
        return out;
    }
    readonly property int shown: filtered.reduce((n, s) => n + s.items.length, 0)

    // masonry: each section into the shortest column so far
    function distribute(secs: var, n: int): var {
        const cols = [], heights = [];
        for (let i = 0; i < n; i++) {
            cols.push([]);
            heights.push(0);
        }
        for (const s of secs) {
            let best = 0;
            for (let i = 1; i < n; i++)
                if (heights[i] < heights[best])
                    best = i;
            cols[best].push(s);
            // (a call is two lines at least: itself, and what it does)
            heights[best] += s.items.reduce((n, it) => n + (it.call ? 2 + Math.floor(it.desc.length / 40) : Math.max(1, it.keys?.length ?? 1)), 0) + 3;
        }
        return cols;
    }

    FileView {
        path: root.file
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.sections = JSON.parse(text()).sections ?? [];
            } catch (e) {
                Logger.warn("cheatsheet", `can't parse ${root.file}: ${e}`);
            }
        }
        onLoadFailed: root.sections = []
    }

    FileView {
        path: Assets.dir + "/ipc.json"
        printErrors: false
        onLoaded: {
            try {
                root.ipcSections = JSON.parse(text()).sections ?? [];
            } catch (e) {
                Logger.warn("cheatsheet", `can't parse ${path}: ${e}`);
            }
        }
    }

    // a page starts at its top
    Connections {
        target: ShellState

        function onCheatsheetPageChanged(): void {
            body.contentX = 0;
            body.contentY = 0;
        }
    }

    WlrLayershell.namespace: "criticality-cheatsheet"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    // for the drawers' focus grab to let through: a click on the card or
    // round it is the card's, and leaves an open launcher alone
    Component.onCompleted: ShellState.cheatsheetWindow = root
    Component.onDestruction: ShellState.cheatsheetWindow = null

    // the room dims; a click in it puts the card away
    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.shadow, 0.55)
        opacity: card.shown

        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }

    Item {
        id: card

        property real shown: 0

        anchors.horizontalCenter: parent.horizontalCenter
        y: (parent.height - height) / 2 + (1 - shown) * 24
        width: Math.min(parent.width - Tokens.s(120), Tokens.s(1520))
        height: Math.min(parent.height - Tokens.s(120), header.y + header.height + Tokens.s(14) + Math.max(body.contentHeight, Tokens.s(110)) + Tokens.s(24))
        opacity: shown

        Component.onCompleted: shown = 1
        Behavior on shown {
            Anim {
                duration: Tokens.anim.normal
            }
        }

        // swallow clicks on the card, so they don't close it
        MouseArea {
            anchors.fill: parent
        }

        CutBox {
            anchors.fill: parent
            tr: Tokens.s(22)
            bl: Tokens.s(22)
            color: Colours.frame
            borderColor: Colours.edgeStrong
        }

        // ---- header: the card's title, the filter, how to close ----------
        Item {
            id: header

            x: Tokens.s(24)
            y: Tokens.s(20)
            width: parent.width - Tokens.s(24) * 2
            height: Tokens.s(64)

            Rectangle {
                width: Tokens.s(4)
                height: Tokens.s(42)
                color: Colours.accent
            }
            Column {
                x: Tokens.s(16)
                spacing: Tokens.s(4)

                Txt {
                    text: root.ipc ? "REMOTE OPERATIONS" : "OPERATING PROCEDURES"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large + 3
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Row {
                    spacing: Tokens.s(10)

                    HazardStripes {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.s(54)
                        height: Tokens.s(8)
                        stripe: Tokens.s(5)
                    }
                    Txt {
                        // gives way to the filter on a narrow card
                        width: Math.min(implicitWidth, header.width - headRight.width - Tokens.s(16) - Tokens.s(54) - Tokens.s(10))
                        elide: Text.ElideRight
                        text: "SOP-" + String(Quickshell.env("USER") ?? "").toUpperCase() + (root.ipc ? "-02  ·  CRIT-SHELL IPC CALL, THEN A LINE  ·  KEEP AT DESK" : "-01  ·  KEY CONTROLS & HAND SIGNALS  ·  KEEP AT DESK")
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            Row {
                id: headRight

                anchors.right: parent.right
                anchors.top: parent.top
                spacing: Tokens.s(14)

                // the filter, typed onto a display window
                Display {
                    width: Tokens.s(360)
                    height: Tokens.s(40)
                    padX: Tokens.s(12)
                    padY: 0
                    field: search

                    Txt {
                        id: prompt

                        anchors.verticalCenter: parent.verticalCenter
                        text: "FILTER ▸"
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: 1.5
                    }
                    TextInput {
                        id: search
                        TextScroll {}

                        Keys.forwardTo: [searchVim]

                        VimField {
                            id: searchVim
                        }

                        anchors.left: prompt.right
                        anchors.leftMargin: Tokens.s(10)
                        anchors.right: count.left
                        anchors.rightMargin: Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.displayText
                        selectionColor: Colours.alpha(Colours.displayUranium, 0.4)
                        selectedTextColor: Colours.displayText
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.body
                        clip: true
                        focus: true
                        cursorDelegate: Rectangle {
                            width: Tokens.s(8)
                            color: Colours.displayUranium
                            opacity: blink.on ? 0.85 : 0

                            Timer {
                                id: blink

                                property bool on: true

                                running: search.activeFocus
                                repeat: true
                                interval: 530
                                onTriggered: on = !on
                            }
                        }
                        onTextChanged: root.query = text
                        Keys.onEscapePressed: text.length ? text = "" : root.close()
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                                ShellState.cheatsheetPage = root.ipc ? "keys" : "ipc";
                                event.accepted = true;
                            } else if (event.modifiers & Qt.ControlModifier) {
                                if (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal)
                                    root.zoomBy(0.1);
                                else if (event.key === Qt.Key_Minus || event.key === Qt.Key_Underscore)
                                    root.zoomBy(-0.1);
                                else if (event.key === Qt.Key_0)
                                    root.zoomBy(0);
                                else
                                    return;
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down || event.key === Qt.Key_PageDown) {
                                body.flick(0, event.key === Qt.Key_Down ? -900 : -2400);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_PageUp) {
                                body.flick(0, event.key === Qt.Key_Up ? 900 : 2400);
                                event.accepted = true;
                            }
                        }
                        Component.onCompleted: forceActiveFocus()
                    }
                    Txt {
                        id: count

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.shown + " ITEMS"
                        color: root.shown ? Colours.displayUranium : Colours.displayAccent
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: 1
                    }
                }

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s(8)

                    Txt {
                        visible: Math.round(root.zoom * 100) !== 100
                        anchors.verticalCenter: parent.verticalCenter
                        rightPadding: Tokens.s(6)
                        text: "ZOOM " + Math.round(root.zoom * 100) + "%"
                        label: true
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.tiny
                    }
                    Keycap {
                        zoomed: false
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Tab"
                    }
                    Txt {
                        objectName: "cheatsheetOtherPage"
                        anchors.verticalCenter: parent.verticalCenter
                        rightPadding: Tokens.s(6)
                        text: root.ipc ? "KEYS" : "IPC CALLS"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Keycap {
                        zoomed: false
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Esc"
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "TO CLOSE"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Colours.edge
            }
        }

        // ---- the sections --------------------------------------------------
        Flickable {
            id: body

            readonly property int gap: root.sz(12)
            // (as many as fit at life size, four on the widest card: a zoom
            // only makes them bigger or smaller)
            readonly property int nCols: Math.max(1, Math.min(8, Math.floor(width / (360 * Tokens.ui))))
            readonly property real colWidth: (width - (nCols - 1) * gap) / nCols

            x: Tokens.s(24)
            y: header.y + header.height + Tokens.s(14)
            width: parent.width - Tokens.s(24) * 2
            height: parent.height - y - Tokens.s(24)
            contentWidth: Math.max(width, columns.implicitWidth * root.magnify)
            contentHeight: columns.implicitHeight * root.magnify
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.AutoFlickIfNeeded

            Row {
                id: columns

                // (zoomed out, it stands in the middle)
                x: Math.max(0, (body.width - implicitWidth * root.magnify) / 2)
                spacing: body.gap
                // scaled while a zoom is under way
                transform: Scale {
                    xScale: root.magnify
                    yScale: root.magnify
                }

                Repeater {
                    model: root.distribute(root.filtered, body.nCols)

                    Column {
                        id: column

                        required property var modelData

                        width: body.colWidth
                        spacing: body.gap

                        Repeater {
                            model: column.modelData

                            Section {}
                        }
                    }
                }
            }

            Txt {
                visible: root.filtered.length === 0
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: Tokens.s(40)
                text: root.pageSections.length ? "NO PROCEDURE MATCHES “" + root.query + "”" : root.ipc ? "NO LIST OF IPC CALLS ON FILE" : "NO PROCEDURES ON FILE: RELOAD HYPRLAND TO WRITE " + root.file
                label: true
                font.capitalization: Font.MixedCase
                color: root.pageSections.length ? Colours.hazard : Colours.accent
            }

            Coast {
                target: body
            }
        }

        // and along the foot, when it's zoomed wider than the card
        Rectangle {
            visible: body.contentWidth > body.width + 1
            x: body.x + body.visibleArea.xPosition * body.width
            y: parent.height - Tokens.s(12)
            width: body.visibleArea.widthRatio * body.width
            height: Tokens.s(3)
            color: Colours.hazard
        }
        // a scroll position bar down the right edge, when it scrolls
        Rectangle {
            visible: body.contentHeight > body.height
            x: parent.width - Tokens.s(12)
            y: body.y + body.visibleArea.yPosition * body.height
            width: Tokens.s(3)
            height: body.visibleArea.heightRatio * body.height
            color: Colours.hazard
        }

        // ---- zoom: a pinch (touchpad or screen), or Ctrl + scroll ----------
        PinchHandler {
            target: null
            onScaleChanged: delta => root.zoomTo(root.zoom * delta, Qt.point(centroid.position.x - body.x, centroid.position.y - body.y))
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            cursorShape: undefined
            onWheel: wheel => {
                if (!(wheel.modifiers & Qt.ControlModifier) || !wheel.angleDelta.y) {
                    wheel.accepted = false;
                    return;
                }
                // a notch is 10%; a touchpad's finer steps add up to the same
                root.zoomTo(root.zoom * Math.pow(1.1, wheel.angleDelta.y / 120), Qt.point(wheel.x - body.x, wheel.y - body.y));
            }
        }
    }

    // one section: a control-board panel with its coloured tab
    component Section: Item {
        id: sec

        required property var modelData

        width: body.colWidth
        height: secCol.implicitHeight + root.sz(22)

        CutBox {
            anchors.fill: parent
            tr: root.sz(10)
            bl: root.sz(6)
            color: Colours.plate
            borderColor: Colours.edge
        }
        Rectangle {
            width: root.sz(3)
            height: root.sz(26)
            color: sec.modelData.tab
        }

        Column {
            id: secCol

            x: root.sz(14)
            y: root.sz(6)
            width: parent.width - root.sz(26)
            spacing: root.sz(7)

            Item {
                width: parent.width
                height: root.sz(22)

                Txt {
                    renderType: root.textRender
                    anchors.verticalCenter: parent.verticalCenter
                    text: sec.modelData.title
                    color: Colours.text
                    font.pixelSize: root.fz(Tokens.font.small)
                    font.letterSpacing: Tokens.font.trackingWide
                    font.capitalization: Font.AllUppercase
                }
                Txt {
                    renderType: root.textRender
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: (sec.modelData.kind === "ipc" ? sec.modelData.group + "  ·  " : "") + sec.modelData.items.length + (sec.modelData.kind === "gestures" ? " SIGNAL" : sec.modelData.kind === "ipc" ? " CALL" : " CONTROL") + (sec.modelData.items.length === 1 ? "" : "S")
                    label: true
                    color: Colours.engraving
                    font.pixelSize: root.fz(Tokens.font.tiny - 1)
                }
            }
            Rectangle {
                width: parent.width
                height: 1
                color: Colours.edge
            }

            Repeater {
                model: sec.modelData.items

                Item {
                    id: row

                    required property var modelData

                    readonly property bool isCall: modelData.call !== undefined

                    width: secCol.width
                    height: isCall ? callCol.implicitHeight : Math.max(chips.implicitHeight, desc.implicitHeight)

                    // an IPC call: its line as it is typed, over what it does
                    Column {
                        id: callCol

                        visible: row.isCall
                        width: parent.width
                        spacing: root.sz(2)

                        Txt {
                            renderType: root.textRender
                            width: parent.width
                            text: row.modelData.call ?? ""
                            color: Colours.bright
                            font.family: Tokens.font.mono
                            font.pixelSize: root.fz(Tokens.font.small)
                            wrapMode: Text.WrapAnywhere
                        }
                        Txt {
                            renderType: root.textRender
                            width: parent.width
                            leftPadding: root.sz(12)
                            bottomPadding: root.sz(3)
                            text: row.isCall ? row.modelData.desc : ""
                            color: Colours.text
                            font.pixelSize: root.fz(Tokens.font.small)
                            wrapMode: Text.WordWrap
                        }
                    }

                    // the keys: one combo per line; or the gesture
                    Column {
                        id: chips

                        visible: !row.isCall
                        width: parent.width * 0.5
                        spacing: root.sz(4)

                        Repeater {
                            model: row.modelData.keys ?? []

                            Flow {
                                id: combo

                                required property var modelData

                                width: chips.width
                                spacing: root.sz(3)

                                Repeater {
                                    model: combo.modelData

                                    Keycap {
                                        required property string modelData

                                        text: modelData
                                    }
                                }
                            }
                        }

                        Flow {
                            visible: row.modelData.fingers !== undefined
                            width: chips.width
                            spacing: root.sz(3)

                            Repeater {
                                model: row.modelData.mods ?? []

                                Keycap {
                                    required property string modelData

                                    text: modelData
                                }
                            }
                            Signal {
                                text: row.modelData.fingers + "F"
                                icon: "touch_app"
                                colour: Colours.hazard
                            }
                            Signal {
                                text: row.modelData.motion ?? ""
                                colour: Colours.coolant
                            }
                        }
                    }

                    Txt {
                        id: desc

                        visible: !row.isCall
                        renderType: root.textRender

                        anchors.left: chips.right
                        anchors.leftMargin: root.sz(10)
                        anchors.right: parent.right
                        topPadding: root.sz(3)
                        text: row.modelData.desc
                        color: Colours.text
                        font.pixelSize: root.fz(Tokens.font.small)
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }
    }

    // a key, as a keycap on its skirt
    // (`zoomed: false` for the one in the header)
    component Keycap: Item {
        id: cap

        property string text
        property bool zoomed: true

        function sz(n: real): int {
            return zoomed ? root.sz(n) : Tokens.s(n);
        }

        function fz(n: real): int {
            return zoomed ? root.fz(n) : n;
        }

        implicitWidth: Math.max(sz(22), capText.implicitWidth + sz(14))
        implicitHeight: sz(22)

        CutBox {
            y: Math.max(1, cap.sz(2))
            width: parent.width
            height: parent.height
            tl: cap.sz(3)
            br: cap.sz(3)
            color: Colours.crust
            borderColor: Colours.edge
        }
        CutBox {
            width: parent.width
            height: parent.height - 1
            tl: cap.sz(3)
            br: cap.sz(3)
            color: Colours.surfaceContainerHigh
            borderColor: Colours.edgeStrong
        }
        Txt {
            id: capText

            renderType: cap.zoomed ? root.textRender : Text.NativeRendering

            anchors.centerIn: parent
            anchors.verticalCenterOffset: -1
            text: parent.text
            color: Colours.bright
            font.pixelSize: cap.fz(Tokens.font.tiny)
            font.weight: Font.Bold
        }
    }

    // a hand signal, as a lit annunciator chip
    component Signal: Rectangle {
        property string text
        property string icon
        property color colour

        implicitWidth: sigRow.implicitWidth + root.sz(12)
        implicitHeight: root.sz(22)
        color: Colours.lampFill(colour)
        border.color: Colours.alpha(colour, 0.8)
        border.width: 1

        Row {
            id: sigRow

            anchors.centerIn: parent
            spacing: root.sz(3)

            Icon {
                renderType: root.textRender
                visible: parent.parent.icon.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.icon
                size: root.fz(14)
                color: parent.parent.colour
            }
            Txt {
                renderType: root.textRender
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.text
                color: parent.parent.colour
                font.pixelSize: root.fz(Tokens.font.tiny)
                font.weight: Font.Bold
                font.capitalization: Font.AllUppercase
            }
        }
    }
}
