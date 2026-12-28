// modules/tools/Toolbox.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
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
//   7 CALCULATOR   the keypad in the right frame
//   8 TIMER        the timer, out of the right frame under the calculator
//   9 STOPWATCH    the stopwatch, on the same plate
//   0 KEY TRACE    the key interrogator: what a key you press is called
//                  (keysym, key code, modifiers, the text it types), on
//                  this plate. Keys bound in the compositor never get
//                  here. Escape twice goes back.
//     QR READ      a region's QR code read (zbarimg), in a window
//     QR MAKE      the clipboard's text as a QR code (qrencode)
//     RULER        pixels between two points, logical and physical
//     MAGNIFIER    a lens over a still of the screen
//     ARCHIVE      the screenshots and recordings saved
//     CHECKSUM     MD5 and SHA sums of a text or a file
//     SCRATCH PAD  base64, URL encoding, JSON
//     REGEX        a regular expression tried on a text
//     TRIM VIDEO   a video with its ends cut off
//     TRIM SOUND   a sound file with its ends cut off
// (those ten: Instruments.qml and the windows beside it; no number key)
//
// Click a key, press its number (0 for the tenth), or pick one with the
// arrows and Enter;
// Escape or a click elsewhere puts it away. Any of them can be run by
// itself: run(key), `ipc call tools run <key>`, the launcher's commands. The clipboard page: type to
// search, arrows pick, Enter pastes the entry into the window you were in
// (tools.paste; Shift+Enter only copies), Shift+Delete erases it; Escape
// goes back to the keys, or away when the page was opened by itself.
//
//   crit-shell ipc call tools <toggle|open|close|clipboard|run KEY>
//   hl.dsp.global("criticality:tools") / ("criticality:clipboard")
Item {
    id: root

    required property real leftEdge

    property bool isOpen: false
    onIsOpenChanged: if (!snap)
        Sounds.move(isOpen ? "glitch" : "drawer-in", isOpen ? 0.7 : 0.8)
    // "tools", "clipboard" or "keys"
    property string page: "tools"
    // the page it was opened on: Escape on the clipboard goes back only
    // to keys it came from
    property string openedOn: "tools"
    property int current: 0
    readonly property alias hitbox: hit
    readonly property bool onClipboard: page === "clipboard"
    readonly property bool onKeys: page === "keys"
    readonly property int columns: 5

    // the key interrogator: the last key event, and the keys before it
    property var lastKey: null
    property var keyTrail: []
    property bool escapeArmed: false

    function interrogate(event: var, down: bool): void {
        const sym = event.nativeVirtualKey;
        const mods = [];
        const m = event.modifiers;
        if (m & Qt.ControlModifier)
            mods.push("CTRL");
        if (m & Qt.ShiftModifier)
            mods.push("SHIFT");
        if (m & Qt.AltModifier)
            mods.push("ALT");
        if (m & Qt.MetaModifier)
            mods.push("SUPER");
        if (m & Qt.GroupSwitchModifier)
            mods.push("ALTGR");
        if (m & Qt.KeypadModifier)
            mods.push("KEYPAD");
        const qtName = KeyInfo.qtKeyName(event.key);
        const key = {
            name: String((Config.tools.keyNames ?? {})[String(event.nativeScanCode)] ?? "") || KeyInfo.keysymName(sym) || qtName || "UNKNOWN",
            sym: sym,
            code: event.nativeScanCode,
            qt: event.key,
            qtName: qtName,
            text: event.text,
            mods: mods,
            repeat: event.isAutoRepeat,
            down: down
        };
        lastKey = key;
        if (down && !event.isAutoRepeat)
            keyTrail = [key.name].concat(keyTrail).slice(0, 7);
    }

    function hex(n: int, width: int): string {
        return "0x" + (n >>> 0).toString(16).toUpperCase().padStart(width, "0");
    }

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
        },
        {
            key: "calc",
            icon: "calculate",
            name: "CALCULATOR",
            detail: "SUMS BY BC",
            lamp: Colours.coolant
        },
        {
            key: "timer",
            icon: "hourglass_top",
            name: "TIMER",
            detail: "COUNTDOWN · BELL",
            lamp: Colours.sapphire
        },
        {
            key: "stopwatch",
            icon: "timer",
            name: "STOPWATCH",
            detail: "LAPS · SPLITS",
            lamp: Colours.sky
        },
        {
            key: "keys",
            icon: "keyboard_keys",
            name: "KEY TRACE",
            detail: "IDENTIFY A KEY",
            lamp: Colours.peach
        },
        {
            key: "qrread",
            icon: "qr_code_scanner",
            name: "QR READ",
            detail: "REGION → TEXT",
            lamp: Colours.coolant
        },
        {
            key: "qrmake",
            icon: "qr_code_2",
            name: "QR MAKE",
            detail: "CLIPBOARD → CODE",
            lamp: Colours.ion
        },
        {
            key: "ruler",
            icon: "straighten",
            name: "RULER",
            detail: "PIXELS · TWO POINTS",
            lamp: Colours.hazard
        },
        {
            key: "magnifier",
            icon: "zoom_in",
            name: "MAGNIFIER",
            detail: "LENS · 2× TO 16×",
            lamp: Colours.sky
        },
        {
            key: "archive",
            icon: "photo_library",
            name: "ARCHIVE",
            detail: "SHOTS · RECORDINGS",
            lamp: Colours.accent
        },
        {
            key: "hash",
            icon: "fingerprint",
            name: "CHECKSUM",
            detail: "MD5 · SHA SUMS",
            lamp: Colours.coolant
        },
        {
            key: "scratch",
            icon: "data_object",
            name: "SCRATCH PAD",
            detail: "B64 · URL · JSON",
            lamp: Colours.peach
        },
        {
            key: "regex",
            icon: "regular_expression",
            name: "REGEX",
            detail: "TRY A PATTERN",
            lamp: Colours.sky
        },
        {
            key: "converter",
            icon: "swap_horiz",
            name: "CONVERTER",
            detail: "UNITS · TIME ZONES",
            lamp: Colours.uranium
        },
        {
            key: "trim",
            icon: "content_cut",
            name: "TRIM VIDEO",
            detail: "CUT THE ENDS",
            lamp: Colours.uranium
        },
        {
            key: "soundtrim",
            icon: "graphic_eq",
            name: "TRIM SOUND",
            detail: "AUDIO · CUT ENDS",
            lamp: Colours.coolant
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
        Stacking.raise("tools");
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
        } else if (p === "keys") {
            lastKey = null;
            keyTrail = [];
            escapeArmed = false;
            keyTrap.forceActiveFocus();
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
        if (t)
            run(t.key, 140);
    }

    // one tool by its key, whether the rack is out or not. `delay`: ms
    // before a tool that looks at the screen starts, for whatever asked to
    // get off it first
    function run(key: string, delay: int): void {
        // an app that isn't one of the rack's tools and opens by itself
        // (services/ShellApps.qml: settings, files, the network window,
        // ...): the rack goes, and it opens
        const app = tools.some(t => t.key === key) ? null : ShellApps.find(key);
        if (app?.openable) {
            close();
            app.open();
            return;
        }
        if (!Config.tools.enabled || !tools.some(t => t.key === key))
            return;
        switch (key) {
        case "clipboard":
        case "keys":
            if (isOpen)
                showPage(key);
            else
                open(key);
            return;
        case "calc":
            close();
            ShellState.calcRequested(false);
            return;
        case "timer":
        case "stopwatch":
            close();
            ShellState.chronoRequested(false, key);
            return;
        case "emoji":
            close();
            ShellState.emojiRequested(false, "");
            return;
        case "cheatsheet":
            close();
            ShellState.cheatsheetOpen = true;
            return;
        case "qrmake":
            close();
            Instruments.makeQr();
            return;
        case "archive":
            close();
            Instruments.show("archiveOpen", "Capture archive");
            return;
        case "hash":
            close();
            Instruments.show("hashOpen", "Checksum");
            return;
        case "scratch":
            close();
            Instruments.show("scratchOpen", "Scratch pad");
            return;
        case "regex":
            close();
            Instruments.show("regexOpen", "Regex");
            return;
        case "converter":
            close();
            Instruments.show("converterOpen", "Converter");
            return;
        case "trim":
            close();
            Instruments.show("trimOpen", "Trim video");
            return;
        case "soundtrim":
            close();
            Instruments.show("soundTrimOpen", "Trim sound");
            return;
        default:
            closeNow();
            after.tool = key;
            after.interval = Math.max(140, delay);
            after.restart();
        }
    }

    function move(dx: int, dy: int): void {
        const cols = columns, rows = Math.ceil(tools.length / cols);
        const col = current % cols, row = Math.floor(current / cols);
        current = Math.min(tools.length - 1, ((row + dy + rows) % rows) * cols + (col + dx + cols) % cols);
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
            else if (tool === "qrread")
                Instruments.readQr();
            else if (tool === "ruler" || tool === "magnifier")
                Instruments.lens = tool;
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

        focus: root.isOpen && root.page === "tools"
        Keys.onPressed: event => {
            const k = event.key;
            if (k === Qt.Key_Escape)
                root.close();
            else if (k >= Qt.Key_1 && k <= Qt.Key_9 && k < Qt.Key_1 + root.tools.length)
                root.launch(k - Qt.Key_1);
            else if (k === Qt.Key_0 && root.tools.length >= 10)
                root.launch(9);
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

    // the key interrogator's ear: every key is taken, and Escape twice
    // running goes back
    Item {
        id: keyTrap

        focus: root.isOpen && root.onKeys
        Keys.onPressed: event => {
            event.accepted = true;
            if (event.key === Qt.Key_Escape && !event.isAutoRepeat) {
                if (root.escapeArmed) {
                    if (root.openedOn === "tools")
                        root.showPage("tools");
                    else
                        root.close();
                    return;
                }
                root.escapeArmed = true;
            } else if (!event.isAutoRepeat) {
                root.escapeArmed = false;
            }
            root.interrogate(event, true);
        }
        Keys.onReleased: event => {
            event.accepted = true;
            root.interrogate(event, false);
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

        x: Math.round(Math.max(root.leftEdge + Tokens.s(8), (root.width - width) / 2))
        y: Math.round((root.height - height) / 2 - root.height * 0.04)
        visible: root.reveal > 0 || root.isOpen
        opacity: root.reveal
        scale: 0.94 + 0.06 * root.reveal
        title: root.onClipboard ? "CLIPBOARD LOG" : root.onKeys ? "KEY TRACE" : "TOOL RACK"
        tag: root.onClipboard ? (Clipboard.available ? root.clipResults.length + " / " + Clipboard.entries.length + " ENTRIES" : "CLIPHIST MISSING") : root.onKeys ? "INPUT INTERROGATOR" : "AUX INSTRUMENTS"
        accent: root.onClipboard ? Colours.ion : root.onKeys ? Colours.peach : Colours.hazard

        // swallow clicks between the keys, so they don't reach a window
        MouseArea {
            width: body.width
            height: body.height
        }

        Item {
            id: body

            width: root.onClipboard ? clipPage.width : root.onKeys ? keyPage.width : rack.width
            height: root.onClipboard ? clipPage.height : root.onKeys ? keyPage.height : rack.height

            PowerOn {
                id: strike

                target: body
            }

            // ---- the keys ----
            Grid {
                id: rack

                visible: root.page === "tools"
                columns: root.columns
                spacing: Tokens.s(8)

                Repeater {
                    model: root.tools

                    ToolKey {}
                }
            }

            // ---- the key interrogator ----
            Column {
                id: keyPage

                readonly property var k: root.lastKey

                visible: root.onKeys
                width: Tokens.s(560)
                spacing: Tokens.s(10)

                Display {
                    width: parent.width
                    implicitHeight: Tokens.s(84)
                    padX: Tokens.s(14)
                    padY: Tokens.s(10)

                    Txt {
                        text: !keyPage.k ? "AWAITING INPUT" : keyPage.k.repeat ? "HELD · REPEATING" : keyPage.k.down ? "KEY DOWN" : "KEY UP"
                        label: true
                        color: !keyPage.k ? Colours.displayLabel : keyPage.k.down ? Colours.displayHazard : Colours.displayLabel
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        anchors.right: parent.right
                        text: keyPage.k?.mods.join(" + ") ?? ""
                        label: true
                        color: Colours.displayCoolant
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        y: Tokens.s(22)
                        width: parent.width
                        text: keyPage.k?.name ?? "PRESS ANY KEY"
                        elide: Text.ElideRight
                        color: keyPage.k ? Colours.displayUranium : Colours.displayLabel
                        font.pixelSize: Tokens.font.px(30)
                        font.weight: Font.Bold
                    }
                }

                Grid {
                    columns: 2
                    columnSpacing: Tokens.s(10)
                    rowSpacing: Tokens.s(6)

                    Repeater {
                        model: {
                            const k = keyPage.k;
                            return [["KEYSYM", k ? `${k.name}  ${root.hex(k.sym, 4)}` : "—"], ["TYPES", !k ? "—" : k.text === "" ? "NOTHING" : k.text.charCodeAt(0) < 32 || k.text.charCodeAt(0) === 127 ? "CONTROL " + root.hex(k.text.charCodeAt(0), 2) : `“${k.text}”  U+${k.text.codePointAt(0).toString(16).toUpperCase().padStart(4, "0")}`], ["XKB KEYCODE", k ? String(k.code) : "—"], ["EVDEV CODE", k ? `${k.code - 8}  ${root.hex(k.code - 8, 2)}` : "—"], ["QT KEY", k ? `${k.qtName || "?"}  ${root.hex(k.qt, 2)}` : "—"], ["MODIFIERS", !k ? "—" : k.mods.length ? k.mods.join(" + ") : "NONE"]];
                        }

                        Item {
                            id: fact

                            required property var modelData

                            width: Math.floor((keyPage.width - Tokens.s(10)) / 2)
                            height: Tokens.s(40)

                            CutBox {
                                anchors.fill: parent
                                tl: Tokens.s(6)
                                br: Tokens.s(6)
                                color: Colours.crust
                                borderColor: Colours.edge
                            }
                            Txt {
                                x: Tokens.s(10)
                                y: Tokens.s(5)
                                text: fact.modelData[0]
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                            Txt {
                                x: Tokens.s(10)
                                y: Tokens.s(20)
                                width: parent.width - Tokens.s(10) * 2
                                text: fact.modelData[1]
                                elide: Text.ElideRight
                                color: Colours.text
                                font.pixelSize: Tokens.font.small
                                font.weight: Font.Bold
                            }
                        }
                    }
                }

                // the keys before it, newest first
                Item {
                    width: parent.width
                    height: Tokens.s(24)

                    Row {
                        spacing: Tokens.s(6)

                        Repeater {
                            model: root.keyTrail

                            Rectangle {
                                id: chip

                                required property string modelData
                                required property int index

                                width: Math.min(Tokens.s(110), chipText.implicitWidth + Tokens.s(14))
                                height: Tokens.s(24)
                                color: "transparent"
                                border.color: index === 0 ? Colours.peach : Colours.edge
                                border.width: 1
                                opacity: 1 - index * 0.11

                                Txt {
                                    id: chipText

                                    anchors.centerIn: parent
                                    width: Math.min(implicitWidth, Tokens.s(110) - Tokens.s(14))
                                    text: chip.modelData
                                    elide: Text.ElideRight
                                    color: chip.index === 0 ? Colours.bright : Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                        }
                    }
                    Txt {
                        visible: root.keyTrail.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: "NO KEYS ON THE TRACE"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Txt {
                    width: parent.width
                    text: (root.escapeArmed ? "ESC AGAIN TO " : "ESC TWICE TO ") + (root.openedOn === "tools" ? "GO BACK" : "CLOSE") + "  ·  COMPOSITOR BINDS DON'T ARRIVE"
                    label: true
                    elide: Text.ElideRight
                    color: root.escapeArmed ? Colours.hazard : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }

            // ---- the clipboard ----
            Item {
                id: clipPage

                visible: root.onClipboard
                width: Tokens.s(680)
                height: clipFooter.y + clipFooter.height

                Item {
                    id: field

                    width: parent.width
                    height: Tokens.s(38)

                    CutBox {
                        anchors.fill: parent
                        tl: Tokens.s(8)
                        br: Tokens.s(8)
                        color: Colours.frame
                        borderColor: search.activeFocus ? Colours.alpha(Colours.ion, 0.6) : Colours.edgeStrong
                    }
                    TextReach {
                        field: search
                    }
                    Txt {
                        id: prompt

                        x: Tokens.s(14)
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">"
                        color: Colours.ion
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                    }
                    TextInput {
                        id: search
                        TextScroll {}

                        Keys.forwardTo: [searchVim]

                        VimField {
                            id: searchVim

                            out: root.isOpen && root.onClipboard
                        }

                        anchors.left: prompt.right
                        anchors.leftMargin: Tokens.s(10)
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.s(14)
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

                    y: field.height + Tokens.s(10)
                    width: Tokens.s(360)
                    height: Tokens.s(340)

                    Rectangle {
                        anchors.fill: parent
                        color: Colours.alpha(Colours.crust, 0.5)
                        border.color: Colours.edge
                        border.width: 1
                    }

                    ListView {
                        id: list

                        anchors.fill: parent
                        anchors.margins: Tokens.s(3)
                        clip: true
                        model: root.clipResults
                        boundsBehavior: Flickable.StopAtBounds
                        highlightFollowsCurrentItem: false
                        onCurrentIndexChanged: if (currentIndex >= 0)
                            positionViewAtIndex(currentIndex, ListView.Contain)

                        delegate: ClipRow {}

                        Coast {
                            target: list
                        }
                    }

                    Rectangle {
                        visible: list.contentHeight > list.height
                        x: parent.width - 2
                        y: list.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(Tokens.s(12), list.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.ion, 0.6)
                    }

                    Txt {
                        anchors.centerIn: parent
                        width: parent.width - Tokens.s(40)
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

                    x: listBox.width + Tokens.s(10)
                    y: listBox.y
                    width: parent.width - x
                    height: listBox.height
                    entry: root.clipResults[list.currentIndex] ?? null
                }

                Item {
                    id: clipFooter

                    y: listBox.y + listBox.height + Tokens.s(10)
                    width: parent.width
                    height: Tokens.s(40)

                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: (Config.tools.paste ? "↵ PASTE   ⇧↵ COPY" : "↵ COPY") + "   ⇧DEL ERASE   ESC " + (root.openedOn === "tools" ? "BACK" : "ABORT")
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    HoldButton {
                        anchors.right: parent.right
                        width: Tokens.s(200)
                        height: Tokens.s(40)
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
        readonly property real travel: tkMouse.pressed ? Tokens.s(3) : 0

        width: Tokens.s(176)
        height: Tokens.s(112)

        CutBox {
            y: Tokens.s(3)
            width: parent.width
            height: parent.height - Tokens.s(3)
            tl: Tokens.s(10)
            br: Tokens.s(10)
            color: Colours.crust
            borderColor: Colours.edge
        }
        Item {
            width: parent.width
            height: parent.height - Tokens.s(3)
            y: tk.travel

            Behavior on y {
                Anim {
                    duration: Tokens.anim.fast
                }
            }

            CutBox {
                anchors.fill: parent
                tl: Tokens.s(10)
                br: Tokens.s(10)
                color: tkMouse.pressed ? Colours.surface0 : tk.selected ? Colours.lampFill(tk.modelData.lamp) : Colours.plateRaised
                borderColor: tk.selected ? tk.modelData.lamp : tkMouse.containsMouse ? Colours.edgeStrong : Colours.edge
            }
            // the lamp strip along the top
            Rectangle {
                x: Tokens.s(14)
                y: Tokens.s(6)
                width: parent.width - Tokens.s(14) * 2
                height: 2
                color: tk.modelData.lamp
                opacity: tk.selected || tkMouse.containsMouse ? 0.9 : 0.25
            }
            Icon {
                x: Tokens.s(14)
                y: Tokens.s(18)
                text: tk.modelData.icon
                size: 32
                fill: tk.selected ? 1 : 0
                color: tk.selected ? tk.modelData.lamp : Colours.label
            }
            // the number to press (the first ten have one)
            Rectangle {
                visible: tk.index < 10
                anchors.right: parent.right
                anchors.rightMargin: Tokens.s(12)
                y: Tokens.s(18)
                width: Tokens.s(20)
                height: Tokens.s(20)
                color: Colours.alpha(Colours.crust, 0.6)
                border.color: tk.selected ? tk.modelData.lamp : Colours.edgeStrong
                border.width: 1

                Txt {
                    anchors.centerIn: parent
                    text: (tk.index + 1) % 10
                    color: tk.selected ? Colours.bright : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    font.weight: Font.Bold
                }
            }
            Column {
                x: Tokens.s(14)
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Tokens.s(12)
                width: parent.width - Tokens.s(14) * 2
                spacing: Tokens.s(3)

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
            onPressed: Sounds.play("key-down")
            onReleased: Sounds.play("key-up")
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
        height: Tokens.s(34)

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            color: row.current ? Colours.alpha(Colours.ion, 0.14) : rowMouse.containsMouse ? Colours.alpha(Colours.overlay0, 0.25) : "transparent"
            border.color: row.current ? Colours.alpha(Colours.ion, 0.6) : "transparent"
            border.width: 1
        }
        Icon {
            id: kindIcon

            x: Tokens.s(10)
            anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.image ? "image" : /^(https?|file):\/\//.test(row.modelData.text) ? "link" : "notes"
            size: 16
            color: row.current ? Colours.ion : Colours.engraving
        }
        Txt {
            x: kindIcon.x + kindIcon.width + Tokens.s(10)
            anchors.verticalCenter: parent.verticalCenter
            width: erase.x - x - Tokens.s(6)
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
            anchors.rightMargin: Tokens.s(6)
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.s(24)
            height: Tokens.s(24)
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

                SetTip {
                    want: eraseMouse.containsMouse
                    text: "Erase this one"
                }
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
                    decoder.command = ["sh", "-c", '[ -s "$2" ] || { umask 077; mkdir -p -m 700 -- "${2%/*}" && printf "%s" "$1" | cliphist decode > "$2.part" && mv -- "$2.part" "$2"; }', "sh", e.line, path];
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
            tr: Tokens.s(8)
            bl: Tokens.s(8)
            color: Colours.alpha(Colours.crust, 0.5)
            borderColor: Colours.edge
        }
        Txt {
            id: roHead

            x: Tokens.s(12)
            y: Tokens.s(8)
            text: !ro.entry ? "READOUT" : ro.entry.image ? "IMAGE · " + ro.entry.kind.toUpperCase() : "TEXT · " + (ro.full ? ro.full.length + (ro.full.length >= 8000 ? "+" : "") + " CHARS" : "…")
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Rectangle {
            x: Tokens.s(12)
            y: roHead.y + roHead.height + Tokens.s(6)
            width: parent.width - Tokens.s(12) * 2
            height: 1
            color: Colours.edge
        }
        Item {
            id: roBody

            x: Tokens.s(12)
            y: roHead.y + roHead.height + Tokens.s(14)
            width: parent.width - Tokens.s(12) * 2
            height: parent.height - y - Tokens.s(12)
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
