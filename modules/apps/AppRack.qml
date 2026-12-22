// modules/apps/AppRack.qml
import QtQuick
import qs.config
import qs.services

// The apparatus: every one of the shell's own apps and instruments, as the
// rack (Apparatus.qml) and the launcher's APPARATUS tab show them, which
// ones a search line finds, and how each is started. Not drawn: whoever
// shows the keys (RackKeys) holds one of these.
QtObject {
    id: root

    // the search line
    property string query: ""
    // keys left off by whoever shows them
    property var omit: []

    // The shell's apps, in the order they stand on the rack (not the
    // dashboard, the launcher or the simulator, which have their own ways
    // in). `on`
    // says whether it's there at all (its part of the shell turned on);
    // `words` are more names to find it by; `about` says what it is, in a
    // line (the rack's list shows it).
    readonly property var apps: [
        {
            key: "files",
            icon: "folder_open",
            name: "FILES",
            words: "file manager folders browse",
            about: "Browse folders and manage files",
            lamp: Colours.hazard,
            on: true
        },
        {
            key: "editor",
            icon: "code",
            name: "PROCEDURES",
            words: "editor text code procedures",
            about: "The shell's text and code editor",
            lamp: Colours.coolant,
            on: Config.editor.enabled
        },
        {
            key: "assistant",
            icon: "forum",
            name: "ASSISTANT",
            words: "claude code ai chat window",
            about: "Talk to Claude in its own window",
            lamp: Colours.peach,
            on: Config.assistant.enabled
        },
        {
            key: "term",
            icon: "terminal",
            name: "TERMINAL",
            words: "shell console command",
            about: "A terminal that drops down from the dashboard",
            lamp: Colours.uranium,
            on: Config.terminal.enabled
        },
        {
            key: "settings",
            icon: "settings",
            name: "SETTINGS",
            words: "preferences config options",
            about: "Every option of the shell, in one window",
            lamp: Colours.overlay0,
            on: true
        },
        {
            key: "grapher",
            icon: "function",
            name: "GRAPHER",
            words: "graph plot graphing calculator maths math",
            about: "Plot functions and explore graphs",
            lamp: Colours.coolant,
            on: true
        },
        {
            key: "calc",
            icon: "calculate",
            name: "CALCULATOR",
            words: "sums bc maths math",
            about: "Quick sums on a pull-out calculator",
            lamp: Colours.coolant,
            on: Config.calculator.enabled
        },
        {
            key: "calendar",
            icon: "calendar_month",
            name: "CALENDAR",
            words: "planner agenda events date",
            about: "Month view, agenda and upcoming events",
            lamp: Colours.sapphire,
            on: Config.calendar.enabled
        },
        {
            key: "timer",
            icon: "hourglass_top",
            name: "TIMER",
            words: "countdown bell chrono",
            about: "Count down to a bell",
            lamp: Colours.sapphire,
            on: Config.timer.enabled
        },
        {
            key: "stopwatch",
            icon: "timer",
            name: "STOPWATCH",
            words: "laps splits chrono",
            about: "Time something, with laps",
            lamp: Colours.sky,
            on: Config.timer.enabled
        },
        {
            key: "shiftlog",
            icon: "menu_book",
            name: "SHIFT LOG",
            words: "journal notes diary work orders todo",
            about: "Your journal, notes and work orders",
            lamp: Colours.peach,
            on: true
        },
        {
            key: "notifs",
            icon: "notifications",
            name: "EVENT LOG",
            words: "notifications messages history",
            about: "Notifications, past and present",
            lamp: Colours.accent,
            on: true
        },
        {
            key: "alarms",
            icon: "warning",
            name: "ALARMS",
            words: "annunciator alarm history",
            about: "History of the annunciator's alarms",
            lamp: Colours.accent,
            on: true
        },
        {
            key: "processes",
            icon: "memory",
            name: "PROCESSES",
            words: "tasks task manager kill cpu top",
            about: "What is running, and what it costs",
            lamp: Colours.hazard,
            on: true
        },
        {
            key: "netmon",
            icon: "radar",
            name: "EFFLUENT",
            words: "network monitor traffic connections sockets ports firewall suspicious netstat",
            about: "Network traffic, connections and suspicious activity",
            lamp: Colours.accent,
            on: true
        },
        {
            key: "units",
            icon: "account_tree",
            name: "UNITS",
            words: "systemd services daemons journal",
            about: "systemd services and their journals",
            lamp: Colours.ion,
            on: true
        },
        {
            key: "storage",
            icon: "storage",
            name: "STORAGE",
            words: "disk usage space drives",
            about: "Disk usage and what fills the drives",
            lamp: Colours.hazard,
            on: true
        },
        {
            key: "displays",
            icon: "desktop_windows",
            name: "DISPLAYS",
            words: "monitors screens resolution scale",
            about: "Arrange monitors, resolution and scale",
            lamp: Colours.blue,
            on: true
        },
        {
            key: "network",
            icon: "wifi",
            name: "NETWORK",
            words: "wifi wi-fi ethernet vpn",
            about: "Wi-Fi, Ethernet and VPN connections",
            lamp: Colours.coolant,
            on: true
        },
        {
            key: "bluetooth",
            icon: "bluetooth",
            name: "BLUETOOTH",
            words: "devices pair headphones",
            about: "Pair and connect Bluetooth devices",
            lamp: Colours.blue,
            on: true
        },
        {
            key: "plant",
            icon: "factory",
            name: "PLANT ROOM",
            words: "updates nixos rebuild flake",
            about: "System updates and NixOS rebuilds",
            lamp: Colours.uranium,
            on: Config.updates.enabled
        },
        {
            key: "mimic",
            icon: "grid_view",
            name: "MIMIC",
            words: "workspaces windows overview",
            about: "Every workspace and window at a glance",
            lamp: Colours.coolant,
            on: true
        },
        {
            key: "tools",
            icon: "handyman",
            name: "TOOL RACK",
            words: "tools instruments",
            about: "All of the small tools on one plate",
            lamp: Colours.hazard,
            on: Config.tools.enabled
        },
        {
            key: "shot",
            icon: "screenshot_region",
            name: "SCREENSHOT",
            words: "capture region window grab",
            about: "Capture a region, a window or the screen",
            lamp: Colours.accent,
            on: Config.tools.enabled
        },
        {
            key: "archive",
            icon: "photo_library",
            name: "ARCHIVE",
            words: "screenshots recordings pictures videos",
            about: "Your screenshots and recordings",
            lamp: Colours.accent,
            on: Config.tools.enabled
        },
        {
            key: "trim",
            icon: "content_cut",
            name: "TRIM",
            words: "video cut crop clip recording editor ends",
            about: "Cut the ends off a recording",
            lamp: Colours.uranium,
            on: Config.tools.enabled
        },
        {
            key: "text",
            icon: "document_scanner",
            name: "TEXT GRAB",
            words: "ocr read text",
            about: "Read text off the screen (OCR)",
            lamp: Colours.coolant,
            on: Config.tools.enabled
        },
        {
            key: "colour",
            icon: "colorize",
            name: "COLOUR PICK",
            words: "color picker pixel hex eyedropper",
            about: "Pick a colour from any pixel",
            lamp: Colours.hazard,
            on: Config.tools.enabled
        },
        {
            key: "clipboard",
            icon: "content_paste",
            name: "CLIPBOARD",
            words: "history copy paste",
            about: "What you copied, to paste again",
            lamp: Colours.ion,
            on: Config.tools.enabled
        },
        {
            key: "emoji",
            icon: "add_reaction",
            name: "EMOJI",
            words: "symbols unicode glyphs",
            about: "Emoji, symbols and glyphs to insert",
            lamp: Colours.uranium,
            on: Config.tools.enabled
        },
        {
            key: "cheatsheet",
            icon: "keyboard",
            name: "CHEATSHEET",
            words: "keys keybinds shortcuts gestures help",
            about: "The shell's keys and gestures",
            lamp: Colours.blue,
            on: Config.tools.enabled
        },
        {
            key: "keys",
            icon: "keyboard_keys",
            name: "KEY TRACE",
            words: "identify key keycode",
            about: "Shows which key you press",
            lamp: Colours.peach,
            on: Config.tools.enabled
        },
        {
            key: "qrread",
            icon: "qr_code_scanner",
            name: "QR READ",
            words: "scan code",
            about: "Scan a QR code on the screen",
            lamp: Colours.coolant,
            on: Config.tools.enabled
        },
        {
            key: "qrmake",
            icon: "qr_code_2",
            name: "QR MAKE",
            words: "make code clipboard",
            about: "Make a QR code from the clipboard",
            lamp: Colours.ion,
            on: Config.tools.enabled
        },
        {
            key: "ruler",
            icon: "straighten",
            name: "RULER",
            words: "measure pixels distance",
            about: "Measure distances on the screen in pixels",
            lamp: Colours.hazard,
            on: Config.tools.enabled
        },
        {
            key: "magnifier",
            icon: "zoom_in",
            name: "MAGNIFIER",
            words: "zoom lens",
            about: "Zoom in on part of the screen",
            lamp: Colours.sky,
            on: Config.tools.enabled
        },
        {
            key: "osk",
            icon: "keyboard_alt",
            name: "KEYBOARD",
            words: "on-screen osk touch typing",
            about: "An on-screen keyboard for touch",
            lamp: Colours.sky,
            on: Osk.enabled
        }
    ]

    // every key that can stand: turned on and not left off (the rack's
    // plate keeps the height of all of these while a search thins them)
    readonly property var available: apps.filter(a => a.on && !omit.includes(a.key))

    // those in the order the rack is set to (RackState.sort): the rack's
    // own, by name either way, the most started first or the last started
    // first (the rack's order among equals, and for those never started)
    readonly property var sorted: {
        const by = RackState.sort;
        if (by === "rack")
            return available;
        const counts = RackState.counts, last = RackState.last;
        const cmp = by === "az" ? (x, y) => x.a.name.localeCompare(y.a.name) : by === "za" ? (x, y) => y.a.name.localeCompare(x.a.name) : by === "used" ? (x, y) => (counts[y.a.key] ?? 0) - (counts[x.a.key] ?? 0) : (x, y) => (last[y.a.key] ?? 0) - (last[x.a.key] ?? 0);
        return available.map((a, i) => ({
                    a: a,
                    i: i
                })).sort((x, y) => cmp(x, y) || x.i - y.i).map(m => m.a);
    }

    // How well an app answers what's typed, lower is better, -1 not at all:
    // 0 the name, 1 the name's start, 2 a word of the name's start, 3 the
    // name's initials ("sl" SHIFT LOG), 4 the key's start, 5 the start of
    // one of the other names (each word typed), 6 every word typed
    // somewhere in the names. Enter starts the first, so the name you can
    // see beats a name you can't ("net": NETWORK before EFFLUENT).
    function rank(a: var, q: string, typed: var): int {
        const name = a.name.toLowerCase();
        const parts = name.split(/\s+/);
        const others = (a.key + " " + a.words).toLowerCase().split(/\s+/);
        const all = parts.concat(others);
        if (name === q)
            return 0;
        if (name.startsWith(q))
            return 1;
        if (name.includes(" " + q))
            return 2;
        const bare = q.replace(/\s+/g, "");
        if (bare.length >= 2 && parts.length >= bare.length && parts.map(p => p[0]).join("").startsWith(bare))
            return 3;
        if (a.key.startsWith(q))
            return 4;
        if (typed.every(w => all.some(p => p.startsWith(w))))
            return 5;
        const hay = name + " " + a.key + " " + a.words.toLowerCase();
        if (typed.every(w => hay.includes(w)))
            return 6;
        return -1;
    }

    // the keys standing: turned on and answering what's typed, the best
    // answers first and the set order among equals (nothing typed: the
    // set order)
    readonly property var shown: {
        const typed = query.toLowerCase().split(/\s+/).filter(w => w.length > 0);
        if (typed.length === 0)
            return sorted;
        const q = typed.join(" ");
        return sorted.map((a, i) => ({
                    a: a,
                    i: i,
                    r: rank(a, q, typed)
                })).filter(m => m.r >= 0).sort((x, y) => x.r - y.r || x.i - y.i).map(m => m.a);
    }
    // start an app (whoever shows the keys puts itself away first)
    function launch(key: string): void {
        // what looks at the screen waits for the plate to be gone
        const delay = Tokens.anim.retract + 120;
        RackState.used(key);
        switch (key) {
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
}
