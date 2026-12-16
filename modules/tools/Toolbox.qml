pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// The tool rack: a plate that floats up in the middle of the screen with
// the desk's small instruments on it, a key each:
//
//   1 SCREENSHOT   the frozen shutter: a region, window or screen
//   2 TEXT GRAB    the shutter again, reading the text in a region (OCR)
//   3 COLOUR PICK  hyprpicker: a pixel's colour onto the clipboard
//   4 EMOJI        the glyph register (emoji and symbols)
//   5 CLIPBOARD    the clipboard history (cliphist), on this plate
//   6 CHEATSHEET   the keybind and gesture card
//
// Click a key, press its number, or pick one with the arrows and Enter;
// Escape or a click elsewhere puts it away. The clipboard page: type to
// search, arrows pick, Enter pastes the entry into the window you were in
// (tools.paste; Shift+Enter only copies), Shift+Delete erases it; Escape
// goes back to the keys, or away when the page was opened by itself.
//
//   crit-shell ipc call tools <toggle|open|close|clipboard>
//   hl.dsp.global("criticality:tools") / ("criticality:clipboard")
Item {
    id: root

    required property real leftEdge

    property bool isOpen: false
    onIsOpenChanged: if (!snap)
        Sounds.move(isOpen ? "glitch" : "drawer-in", isOpen ? 0.7 : 0.8)
    // "tools" or "clipboard"
    property string page: "tools"
    // the page it was opened on: Escape on the clipboard goes back only
    // to keys it came from
    property string openedOn: "tools"
    property int current: 0
    readonly property alias hitbox: hit
    readonly property bool onClipboard: page === "clipboard"

    // 0 away .. 1 up
    property real reveal: isOpen ? 1 : 0
    property bool snap: false

    readonly property var tools: [
        {
            key: "shot",
            icon: "screenshot_region",
            name: "SCREENSHOT",
            detail: "REGION · WINDOW",
            lamp: Colours.accent
        },
        {
            key: "text",
            icon: "document_scanner",
            name: "TEXT GRAB",
            detail: "OCR → CLIPBOARD",
            lamp: Colours.coolant
        },
        {
            key: "colour",
            icon: "colorize",
            name: "COLOUR PICK",
            detail: "SAMPLE A PIXEL",
            lamp: Colours.hazard
        },
        {
            key: "emoji",
            icon: "add_reaction",
            name: "EMOJI",
            detail: "EMOJI · SYMBOLS",
            lamp: Colours.uranium
        },
        {
            key: "clipboard",
            icon: "content_paste",
            name: "CLIPBOARD",
            detail: "HISTORY",
            lamp: Colours.ion
        },
        {
            key: "cheatsheet",
            icon: "keyboard",
            name: "CHEATSHEET",
            detail: "KEYS · GESTURES",
            lamp: Colours.blue
        }
    ]

    function open(p: string): void {
        if (!Config.tools.enabled)
            return;
        after.stop();
        openedOn = p || "tools";
        current = 0;
        // (open first: an item that isn't visible can't take the keyboard)
        isOpen = true;
        showPage(openedOn);
        Clipboard.refresh();
        strike.restart();
    }

    function close(): void {
        isOpen = false;
    }

    // asked for the page on show, it closes; for the other, it turns to it
    function toggle(p: string): void {
        if (isOpen && page === (p || "tools"))
            close();
        else if (isOpen)
            showPage(p || "tools");
        else
            open(p);
    }

    function showPage(p: string): void {
        page = p;
        if (p === "clipboard") {
            search.text = "";
            Clipboard.refresh();
            list.currentIndex = 0;
            search.forceActiveFocus();
        } else {
            keys.forceActiveFocus();
        }
    }

    // put away at once, no fade, so it's off the screen before a tool that
    // looks at the screen (the shutter freezes it, hyprpicker shows it)
    function closeNow(): void {
        snap = true;
        isOpen = false;
        snap = false;
    }

    function launch(i: int): void {
        const t = tools[i];
        if (!t)
            return;
        switch (t.key) {
        case "clipboard":
            showPage("clipboard");
            return;
        case "emoji":
            close();
            ShellState.emojiRequested(false, "");
            return;
        case "cheatsheet":
            close();
            ShellState.cheatsheetOpen = true;
            return;
        default:
            closeNow();
            after.tool = t.key;
            after.restart();
        }
    }

    function move(dx: int, dy: int): void {
        const col = current % 3, row = Math.floor(current / 3);
        current = ((row + dy + 2) % 2) * 3 + (col + dx + 3) % 3;
    }

    Behavior on reveal {
        enabled: !root.snap

        NumberAnimation {
            duration: 170 * Tokens.anim.speed
            easing.type: Easing.OutCubic
        }
    }

    // once the plate is off the screen
    Timer {
        id: after

        property string tool

        interval: 140
        onTriggered: {
            if (tool === "shot")
                ShellState.screenshotRequested("preview", "");
            else if (tool === "text")
                ShellState.screenshotRequested("text", "");
            else if (tool === "colour" && !picker.running)
                picker.running = true;
        }
    }

    Process {
        id: picker

        command: ["sh", "-c", "command -v hyprpicker >/dev/null || exit 127; hyprpicker --autocopy --no-fancy --format hex"]
        stdout: StdioCollector {
            id: picked
        }
        onExited: code => {
            const hex = picked.text.trim().split("\n").pop() ?? "";
            if (code === 127)
                Toasts.show("COLOUR PICK", "hyprpicker isn't installed", "colorize", "error", -1);
            else if (/^#?[0-9a-f]{6,8}$/i.test(hex)) {
                Sounds.over("copy");
                Toasts.show("COLOUR " + hex.toUpperCase(), "On the clipboard", "colorize", "ok", -1);
            }
        }
    }

    // the entry picked with Enter goes into the window that had the
    // keyboard, once the plate has let go of it
    property bool awaitingPaste: false

    Connections {
        target: Clipboard

        function onCopied(paste: bool): void {
            if (!root.awaitingPaste)
                return;
            root.awaitingPaste = false;
            if (paste)
                pasteTimer.restart();
        }
    }
    Timer {
        id: pasteTimer

        interval: 160
        onTriggered: Hypr.sendShortcut(Emoji.terminalPattern.test(Hypr.activeClass()) ? "CTRL SHIFT" : "CTRL", "v")
    }

    function pickEntry(index: int, paste: bool): void {
        const e = clipResults[index];
        if (!e)
            return;
        awaitingPaste = true;
        close();
        Clipboard.copy(e, paste && Config.tools.paste);
    }

    readonly property var clipResults: {
        const words = search.text.toLowerCase().split(/\s+/).filter(w => w.length);
        if (!words.length)
            return Clipboard.entries;
        return Clipboard.entries.filter(e => {
            const hay = e.image ? "image " + e.kind + " " + e.w + "x" + e.h : e.text.toLowerCase();
            return words.every(w => hay.includes(w));
        });
    }

    Item {
        id: keys

        focus: root.isOpen && !root.onClipboard
        Keys.onPressed: event => {
            const k = event.key;
            if (k === Qt.Key_Escape)
                root.close();
            else if (k >= Qt.Key_1 && k <= Qt.Key_6)
                root.launch(k - Qt.Key_1);
            else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space)
                root.launch(root.current);
            else if (k === Qt.Key_Right || k === Qt.Key_L || k === Qt.Key_Tab)
                root.move(1, 0);
            else if (k === Qt.Key_Left || k === Qt.Key_H || k === Qt.Key_Backtab)
                root.move(-1, 0);
            else if (k === Qt.Key_Down || k === Qt.Key_J || k === Qt.Key_Up || k === Qt.Key_K)
                root.move(0, 1);
            else
                return;
            event.accepted = true;
        }
    }

    // The input mask: the plate while it's up, nothing once it's away. A
    // Region goes by its item's geometry alone (not visible, not scale), so
    // masking the hidden plate itself left a dead patch mid-screen that took
    // every click and hover meant for the windows under it.
    Item {
        id: hit

        x: plate.x
        y: plate.y
        width: plate.visible ? plate.width : 0
        height: plate.visible ? plate.height : 0
    }

    Panel {
        id: plate

        x: Math.round(root.leftEdge + (root.width - root.leftEdge - width) / 2)
        y: Math.round((root.height - height) / 2 - root.height * 0.04)
        visible: root.reveal > 0 || root.isOpen
        opacity: root.reveal
        scale: 0.94 + 0.06 * root.reveal
        title: root.onClipboard ? "CLIPBOARD LOG" : "TOOL RACK"
        tag: root.onClipboard ? (Clipboard.available ? root.clipResults.length + " / " + Clipboard.entries.length + " ENTRIES" : "CLIPHIST MISSING") : "AUX INSTRUMENTS"
        accent: root.onClipboard ? Colours.ion : Colours.hazard

        // swallow clicks between the keys, so they don't reach a window
        MouseArea {
            width: body.width
            height: body.height
        }

        Item {
            id: body

            width: root.onClipboard ? clipPage.width : rack.width
            height: root.onClipboard ? clipPage.height : rack.height

            PowerOn {
                id: strike

                target: body
            }

            // ---- the keys ----
            Grid {
                id: rack

                visible: !root.onClipboard
                columns: 3
                spacing: 8

                Repeater {
                    model: root.tools

                    ToolKey {}
                }
            }

            // ---- the clipboard ----
            Item {
                id: clipPage

                visible: root.onClipboard
                width: 680
                height: clipFooter.y + clipFooter.height

                Item {
                    id: field

                    width: parent.width
                    height: 38

                    CutBox {
                        anchors.fill: parent
                        tl: 8
                        br: 8
                        color: Colours.frame
                        borderColor: search.activeFocus ? Colours.alpha(Colours.ion, 0.6) : Colours.edgeStrong
                    }
                    Txt {
                        id: prompt

                        x: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">"
                        color: Colours.ion
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                    }
                    TextInput {
                        id: search

                        anchors.left: prompt.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colours.bright
                        selectionColor: Colours.alpha(Colours.ion, 0.4)
                        selectedTextColor: Colours.bright
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.large
                        clip: true
                        focus: root.isOpen && root.onClipboard

                        onTextChanged: list.currentIndex = 0

                        Keys.onPressed: event => {
                            const ctrl = event.modifiers & Qt.ControlModifier;
                            const shift = event.modifiers & Qt.ShiftModifier;
                            const k = event.key;
                            if (k === Qt.Key_Escape) {
                                if (search.text)
                                    search.text = "";
                                else if (root.openedOn === "tools")
                                    root.showPage("tools");
                                else
                                    root.close();
                            } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                                root.pickEntry(list.currentIndex, !shift);
                            } else if (k === Qt.Key_Delete && shift) {
                                Clipboard.remove(root.clipResults[list.currentIndex]);
                            } else if (k === Qt.Key_Down || (ctrl && (k === Qt.Key_J || k === Qt.Key_N))) {
                                list.incrementCurrentIndex();
                            } else if (k === Qt.Key_Up || (ctrl && (k === Qt.Key_K || k === Qt.Key_P))) {
                                list.decrementCurrentIndex();
                            } else if (k === Qt.Key_PageDown) {
                                list.currentIndex = Math.min(list.count - 1, list.currentIndex + 8);
                            } else if (k === Qt.Key_PageUp) {
                                list.currentIndex = Math.max(0, list.currentIndex - 8);
                            } else {
                                return;
                            }
                            event.accepted = true;
                        }

                        Txt {
                            visible: search.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "SEARCH THE LOG"
                            label: true
                            font.pixelSize: Tokens.font.small
                            color: Colours.engraving
                        }
                    }
                }

                // the entries
                Item {
                    id: listBox

                    y: field.height + 10
                    width: 360
                    height: 340

                    Rectangle {
                        anchors.fill: parent
                        color: Colours.alpha(Colours.crust, 0.5)
                        border.color: Colours.edge
                        border.width: 1
                    }

                    ListView {
                        id: list

                        anchors.fill: parent
                        anchors.margins: 3
                        clip: true
                        model: root.clipResults
                        boundsBehavior: Flickable.StopAtBounds
                        highlightFollowsCurrentItem: false
                        onCurrentIndexChanged: if (currentIndex >= 0)
                            positionViewAtIndex(currentIndex, ListView.Contain)

                        delegate: ClipRow {}
                    }

                    Rectangle {
                        visible: list.contentHeight > list.height
                        x: parent.width - 2
                        y: list.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(12, list.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.ion, 0.6)
                    }

                    Txt {
                        anchors.centerIn: parent
                        width: parent.width - 40
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        visible: list.count === 0
                        text: !Clipboard.available ? "CLIPHIST ISN'T INSTALLED" : !Clipboard.loaded ? "READING…" : Clipboard.entries.length ? "NO MATCH" : "NOTHING ON FILE · IS wl-paste --watch cliphist store RUNNING?"
                        label: true
                        font.pixelSize: Tokens.font.tiny
                        color: Colours.engraving
                    }
                }

                // the one picked, in full
                ClipReadout {
                    id: readout

                    x: listBox.width + 10
                    y: listBox.y
                    width: parent.width - x
                    height: listBox.height
                    entry: root.clipResults[list.currentIndex] ?? null
                }

                Item {
                    id: clipFooter

                    y: listBox.y + listBox.height + 10
                    width: parent.width
                    height: 40

                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: (Config.tools.paste ? "↵ PASTE   ⇧↵ COPY" : "↵ COPY") + "   ⇧DEL ERASE   ESC " + (root.openedOn === "tools" ? "BACK" : "ABORT")
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    HoldButton {
                        anchors.right: parent.right
                        width: 200
                        height: 40
                        enabled: Clipboard.entries.length > 0
                        opacity: enabled ? 1 : 0.4
                        label: "WIPE LOG"
                        detail: "HOLD TO CLEAR"
                        icon: "delete_forever"
                        accent: Colours.accent
                        holdMs: 900
                        onActivated: Clipboard.wipe()
                    }
                }
            }
        }
    }

    // a key on the rack: the skirt, and a cap that drives down onto it
    component ToolKey: Item {
        id: tk

        required property var modelData
        required property int index
        readonly property bool selected: root.current === index
        readonly property real travel: tkMouse.pressed ? 3 : 0

        width: 176
        height: 112

        CutBox {
            y: 3
            width: parent.width
            height: parent.height - 3
            tl: 10
            br: 10
            color: Colours.crust
            borderColor: Colours.edge
        }
        Item {
            width: parent.width
            height: parent.height - 3
            y: tk.travel

            Behavior on y {
                Anim { duration: Tokens.anim.fast }
            }

            CutBox {
                anchors.fill: parent
                tl: 10
                br: 10
                color: tkMouse.pressed ? Colours.surface0 : tk.selected ? Colours.lampFill(tk.modelData.lamp) : Colours.plateRaised
                borderColor: tk.selected ? tk.modelData.lamp : tkMouse.containsMouse ? Colours.edgeStrong : Colours.edge
            }
            // the lamp strip along the top
            Rectangle {
                x: 14
                y: 6
                width: parent.width - 28
                height: 2
                color: tk.modelData.lamp
                opacity: tk.selected || tkMouse.containsMouse ? 0.9 : 0.25
            }
            Icon {
                x: 14
                y: 18
                text: tk.modelData.icon
                size: 32
                fill: tk.selected ? 1 : 0
                color: tk.selected ? tk.modelData.lamp : Colours.label
            }
            // the number to press
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 12
                y: 18
                width: 20
                height: 20
                color: Colours.alpha(Colours.crust, 0.6)
                border.color: tk.selected ? tk.modelData.lamp : Colours.edgeStrong
                border.width: 1

                Txt {
                    anchors.centerIn: parent
                    text: tk.index + 1
                    color: tk.selected ? Colours.bright : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    font.weight: Font.Bold
                }
            }
            Column {
                x: 14
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                width: parent.width - 28
                spacing: 3

                Txt {
                    width: parent.width
                    text: tk.modelData.name
                    label: true
                    elide: Text.ElideRight
                    color: tk.selected ? Colours.bright : Colours.text
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    width: parent.width
                    // (the count here, not in the model: the keys would
                    // be made again whenever the clipboard changed)
                    text: tk.modelData.key === "clipboard" && Clipboard.loaded ? Clipboard.entries.length + " ON FILE" : tk.modelData.detail
                    label: true
                    elide: Text.ElideRight
                    color: tk.selected ? tk.modelData.lamp : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }
        MouseArea {
            id: tkMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.current = tk.index
            onClicked: root.launch(tk.index)
        }
    }

    // a line of the clipboard log
    component ClipRow: Item {
        id: row

        required property var modelData
        required property int index
        readonly property bool current: ListView.isCurrentItem

        width: ListView.view.width
        height: 34

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            color: row.current ? Colours.alpha(Colours.ion, 0.14) : rowMouse.containsMouse ? Colours.alpha(Colours.overlay0, 0.25) : "transparent"
            border.color: row.current ? Colours.alpha(Colours.ion, 0.6) : "transparent"
            border.width: 1
        }
        Icon {
            id: kindIcon

            x: 10
            anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.image ? "image" : /^(https?|file):\/\//.test(row.modelData.text) ? "link" : "notes"
            size: 16
            color: row.current ? Colours.ion : Colours.engraving
        }
        Txt {
            x: kindIcon.x + kindIcon.width + 10
            anchors.verticalCenter: parent.verticalCenter
            width: erase.x - x - 6
            text: row.modelData.image ? row.modelData.kind.toUpperCase() + " · " + row.modelData.w + "×" + row.modelData.h + " · " + row.modelData.size : row.modelData.text.replace(/\s+/g, " ").trim()
            label: row.modelData.image
            elide: Text.ElideRight
            color: row.current ? Colours.bright : Colours.text
            font.pixelSize: Tokens.font.small
        }
        MouseArea {
            id: rowMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: list.currentIndex = row.index
            onClicked: m => root.pickEntry(row.index, !(m.modifiers & Qt.ShiftModifier))
        }
        // erase this one
        Item {
            id: erase

            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 24
            visible: row.current || rowMouse.containsMouse || eraseMouse.containsMouse

            Icon {
                anchors.centerIn: parent
                text: "close"
                size: 16
                color: eraseMouse.containsMouse ? Colours.accent : Colours.engraving
            }
            MouseArea {
                id: eraseMouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Clipboard.remove(row.modelData)
            }
        }
    }

    // the entry under the cursor, decoded: the text in full (to a point),
    // or the image
    component ClipReadout: Item {
        id: ro

        property var entry: null
        property string full: ""
        property string imageFile: ""

        onEntryChanged: {
            full = "";
            imageFile = "";
            decodeLater.restart();
        }

        Timer {
            id: decodeLater

            // arrows held down don't decode every entry they pass
            interval: 70
            onTriggered: {
                const e = ro.entry;
                if (!e || !root.isOpen)
                    return;
                decoder.running = false;
                if (e.image) {
                    const path = Clipboard.imagePath(e);
                    decoder.target = path;
                    decoder.command = ["sh", "-c", '[ -s "$2" ] || { mkdir -p -- "${2%/*}" && printf "%s" "$1" | cliphist decode > "$2.part" && mv -- "$2.part" "$2"; }', "sh", e.line, path];
                } else {
                    decoder.target = "";
                    decoder.command = ["sh", "-c", 'printf "%s" "$1" | cliphist decode | head -c 8000', "sh", e.line];
                }
                decoder.line = e.line;
                decoder.running = true;
            }
        }
        Process {
            id: decoder

            property string target
            property string line

            stdout: StdioCollector {
                id: decoded
            }
            onExited: code => {
                if (code !== 0 || ro.entry?.line !== line)
                    return;
                if (target)
                    ro.imageFile = target;
                else
                    ro.full = decoded.text;
            }
        }

        CutBox {
            anchors.fill: parent
            tr: 8
            bl: 8
            color: Colours.alpha(Colours.crust, 0.5)
            borderColor: Colours.edge
        }
        Txt {
            id: roHead

            x: 12
            y: 8
            text: !ro.entry ? "READOUT" : ro.entry.image ? "IMAGE · " + ro.entry.kind.toUpperCase() : "TEXT · " + (ro.full ? ro.full.length + (ro.full.length >= 8000 ? "+" : "") + " CHARS" : "…")
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Rectangle {
            x: 12
            y: roHead.y + roHead.height + 6
            width: parent.width - 24
            height: 1
            color: Colours.edge
        }
        Item {
            id: roBody

            x: 12
            y: roHead.y + roHead.height + 14
            width: parent.width - 24
            height: parent.height - y - 12
            clip: true

            Text {
                visible: !!ro.entry && !ro.entry.image
                width: parent.width
                text: ro.full || (ro.entry?.text ?? "")
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: Math.floor(roBody.height / (font.pixelSize * 1.35))
                color: Colours.text
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.small
                lineHeight: 1.1
            }
            Image {
                visible: !!ro.entry && ro.entry.image
                anchors.fill: parent
                source: ro.imageFile ? "file://" + ro.imageFile : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                sourceSize.width: 600
                sourceSize.height: 600
            }
        }
    }
}
