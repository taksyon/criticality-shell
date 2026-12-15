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

    function close(): void {
        ShellState.cheatsheetOpen = false;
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
        width: Math.min(parent.width - 120, 1520)
        height: Math.min(parent.height - 120, header.height + Math.max(body.contentHeight, 110) + 58)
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
            tr: 22
            bl: 22
            color: Colours.frame
            borderColor: Colours.edgeStrong
        }

        // ---- header: the card's title, the filter, how to close ----------
        Item {
            id: header

            x: 24
            y: 20
            width: parent.width - 48
            height: 64

            Rectangle {
                width: 4
                height: 42
                color: Colours.accent
            }
            Column {
                x: 16
                spacing: 4

                Txt {
                    text: "OPERATING PROCEDURES"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large + 3
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Row {
                    spacing: 10

                    HazardStripes {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 54
                        height: 8
                        stripe: 5
                    }
                    Txt {
                        text: "SOP-" + String(Quickshell.env("USER") ?? "").toUpperCase() + "-01  ·  KEY CONTROLS & HAND SIGNALS  ·  KEEP AT DESK"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            Row {
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: 14

                // the filter, typed onto a display window
                Display {
                    width: 360
                    height: 40
                    padX: 12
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
                        anchors.leftMargin: 10
                        anchors.right: count.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.displayText
                        selectionColor: Colours.alpha(Colours.displayUranium, 0.4)
                        selectedTextColor: Colours.displayText
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.body
                        clip: true
                        focus: true
                        cursorDelegate: Rectangle {
                            width: 8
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
                            if (event.key === Qt.Key_Down || event.key === Qt.Key_PageDown) {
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
                    spacing: 8

                    Keycap {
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

            readonly property int nCols: Math.max(1, Math.min(4, Math.floor(width / 360)))
            readonly property real colWidth: (width - (nCols - 1) * 12) / nCols

            x: 24
            y: header.y + header.height + 14
            width: parent.width - 48
            height: parent.height - y - 24
            contentWidth: width
            contentHeight: columns.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: columns

                spacing: 12

                Repeater {
                    model: root.distribute(root.filtered, body.nCols)

                    Column {
                        id: column

                        required property var modelData

                        width: body.colWidth
                        spacing: 12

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
                topPadding: 40
                text: root.sections.length ? "NO PROCEDURE MATCHES “" + root.query + "”" : "NO PROCEDURES ON FILE: RELOAD HYPRLAND TO WRITE " + root.file
                label: true
                font.capitalization: Font.MixedCase
                color: root.sections.length ? Colours.hazard : Colours.accent
            }
        }

        // a scroll position bar down the right edge, when it scrolls
        Rectangle {
            visible: body.contentHeight > body.height
            x: parent.width - 12
            y: body.y + body.visibleArea.yPosition * body.height
            width: 3
            height: body.visibleArea.heightRatio * body.height
            color: Colours.hazard
        }
    }

    // one section: a control-board panel with its coloured tab
    component Section: Item {
        id: sec

        required property var modelData

        width: body.colWidth
        height: secCol.implicitHeight + 22

        CutBox {
            anchors.fill: parent
            tr: 10
            bl: 6
            color: Colours.plate
            borderColor: Colours.edge
        }
        Rectangle {
            width: 3
            height: 26
            color: sec.modelData.tab
        }

        Column {
            id: secCol

            x: 14
            y: 6
            width: parent.width - 26
            spacing: 7

            Item {
                width: parent.width
                height: 22

                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: sec.modelData.title
                    color: Colours.text
                    font.pixelSize: Tokens.font.small
                    font.letterSpacing: Tokens.font.trackingWide
                    font.capitalization: Font.AllUppercase
                }
                Txt {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: sec.modelData.items.length + (sec.modelData.kind === "gestures" ? " SIGNAL" : " CONTROL") + (sec.modelData.items.length === 1 ? "" : "S")
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny - 1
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
                        spacing: 4

                        Repeater {
                            model: row.modelData.keys ?? []

                            Flow {
                                id: combo

                                required property var modelData

                                width: chips.width
                                spacing: 3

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
                            spacing: 3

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
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        topPadding: 3
                        text: row.modelData.desc
                        color: Colours.text
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }
    }

    // a key, as a keycap on its skirt
    component Keycap: Item {
        property string text

        implicitWidth: Math.max(22, capText.implicitWidth + 14)
        implicitHeight: 22

        CutBox {
            y: 2
            width: parent.width
            height: parent.height
            tl: 3
            br: 3
            color: Colours.crust
            borderColor: Colours.edge
        }
        CutBox {
            width: parent.width
            height: parent.height - 1
            tl: 3
            br: 3
            color: Colours.surfaceContainerHigh
            borderColor: Colours.edgeStrong
        }
        Txt {
            id: capText

            anchors.centerIn: parent
            anchors.verticalCenterOffset: -1
            text: parent.text
            color: Colours.bright
            font.pixelSize: Tokens.font.tiny
            font.weight: Font.Bold
        }
    }

    // a hand signal, as a lit annunciator chip
    component Signal: Rectangle {
        property string text
        property string icon
        property color colour

        implicitWidth: sigRow.implicitWidth + 12
        implicitHeight: 22
        color: Colours.lampFill(colour)
        border.color: Colours.alpha(colour, 0.8)
        border.width: 1

        Row {
            id: sigRow

            anchors.centerIn: parent
            spacing: 3

            Icon {
                visible: parent.parent.icon.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.icon
                size: 14
                color: parent.parent.colour
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.text
                color: parent.parent.colour
                font.pixelSize: Tokens.font.tiny
                font.weight: Font.Bold
                font.capitalization: Font.AllUppercase
            }
        }
    }
}
