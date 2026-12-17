pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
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
// Ctrl with + and - (Ctrl+0 for life size). Everything on them is drawn at
// the new size, so the columns reflow and the type stays sharp. The zoom
// is kept in ShellState, so the card comes back as it was left.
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
PanelWindow {
    id: root

    property var sections: []
    property string query: ""
    readonly property string file: (Quickshell.env("XDG_RUNTIME_DIR") ?? "/tmp") + "/hypr-cheatsheet.json"
    // a tab colour per section, round the lamps
    readonly property list<color> tabs: [Colours.accent, Colours.hazard, Colours.coolant, Colours.uranium, Colours.ion, Colours.blue, Colours.peach]

    // the sections' size, in steps of 5% (a pinch would otherwise lay the
    // card out again on every event)
    readonly property real zoom: Math.round(ShellState.cheatsheetZoom * 20) / 20

    function close(): void {
        ShellState.cheatsheetOpen = false;
    }

    // a length on the sections, at the zoom and the UI scale
    function sz(n: real): int {
        return Math.round(n * zoom * Tokens.ui);
    }

    // type on the sections, at the zoom alone: it carries fontScale already
    // (and an Icon's size, which Icon scales itself)
    function fz(n: real): int {
        return Math.round(n * zoom);
    }

    // A pinch or Ctrl + scroll zooms the way a browser does: while the
    // fingers move, the card as it is laid out is only magnified, round
    // the pinch, so it follows them smoothly; once they rest it is laid out
    // again at the new size (sharp type, reflowed columns).
    property real gesture: 0 // the zoom being gestured to; 0 when none
    property point gestureAt: Qt.point(0, 0) // on the card's body
    readonly property real magnify: gesture > 0 ? gesture / zoom : 1

    function gestureZoom(to: real, at: point): void {
        if (gesture <= 0)
            gestureAt = at;
        gesture = Math.max(0.6, Math.min(2.5, to));
        settle.restart();
    }

    Timer {
        id: settle

        interval: 160
        onTriggered: {
            const to = root.gesture;
            root.gesture = 0;
            if (to > 0)
                root.setZoom(to, root.gestureAt.y);
        }
    }

    // `at`: the height on the list that stays put (the pinch, the pointer);
    // the top if none. Only roughly, when the columns reflow.
    function setZoom(to: real, at = 0): void {
        const y = Math.max(0, at);
        const share = (body.contentY + y) / Math.max(1, body.contentHeight);
        ShellState.cheatsheetZoom = Math.max(0.6, Math.min(2.5, to));
        Qt.callLater(() => body.contentY = Math.max(0, Math.min(body.contentHeight - body.height, share * body.contentHeight - y)));
    }

    function itemText(sec: var, it: var): string {
        let s = sec.title + " " + it.desc;
        if (it.keys)
            s += " " + it.keys.map(c => c.join(" ")).join(" ");
        if (it.mods)
            s += " " + it.mods.join(" ") + " " + it.fingers + " finger " + it.motion;
        return s.toLowerCase();
    }

    readonly property var filtered: {
        const words = query.toLowerCase().split(/\s+/).filter(w => w.length);
        const out = [];
        sections.forEach((sec, i) => {
            const items = (sec.items ?? []).filter(it => words.every(w => itemText(sec, it).includes(w)));
            if (items.length)
                out.push({
                    title: sec.title,
                    kind: sec.kind,
                    items: items,
                    tab: tabs[i % tabs.length]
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
            heights[best] += s.items.reduce((n, it) => n + Math.max(1, it.keys?.length ?? 1), 0) + 3;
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

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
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
                    text: "OPERATING PROCEDURES"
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
                        text: "SOP-" + String(Quickshell.env("USER") ?? "").toUpperCase() + "-01  ·  KEY CONTROLS & HAND SIGNALS  ·  KEEP AT DESK"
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
                            if (event.modifiers & Qt.ControlModifier) {
                                if (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal)
                                    root.setZoom(root.zoom + 0.1);
                                else if (event.key === Qt.Key_Minus || event.key === Qt.Key_Underscore)
                                    root.setZoom(root.zoom - 0.1);
                                else if (event.key === Qt.Key_0)
                                    root.setZoom(1);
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
                        visible: (root.gesture || root.zoom) !== 1
                        anchors.verticalCenter: parent.verticalCenter
                        rightPadding: Tokens.s(6)
                        text: "ZOOM " + Math.round((root.gesture || root.zoom) * 100) + "%"
                        label: true
                        color: Colours.hazard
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
            // (four at life size on the widest card; more fit zoomed out)
            readonly property int nCols: Math.max(1, Math.min(8, Math.floor(width / (360 * root.zoom * Tokens.ui))))
            readonly property real colWidth: (width - (nCols - 1) * gap) / nCols

            x: Tokens.s(24)
            y: header.y + header.height + Tokens.s(14)
            width: parent.width - Tokens.s(24) * 2
            height: parent.height - y - Tokens.s(24)
            contentWidth: width
            contentHeight: columns.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: columns

                spacing: body.gap
                // magnified round the pinch while a gesture is under way
                transform: Scale {
                    origin.x: root.gestureAt.x
                    origin.y: root.gestureAt.y + body.contentY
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
                text: root.sections.length ? "NO PROCEDURE MATCHES “" + root.query + "”" : "NO PROCEDURES ON FILE: RELOAD HYPRLAND TO WRITE " + root.file
                label: true
                font.capitalization: Font.MixedCase
                color: root.sections.length ? Colours.hazard : Colours.accent
            }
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
            onScaleChanged: delta => root.gestureZoom((root.gesture || ShellState.cheatsheetZoom) * delta, Qt.point(centroid.position.x - body.x, centroid.position.y - body.y))
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            onWheel: wheel => {
                if (!(wheel.modifiers & Qt.ControlModifier) || !wheel.angleDelta.y) {
                    wheel.accepted = false;
                    return;
                }
                // a notch is 10%; a touchpad's finer steps add up to the same
                root.gestureZoom((root.gesture || ShellState.cheatsheetZoom) * Math.pow(1.1, wheel.angleDelta.y / 120), Qt.point(wheel.x - body.x, wheel.y - body.y));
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
                    anchors.verticalCenter: parent.verticalCenter
                    text: sec.modelData.title
                    color: Colours.text
                    font.pixelSize: root.fz(Tokens.font.small)
                    font.letterSpacing: Tokens.font.trackingWide
                    font.capitalization: Font.AllUppercase
                }
                Txt {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: sec.modelData.items.length + (sec.modelData.kind === "gestures" ? " SIGNAL" : " CONTROL") + (sec.modelData.items.length === 1 ? "" : "S")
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

                    width: secCol.width
                    height: Math.max(chips.implicitHeight, desc.implicitHeight)

                    // the keys: one combo per line; or the gesture
                    Column {
                        id: chips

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
                visible: parent.parent.icon.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.icon
                size: root.fz(14)
                color: parent.parent.colour
            }
            Txt {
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
