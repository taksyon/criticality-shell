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
    // keys left off (the launcher's tab leaves off the launcher's own)
    property var omit: []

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
            key: "editor",
            icon: "code",
            name: "PROCEDURES",
            words: "editor text code procedures",
            lamp: Colours.coolant,
            on: Config.editor.enabled
        },
        {
            key: "assistant",
            icon: "forum",
            name: "ASSISTANT",
            words: "claude code ai chat window",
            lamp: Colours.peach,
            on: Config.assistant.enabled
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
        return apps.filter(a => a.on && !omit.includes(a.key) && words.every(w => (a.name.toLowerCase() + " " + a.key + " " + a.words).includes(w)));
    }
    // start an app (whoever shows the keys puts itself away first)
    function launch(key: string): void {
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
}
