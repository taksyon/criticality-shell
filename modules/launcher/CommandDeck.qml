// modules/launcher/CommandDeck.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The launcher's commands: a line starting with ":" lists them, and a
// command's name opens its own view.
//   :wallpaper [filter]   the images in wallpaper.directory, as plates,
//                         after a few flat colours; `:wallpaper #1a1b26`
//                         offers that colour, and `:wallpaper colour`
//                         (the PICK A COLOUR plate) is the colour selector
//   :scheme [filter]      the colour schemes, with swatches
//   :nix <words>          the package catalogue (NixStore): Enter opens a
//                         terminal in a shell that has the package,
//                         Shift+Enter runs it
//   :pass <words>         the password manager (Vault): Enter copies the
//                         password, Shift+Enter the user name, Ctrl+Enter
//                         the one-time code
//   :plant                the plant room: generations, inputs, the store
//   :displays             the displays window: arrangement, modes, scale
//   :files :mimic         the file manager (Fuel handling), every workspace
//                         at once
//   :edit                 the text editor (Procedures)
//   :assistant            the assistant (Claude) in a window of its own
//   :log <text>           a note on today's page of the shift log; `:log`
//                         alone opens the log
//   :wo <text>            hang a work order: routine, or `:wo --urgent
//                         <text>` (--low, --routine, --priority, --urgent);
//                         `:wo --search <words>` (or -s) lists the open
//                         orders that hold them, Enter shows the card
//   :screenshot :text :colour :emoji :clipboard :cheatsheet :calc :timer
//   :stopwatch :keys :qrread :qrmake :ruler :magnifier :archive :trim
//                         the tool rack's instruments, each by itself
//   :term                 the dashboard's terminal tray
//   :settings :network :bluetooth :alarms
//                         the settings, network, Bluetooth and alarm
//                         history windows
// Enter on a command fills it in, or runs it if it is a tool (`tool`: its
// key on the rack); on a wallpaper or a scheme, applies it (the launcher
// stays out, so you can see it and pick again).
Item {
    id: root

    // the command line, ":" and all
    required property string query
    required property int rowHeight
    // the launcher is out: a colour is only tried on the wallpaper then
    property bool active: true

    // fill in the command line
    signal complete(string text)
    // run one of the tool rack's tools, by its key there
    signal tool(string key)
    // done with the launcher (a package started, a password copied)
    signal finished

    readonly property var commands: [
        {
            name: "wallpaper",
            icon: "wallpaper",
            detail: "Change the wallpaper"
        },
        {
            name: "scheme",
            icon: "palette",
            detail: "Change the colour scheme"
        },
        {
            name: "nix",
            icon: "deployed_code",
            detail: "Packages: search nixpkgs, try one in a shell"
        },
        {
            name: "pass",
            icon: "key",
            detail: "Passwords: copy one from your password manager"
        },
        {
            name: "plant",
            icon: "factory",
            detail: "Plant room: generations, flake inputs, the store's waste",
            tool: "plant"
        },
        {
            name: "displays",
            icon: "desktop_windows",
            detail: "Displays: arrangement, resolution, scale, rotation, mirroring",
            tool: "displays"
        },
        {
            name: "files",
            icon: "folder_open",
            detail: "Fuel handling: the shell's file manager",
            tool: "files"
        },
        {
            name: "edit",
            icon: "code",
            detail: "Procedures: the text editor",
            tool: "editor"
        },
        {
            name: "assistant",
            icon: "forum",
            detail: "Assistant: Claude in a window of its own",
            tool: "assistant"
        },
        {
            name: "mimic",
            icon: "grid_view",
            detail: "Mimic panel: every workspace at once",
            tool: "mimic"
        },
        {
            name: "log",
            icon: "menu_book",
            detail: "Shift log: write a note on today's page"
        },
        {
            name: "wo",
            icon: "label",
            detail: "Work order: hang a tag-out card (--low, --priority, --urgent), or --search the open ones"
        },
        {
            name: "screenshot",
            icon: "screenshot_region",
            detail: "Screenshot a region, window or screen",
            tool: "shot"
        },
        {
            name: "text",
            icon: "document_scanner",
            detail: "Text grab: read the text in a region (OCR)",
            tool: "text"
        },
        {
            name: "colour",
            icon: "colorize",
            detail: "Colour pick: sample a pixel",
            tool: "colour"
        },
        {
            name: "emoji",
            icon: "add_reaction",
            detail: "Emoji and symbols",
            tool: "emoji"
        },
        {
            name: "clipboard",
            icon: "content_paste",
            detail: "Clipboard history",
            tool: "clipboard"
        },
        {
            name: "cheatsheet",
            icon: "keyboard",
            detail: "Keybinds and gestures",
            tool: "cheatsheet"
        },
        {
            name: "calc",
            icon: "calculate",
            detail: "Calculator",
            tool: "calc"
        },
        {
            name: "timer",
            icon: "hourglass_top",
            detail: "Timer: a countdown with a bell",
            tool: "timer"
        },
        {
            name: "stopwatch",
            icon: "timer",
            detail: "Stopwatch: laps and splits",
            tool: "stopwatch"
        },
        {
            name: "keys",
            icon: "keyboard_keys",
            detail: "Key trace: identify the key you press",
            tool: "keys"
        },
        {
            name: "qrread",
            icon: "qr_code_scanner",
            detail: "QR read: decode a QR code in a region",
            tool: "qrread"
        },
        {
            name: "qrmake",
            icon: "qr_code_2",
            detail: "QR make: the clipboard as a QR code",
            tool: "qrmake"
        },
        {
            name: "ruler",
            icon: "straighten",
            detail: "Ruler: pixels between two points",
            tool: "ruler"
        },
        {
            name: "magnifier",
            icon: "zoom_in",
            detail: "Magnifier: a lens on the screen",
            tool: "magnifier"
        },
        {
            name: "archive",
            icon: "photo_library",
            detail: "Archive: screenshots and recordings",
            tool: "archive"
        },
        {
            name: "hash",
            icon: "fingerprint",
            detail: "Checksum: MD5 and SHA sums of a text or file",
            tool: "hash"
        },
        {
            name: "scratch",
            icon: "data_object",
            detail: "Scratch pad: base64, URL encoding, JSON",
            tool: "scratch"
        },
        {
            name: "regex",
            icon: "regular_expression",
            detail: "Regex: try a pattern on a text",
            tool: "regex"
        },
        {
            name: "trim",
            icon: "content_cut",
            detail: "Trim: cut the ends off a video",
            tool: "trim"
        },
        {
            name: "settings",
            icon: "tune",
            detail: "Settings: every key of shell.json",
            tool: "settings"
        },
        {
            name: "network",
            icon: "lan",
            detail: "Network settings: devices, addresses, saved connections",
            tool: "network"
        },
        {
            name: "bluetooth",
            icon: "bluetooth",
            detail: "Bluetooth settings: adapters and every known device",
            tool: "bluetooth"
        },
        {
            name: "alarms",
            icon: "history",
            detail: "Alarm history: the annunciator's record, the journal, the shell's log",
            tool: "alarms"
        },
        {
            name: "term",
            icon: "terminal",
            detail: "Terminal: the tray under the dashboard",
            tool: "term"
        }
    ]

    readonly property var schemeNotes: ({
            dark: "REACTOR HALL: BLACK PLATE, LIT LAMPS",
            light: "DAY SHIFT: INSTRUMENT-GREY PAINT",
            "dark-grey": "HOT CELL: GUNMETAL AND CHROME, CORIUM AND CHERENKOV LAMPS",
            "light-grey": "RADIOCHEMISTRY LAB: AGATE GREY, TREFOIL AND HEAVY-WATER INKS",
            "dark-high-contrast": "EMERGENCY LIGHTING: BLACK PLATE, WHITE LEGENDS, 7:1 LAMPS",
            "light-high-contrast": "SURVEY SHEET: WHITE PLATE, BLACK INK, 7:1 LEGENDS",
            "dark-sanrio": "SLEEPOVER: PLUM-BLACK PLATE, BOW PINK, CUSTARD AND CLOUD-BLUE LAMPS",
            "light-sanrio": "STRAWBERRY MILK: PINK PLATE, PLUM INK, RIBBON-RED LEGENDS",
            "tokyo-night": "THE NIGHT STYLE: INK-BLUE PLATE, NEON LAMPS",
            "tokyo-night-day": "THE DAY STYLE: BLUE-GREY PLATE, BLUE INK",
            "github-dark": "BLUE-BLACK PLATE, PRIMER'S LAMPS",
            "github-light": "WHITE PLATE, PRIMER'S INKS",
            "one-dark": "ATOM'S: SLATE PLATE, SOFT LAMPS",
            "one-light": "ATOM'S: OFF-WHITE PLATE, CLEAR INKS",
            "gruvbox-dark": "MEDIUM: CHARCOAL PLATE, RETRO LAMPS",
            "gruvbox-light": "MEDIUM: CREAM PLATE, FADED INKS",
            "catppuccin-mocha": "THE DARKEST FLAVOUR: PASTEL LAMPS",
            "catppuccin-latte": "THE LIGHT FLAVOUR: PASTEL INKS",
            wallpaper: "DRAWN FROM THE WALLPAPER IMAGE ON SHOW"
        })

    // ":wall paper" -> word "wall", arg "paper"
    readonly property string body: query.replace(/^:/, "")
    readonly property string word: body.split(/\s+/)[0].toLowerCase()
    readonly property string arg: body.includes(" ") ? body.slice(body.indexOf(" ") + 1).trim().toLowerCase() : ""
    // the same, its case kept (a note keeps the case it was typed in)
    readonly property string rawArg: body.includes(" ") ? body.slice(body.indexOf(" ") + 1).trim() : ""
    // what is searched for in the work orders (`:wo --search fan`, `-s`
    // for short): the words, "" for all of them; null when it is not a
    // search
    readonly property var woSearch: {
        const m = /^(?:--search|-s)(?:\s+(.*))?$/i.exec(rawArg);
        return m ? (m[1] ?? "").trim() : null;
    }
    readonly property string view: commands.some(c => c.name === word && !c.tool) ? word : "commands"

    // `:wallpaper colour`: the colour selector in place of the plates. A
    // hex after it (`:wallpaper colour #1a1b26`) sets it.
    readonly property bool picking: view === "wallpaper" && /^colou?r(\s|$)/.test(arg)
    readonly property string pickArg: picking ? arg.replace(/^colou?r\s*/, "") : ""
    readonly property ColourChooser chooser: selector.item as ColourChooser
    // what the selector starts on: the colour that is on, or under an
    // image the scheme's own
    function startColour(): string {
        const c = Wallpapers.solid && Wallpapers.colour !== "scheme" ? Wallpapers.colour : Colours.background.toString();
        return Wallpapers.parseColour(c.length === 9 ? "#" + c.slice(3) : c) || "#000000";
    }
    onPickArgChanged: Qt.callLater(typed)
    // a hex typed after `colour` moves the selector to it
    function typed(): void {
        const c = Wallpapers.parseColour(pickArg);
        if (!chooser || !c || c === "scheme" || c === chooser.hex)
            return;
        chooser.load(c);
        chooser.dirty = true;
    }
    // a key for the selector; false if it isn't one of its own
    function pickKey(key: int, mods: int, vim: bool): bool {
        if (!picking || !chooser)
            return false;
        if (key === Qt.Key_Escape) {
            complete(":wallpaper ");
            return true;
        }
        return chooser.key(key, mods, vim);
    }
    // The wallpaper tries the colour on while it is being chosen; nothing
    // is stored until Enter, and Escape (or the launcher going away)
    // leaves what was on.
    Binding {
        target: Wallpapers
        property: "preview"
        value: root.chooser?.hex ?? ""
        when: root.picking && root.active && (root.chooser?.dirty ?? false)
    }

    readonly property var results: {
        if (picking)
            return [];
        if (view === "wallpaper")
            return [...flats.filter(c => !arg || flatLabel(c).toLowerCase().includes(arg)), ...Wallpapers.files.filter(f => !arg || f.slice(Wallpapers.directory.length).toLowerCase().includes(arg))];
        if (view === "scheme")
            return Colours.schemes.filter(s => !arg || Colours.schemeLabel(s).toLowerCase().includes(arg));
        if (view === "nix")
            return arg.length < 2 ? [] : NixStore.found;
        if (view === "pass")
            return Vault.query(arg);
        if (view === "log")
            return rawArg ? [{
                    name: "log " + rawArg,
                    icon: "edit_note",
                    detail: "Write to today's page, stamped " + ShiftLog.stamp(new Date())
                }] : [{
                    name: "log",
                    icon: "menu_book",
                    detail: "Open the shift log",
                    open: true
                }];
        if (view === "wo" && woSearch !== null) {
            // :wo --search <words>: the open orders that hold them, and
            // never a new one
            const hits = ShiftLog.search(woSearch);
            return hits.length > 0 ? hits.map(o => ({
                        name: o.title,
                        bare: true,
                        icon: "label",
                        detail: (ShiftLog.priorities.find(p => p.key === o.priority)?.name ?? "ROUTINE") + (o.description ? "  ·  " + o.description.replace(/\s+/g, " ") : ""),
                        order: o.id
                    })) : [{
                    name: "NO OPEN WORK ORDER HOLDS THAT",
                    bare: true,
                    icon: "search_off",
                    detail: "Enter does nothing here: nothing is hung from a search",
                    order: ""
                }];
        }
        if (view === "wo") {
            // the card as it will hang: its title, and the priority read
            // from a --flag (or a leading !) in what is typed
            const order = ShiftLog.parseOrder(rawArg);
            return order.title ? [{
                    name: "wo " + order.title,
                    icon: "label",
                    detail: "Hang this work order: " + (ShiftLog.priorities.find(p => p.key === order.priority)?.name ?? "ROUTINE")
                }] : [];
        }
        // (:edit and :assistant only while theirs is on)
        return commands.filter(c => c.name.startsWith(word) && (c.tool !== "editor" || Config.editor.enabled) && (c.tool !== "assistant" || Config.assistant.enabled));
    }
    // The flat colours :wallpaper offers ahead of the images: "pick" (the
    // way into the colour selector), "scheme" (the scheme's background,
    // whichever scheme is on), two of this scheme's own, and the one on
    // now. A hex typed after the command is offered by itself. They share
    // the list with the image paths, which all start with "/".
    readonly property var flats: {
        const typed = Wallpapers.parseColour(arg);
        if (arg.startsWith("#"))
            return typed ? [typed] : [];
        const own = ["scheme", Colours.surface1.toString(), Colours.secondaryContainer.toString()];
        return ["pick", ...(Wallpapers.solid && !own.includes(Wallpapers.colour) ? [Wallpapers.colour, ...own] : own)];
    }
    function isFlat(r: string): bool {
        return !r.startsWith("/");
    }
    function flatLabel(c: string): string {
        return c === "pick" ? "PICK A COLOUR" : c === "scheme" ? "SCHEME COLOUR" : "COLOUR " + c.toUpperCase();
    }
    readonly property int count: results.length
    property int currentIndex: 0
    // false: the picked row is not marked (the launcher's `marked`)
    property bool marked: true

    readonly property string title: picking ? "COLOUR SELECTOR" : view === "wallpaper" ? "WALLPAPER BANK" : view === "scheme" ? "COLOUR SCHEMES" : view === "nix" ? "PACKAGE CATALOGUE" : view === "pass" ? "KEY CABINET" + (Vault.managerName ? " · " + Vault.managerName : "") : view === "log" ? "SHIFT LOG" : view === "wo" ? "WORK ORDERS" : "COMMAND LINE"
    readonly property string tally: picking ? (chooser?.hex.toUpperCase() ?? "") : view === "wallpaper" ? (Wallpapers.scanning && count === 0 ? "SCANNING…" : count + (count === 1 ? " PLATE" : " PLATES")) : view === "scheme" ? count + (count === 1 ? " SCHEME" : " SCHEMES") : view === "nix" ? (NixStore.searching ? "SEARCHING…" : count + (count === 1 ? " PACKAGE" : " PACKAGES")) : view === "pass" ? (Vault.loading ? "READING…" : count + (count === 1 ? " KEY" : " KEYS")) : view === "wo" && woSearch !== null ? (results.length > 0 && results[0].order ? count + (count === 1 ? " ORDER" : " ORDERS") : "0 ORDERS") : count + (count === 1 ? " COMMAND" : " COMMANDS")
    readonly property string keys: picking ? "←→ HUE   ↑↓ SAT   ⇧↑↓ LEVEL   ↵ SET   ESC BACK" : view === "commands" ? "↑↓ SELECT   ↵ CHOOSE   ESC ABORT" : view === "wallpaper" ? "↑↓ ⇥ SELECT   ↵ APPLY   ESC ABORT" : view === "nix" ? "↑↓ SELECT   ↵ SHELL   ⇧↵ RUN   ESC ABORT" : view === "pass" ? "↵ PASSWORD   ⇧↵ USER   ^↵ CODE   ESC ABORT" : view === "wo" && woSearch !== null ? "↑↓ SELECT   ↵ SHOW   ESC ABORT" : view === "log" || view === "wo" ? "↵ WRITE   ESC ABORT" : "↑↓ SELECT   ↵ APPLY   ESC ABORT"

    // the package search goes as the words are typed (debounced there)
    onArgChanged: if (view === "nix")
        NixStore.search(arg)
    // the password list is read when :pass opens, and let go with the
    // launcher
    onActiveChanged: if (!active)
        Vault.forget()

    onViewChanged: {
        if (view === "wallpaper")
            Wallpapers.refresh();
        else if (view === "scheme")
            Colours.loadPreviews();
        else if (view === "nix")
            NixStore.search(arg);
        else if (view === "pass")
            Vault.want();
        if (view !== "nix")
            NixStore.search("");
        currentIndex = 0;
        reset();
    }
    onResultsChanged: {
        // land on the one that's on, the first time the view opens
        let i = 0;
        if (view === "wallpaper")
            i = Math.max(0, results.indexOf(Wallpapers.solid ? Wallpapers.colour : Wallpapers.current));
        else if (view === "scheme")
            i = Math.max(0, results.indexOf(Colours.current));
        currentIndex = arg ? 0 : (currentIndex > 0 && currentIndex < count ? currentIndex : i);
        reset();
    }
    function reset(): void {
        Qt.callLater(() => {
            if (view === "wallpaper")
                grid.positionViewAtIndex(currentIndex, GridView.Contain);
            else
                list.positionViewAtIndex(currentIndex, ListView.Contain);
        });
    }

    // dx: Tab / Shift+Tab, a cell at a time; dy: the arrows, a row at a time
    function move(dx: int, dy: int): void {
        if (count === 0)
            return;
        const step = view === "wallpaper" ? dx + dy * grid.columns : dx + dy;
        currentIndex = Math.max(0, Math.min(count - 1, currentIndex + step));
        reset();
    }

    // how: 0 Enter, 1 Shift+Enter, 2 Ctrl+Enter
    function activate(index: int, how: int): void {
        if (picking) {
            // stored while the wallpaper still shows it tried on, so the
            // one takes over from the other with nothing in between
            // untouched, Enter stores nothing: under an image or "scheme"
            // it would put a colour nobody chose in their place
            if (chooser && (!chooser.dirty || Wallpapers.setColour(chooser.hex)))
                complete(":wallpaper ");
            return;
        }
        const r = results[index < 0 ? currentIndex : index];
        if (r === undefined)
            return;
        if (index >= 0)
            currentIndex = index;
        if (r === "pick")
            complete(":wallpaper colour ");
        else if (view === "wallpaper" && isFlat(r))
            Wallpapers.setColour(r);
        else if (view === "wallpaper")
            Wallpapers.set(r);
        else if (view === "scheme")
            Colours.setScheme(r);
        else if (view === "nix") {
            if (how === 1)
                NixStore.runPackage(r.attr);
            else
                NixStore.shellWith(r.attr);
            finished();
        } else if (view === "pass") {
            Vault.copy(r, how === 1 ? "user" : how === 2 ? "otp" : "password");
            finished();
        } else if (view === "log") {
            if (r.open)
                ShiftLog.show(ShiftLog.todayKey());
            else if (ShiftLog.add(rawArg, "", ""))
                Sounds.play("key-down");
            finished();
        } else if (view === "wo" && woSearch !== null) {
            // found, not hung: the log comes up with the card in view
            if (!r.order)
                return;
            ShiftLog.seek(r.order);
            finished();
        } else if (view === "wo") {
            if (ShiftLog.addOrder(rawArg, ""))
                Sounds.play("lever-on");
            finished();
        } else if (r.tool)
            tool(r.tool);
        else
            complete(":" + r.name + " ");
    }

    // ---- commands and schemes: rows -------------------------------------
    ListView {
        id: list

        anchors.fill: parent
        visible: root.view !== "wallpaper"
        clip: true
        model: root.view === "wallpaper" ? [] : root.results
        currentIndex: root.currentIndex
        boundsBehavior: Flickable.StopAtBounds

        delegate: Item {
            id: row

            required property var modelData
            required property int index
            readonly property bool current: root.marked && index === root.currentIndex
            readonly property bool isScheme: root.view === "scheme"
            readonly property bool isPackage: root.view === "nix"
            readonly property bool isKey: root.view === "pass"
            readonly property var swatch: isScheme ? Colours.peek(modelData) : ({})

            width: ListView.view.width
            height: root.rowHeight

            Rectangle {
                anchors.fill: parent
                anchors.rightMargin: Tokens.s(6)
                color: row.current ? Colours.alpha(Colours.hazard, 0.1) : "transparent"
                border.color: row.current ? Colours.alpha(Colours.hazard, 0.45) : "transparent"
                border.width: 1
            }
            Rectangle {
                visible: row.current
                width: 2
                height: parent.height
                color: Colours.hazard
            }

            Icon {
                visible: !row.isScheme
                x: Tokens.s(16)
                anchors.verticalCenter: parent.verticalCenter
                text: row.isScheme ? "" : row.isPackage ? "deployed_code" : row.isKey ? "key" : row.modelData.icon
                size: 22
                color: row.current ? Colours.hazard : Colours.label
            }

            // the scheme's own colours: frame, plate, text, and the lamps
            Row {
                id: chips

                visible: row.isScheme
                x: Tokens.s(14)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s(3)

                Repeater {
                    model: row.isScheme ? ["crust", "base", "text", "primary", "secondary", "tertiary", "success"] : []

                    Rectangle {
                        required property string modelData

                        width: Tokens.s(12)
                        height: Tokens.s(22)
                        color: row.swatch[modelData] ?? Colours.surface1
                        border.width: 1
                        border.color: Colours.edgeStrong
                    }
                }
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: row.isScheme ? Tokens.s(14) + chips.width + Tokens.s(14) : Tokens.s(52)
                anchors.right: tag.left
                anchors.rightMargin: Tokens.s(12)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Txt {
                    width: parent.width
                    text: row.isScheme ? Colours.schemeLabel(row.modelData).toUpperCase() : row.isPackage ? row.modelData.attr + (row.modelData.version ? "  " + row.modelData.version : "") : row.isKey || row.modelData.bare ? row.modelData.name : ":" + row.modelData.name
                    elide: Text.ElideRight
                    font.pixelSize: Tokens.font.px(15)
                    color: row.current ? Colours.bright : Colours.text
                }
                Txt {
                    width: parent.width
                    visible: text.length > 0
                    text: row.isPackage ? row.modelData.description : row.isKey ? [row.modelData.user, row.modelData.folder].filter(t => t).join(" · ") : !row.isScheme ? row.modelData.detail : root.schemeNotes[row.modelData] ?? row.modelData
                    elide: Text.ElideMiddle
                    label: true
                    font.pixelSize: Tokens.font.tiny
                    color: row.current ? Colours.alpha(Colours.hazard, 0.9) : Colours.engraving
                }
            }

            Txt {
                id: tag

                anchors.right: parent.right
                anchors.rightMargin: Tokens.s(16)
                anchors.verticalCenter: parent.verticalCenter
                text: row.isScheme && Colours.current === row.modelData ? "ACTIVE" : !row.current ? "" : row.isScheme ? "APPLY ↵" : row.isPackage ? "SHELL ↵" : row.isKey ? "COPY ↵" : "↵"
                label: true
                font.pixelSize: Tokens.font.tiny
                color: row.isScheme && Colours.current === row.modelData ? Colours.uranium : Colours.hazard
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: m => root.activate(row.index, (m.modifiers & Qt.ShiftModifier) ? 1 : (m.modifiers & Qt.ControlModifier) ? 2 : 0)
            }
        }

        Coast {
            target: list
        }
    }

    // ---- wallpapers: plates in a grid ----------------------------------
    GridView {
        id: grid

        readonly property int columns: 3

        anchors.fill: parent
        anchors.rightMargin: Tokens.s(6)
        visible: root.view === "wallpaper" && !root.picking
        clip: true
        model: root.view === "wallpaper" ? root.results : []
        cellWidth: Math.floor(width / columns)
        cellHeight: Math.round(cellWidth * 0.66)
        currentIndex: root.currentIndex
        boundsBehavior: Flickable.StopAtBounds

        delegate: Item {
            id: plate

            required property string modelData
            required property int index
            readonly property bool current: root.marked && index === root.currentIndex
            readonly property bool flat: root.isFlat(modelData)
            // the way into the colour selector
            readonly property bool pick: modelData === "pick"
            readonly property bool on: flat ? modelData === Wallpapers.colour : modelData === Wallpapers.current

            width: grid.cellWidth
            height: grid.cellHeight

            Item {
                id: frame

                anchors.fill: parent
                anchors.margins: Tokens.s(4)

                Rectangle {
                    visible: plate.flat
                    anchors.fill: parent
                    anchors.margins: 2
                    anchors.bottomMargin: Tokens.s(20)
                    color: !plate.flat ? "transparent" : plate.pick ? Colours.crust : plate.modelData === "scheme" ? Colours.background : plate.modelData

                    ColourWheel {
                        visible: plate.pick
                        anchors.centerIn: parent
                        width: plate.pick ? Math.max(0, Math.min(parent.width, parent.height) - Tokens.s(6) * 2) : 0
                        height: width
                        bezel: 0
                        interactive: false
                    }
                }

                Image {
                    visible: !plate.flat
                    anchors.fill: parent
                    anchors.margins: 2
                    anchors.bottomMargin: Tokens.s(20)
                    source: plate.flat ? "" : "file://" + plate.modelData
                    sourceSize.width: 320
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    opacity: status === Image.Ready ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation { duration: 160 }
                    }
                }

                Txt {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Tokens.s(4)
                    text: plate.flat ? root.flatLabel(plate.modelData) : plate.modelData.replace(/.*\//, "").replace(/\.[^.]*$/, "")
                    elide: Text.ElideMiddle
                    label: true
                    font.pixelSize: Tokens.font.tiny
                    color: plate.current ? Colours.bright : Colours.engraving
                }

                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    border.width: plate.current ? 2 : 1
                    border.color: plate.current ? Colours.hazard : plate.on ? Colours.uranium : Colours.edgeStrong
                }
                // the one on now
                Rectangle {
                    visible: plate.on
                    x: Tokens.s(6)
                    y: Tokens.s(6)
                    width: onTxt.implicitWidth + Tokens.s(10)
                    height: Tokens.s(16)
                    color: Colours.alpha(Colours.frame, 0.85)
                    border.width: 1
                    border.color: Colours.uranium

                    Txt {
                        id: onTxt

                        anchors.centerIn: parent
                        text: "ON"
                        label: true
                        font.pixelSize: Tokens.font.tiny
                        color: Colours.uranium
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.activate(plate.index, 0)
            }
        }

        Coast {
            target: grid
        }
    }

    // ---- the colour selector, only while it is asked for ----------------
    Loader {
        id: selector

        anchors.fill: parent
        active: root.picking
        sourceComponent: ColourChooser {
            // gone back to the plain command once worked by hand: a hex
            // left on the line would no longer be the colour
            onTouched: if (root.pickArg)
                root.complete(":wallpaper colour ")
            Component.onCompleted: {
                base = root.startColour();
                load(base);
                root.typed();
            }
        }
    }

    readonly property string nixNote: arg.length < 2 ? "NAME A PACKAGE: :nix ripgrep" : NixStore.searching ? (NixStore.warm ? "SEARCHING " : "READING THE CATALOGUE (A MINUTE THE FIRST TIME): ") + NixStore.catalogue.toUpperCase() : NixStore.searchError ? NixStore.searchError.toUpperCase() : "NO SUCH PACKAGE"
    readonly property string passNote: Vault.error || (Vault.loading || !Vault.probed ? "OPENING THE CABINET… (YOUR MANAGER MAY ASK TO UNLOCK)" : "NO SUCH KEY")

    // a rod at the right edge: how far down you are
    Rectangle {
        readonly property Flickable view: root.view === "wallpaper" ? grid : list
        visible: view.contentHeight > view.height
        x: parent.width - 2
        y: view.visibleArea.yPosition * parent.height
        width: 2
        height: Math.max(Tokens.s(12), view.visibleArea.heightRatio * parent.height)
        color: Colours.alpha(Colours.hazard, 0.6)
    }

    Txt {
        // under the colours, when those are all there is
        readonly property bool bare: root.view === "wallpaper" && !root.arg && root.results.every(r => root.isFlat(r))

        anchors.horizontalCenter: parent.horizontalCenter
        y: bare ? Math.max(grid.cellHeight * Math.ceil(root.count / grid.columns) + Tokens.s(16), (parent.height - height) / 2) : (parent.height - height) / 2
        width: parent.width - Tokens.s(40)
        horizontalAlignment: Text.AlignHCenter
        visible: (root.count === 0 || bare) && !(root.view === "wallpaper" && Wallpapers.scanning) && !root.picking
        text: root.view === "wallpaper" ? (root.arg.startsWith("#") ? "A COLOUR IS #RGB OR #RRGGBB" : "NO IMAGES IN " + Wallpapers.directory) : root.view === "scheme" ? "NO SUCH SCHEME" : root.view === "nix" ? root.nixNote : root.view === "pass" ? root.passNote : root.view === "wo" ? "NAME THE WORK ORDER: :wo replace the fan" : "NO SUCH COMMAND"
        wrapMode: Text.Wrap
        label: true
        font.pixelSize: Tokens.font.small
        color: Colours.engraving
    }
}
