// services/ShellApps.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The shell's own apps, each once: what the apparatus rack shows (in its
// order), what the launcher's commands open, the windows shell.qml makes,
// the toggle/open/close IPC targets of the plain windows, and what the
// tool rack's `run` opens by itself. A new app is an entry here (see
// ShellApp for what one can say), its window's file and its docs.
//
// An app with a window of its own says the window's title, and has a
// keeper for it (services/Windows.qml, WindowKeep.qml): the window follows
// you, opens at the size you gave it and, if its entry says so, comes
// back after a restart. So a window is opened through its entry (open(),
// toggle()), never by its flag. Windows.summon(key, toggle) sets the flag
// alone, skipping `opens`: it is for a service's own show() and toggle.
//
// Not here: the global shortcuts (ShellState and the services; their names
// are hypr/criticality.lua's M.keys, which tools/rig/checks/check_apps.py
// holds to them), the IPC targets that do more than toggle, open and close
// (in their services), and how the tool rack's own tools work (Toolbox).
Singleton {
    id: root

    // the shell itself is going: a window that shuts now was not shut by
    // you (components/AppWindow.qml)
    property bool leaving: false

    Connections {
        target: LastCall

        function onCalled(): void {
            root.leaving = true;
        }
    }

    // every app, in the order they stand on the rack
    readonly property list<ShellApp> all: [
        ShellApp {
            key: "files"
            name: "FILES"
            icon: "folder_open"
            words: "file manager folders browse"
            about: "Browse folders and manage files"
            lamp: Colours.hazard
            holder: Files
            flag: "windowOpen"
            opens: () => Files.show("")
            // (its folders are in files.json; its pane says the rest)
            resumes: () => Files.readPlaces()
            window: "qs.modules.files.FilesWindow"
            title: "Fuel handling"
            command: "files"
            detail: "Fuel handling: the shell's file manager"
        },
        ShellApp {
            key: "editor"
            name: "TEXT EDITOR"
            icon: "code"
            words: "editor text code procedures"
            about: "The shell's text and code editor"
            lamp: Colours.coolant
            on: Config.editor.enabled
            holder: Procedures
            flag: "windowOpen"
            isOpen: Procedures.windowOpen && Config.editor.enabled
            opens: () => Procedures.show("")
            // (the files open, the tree and the vty are in its session)
            resumes: () => Procedures.started = true
            window: "qs.modules.editor.EditorWindow"
            // (editor.ownProcess)
            process: Procedures.apart ? "editor" : ""
            hears: (what, data) => Procedures.hear(what, data)
            title: "Procedures"
            command: "edit"
            detail: "Procedures: the text editor"
        },
        ShellApp {
            key: "reader"
            name: "MARKDOWN READER"
            icon: "article"
            words: "markdown md document control notes readme viewer"
            about: "Read a Markdown file, or edit it as text"
            lamp: Colours.coolant
            holder: Reader
            flag: "windowOpen"
            opens: () => Reader.show("")
            carries: () => Reader.carried()
            resumes: c => Reader.resume(c)
            window: "qs.modules.reader.ReaderWindow"
            title: "Document control"
            command: "md"
            commandIcon: "article"
            detail: "Document control: a Markdown file, laid out or as text"
        },
        ShellApp {
            key: "diff"
            name: "DIFF VIEWER"
            icon: "difference"
            words: "diff compare files changes git revision channel check"
            about: "Two files, or a file and its git past, side by side"
            lamp: Colours.ion
            holder: ChannelCheck
            flag: "open"
            opens: () => ChannelCheck.show("", "", "")
            carries: () => ({
                        left: ChannelCheck.left,
                        right: ChannelCheck.right,
                        revision: ChannelCheck.revision,
                        unified: ChannelCheck.unified
                    })
            resumes: c => ChannelCheck.resume(c)
            window: "qs.modules.diff.DiffWindow"
            title: "Channel check"
            command: "diff"
            commandIcon: "difference"
            detail: "Channel check: compare two files, or a file with git"
        },
        ShellApp {
            key: "pdf"
            name: "PDF VIEWER"
            icon: "picture_as_pdf"
            words: "pdf records room document viewer pages book manual paper dark"
            about: "Read PDFs, in dark, sepia or high contrast"
            lamp: Colours.coolant
            holder: PdfReader
            flag: "open"
            opens: () => PdfReader.show("")
            carries: () => ({
                        path: PdfReader.path,
                        mode: PdfReader.mode
                    })
            resumes: c => PdfReader.resume(c)
            window: "qs.modules.pdf.PdfWindow"
            title: "Records room"
            command: "pdf"
            detail: "Records room: the PDF reader"
        },
        ShellApp {
            key: "assistant"
            name: "ASSISTANT"
            icon: "forum"
            words: "claude code ai chat window"
            about: "Talk to Claude in its own window"
            lamp: Colours.peach
            on: Config.assistant.enabled
            holder: Assistant
            flag: "windowOpen"
            isOpen: Assistant.windowOpen && Config.assistant.enabled
            opens: () => Assistant.summonWindow(false, Assistant.wanted)
            // (a phone's size the first time in a session, then the size
            // you gave it)
            sessionSize: true
            // (left open when the shell restarts, it is put up again
            // where it was, on its tab, whatever windows.comeBack says;
            // what is typed on each tab is its pane's, and is never sent by
            // itself)
            alwaysBack: true
            keptAs: "criticality-assistant-window"
            carries: () => ({
                        tab: Assistant.windowTab,
                        bench: Assistant.windowBench
                    })
            resumes: c => {
                if (Assistant.tabFor(String(c?.tab ?? "")) !== "")
                    Assistant.windowTab = Assistant.tabFor(c.tab);
                if (c?.bench === true && Config.editor.enabled && !Procedures.apart)
                    Assistant.windowBench = Assistant.benchBack = true;
                Assistant.check();
            }
            window: "qs.modules.assistant.AssistantWindow"
            title: Assistant.windowTitle
            command: "assistant"
            detail: "Assistant: Claude in a window of its own"
        },
        ShellApp {
            key: "term"
            name: "TERMINAL"
            icon: "terminal"
            words: "shell console command"
            about: "A terminal that drops down from the dashboard"
            lamp: Colours.uranium
            on: Config.terminal.enabled
            command: "term"
            detail: "Terminal: the tray under the dashboard"
        },
        ShellApp {
            key: "settings"
            name: "SETTINGS"
            icon: "settings"
            words: "preferences config options"
            about: "Every option of the shell, in one window"
            lamp: Colours.overlay0
            holder: ShellState
            flag: "settingsOpen"
            window: "qs.modules.settings.SettingsWindow"
            title: ShellState.settingsTitle
            command: "settings"
            commandIcon: "tune"
            detail: "Settings: every key of shell.json"
        },
        ShellApp {
            key: "grapher"
            name: "GRAPHER"
            icon: "function"
            words: "graph plot graphing calculator maths math"
            about: "Plot functions and explore graphs"
            lamp: Colours.coolant
            holder: ShellState
            flag: "grapherOpen"
            grabs: true
            window: "qs.modules.grapher.Grapher"
            // (what it shows, the sheet and the view of it, is in grapher.json)
            title: "Graphing calculator"
            // the graphing calculator
            ipc: "grapher"
        },
        ShellApp {
            key: "calc"
            name: "CALCULATOR"
            icon: "calculate"
            words: "sums bc maths math"
            about: "Quick sums on a pull-out calculator"
            lamp: Colours.coolant
            on: Config.calculator.enabled
            command: "calc"
            detail: "Calculator"
        },
        ShellApp {
            key: "calendar"
            name: "CALENDAR"
            icon: "calendar_month"
            words: "planner agenda events date"
            about: "Month view, agenda and upcoming events"
            lamp: Colours.sapphire
            on: Config.calendar.enabled
            holder: Agenda
            flag: "windowOpen"
            isOpen: Agenda.windowOpen && Config.calendar.enabled
            opens: () => Agenda.show("")
            // (opened from the month on the dashboard or the bar clock's
            // panel, which hold the keyboard)
            grabs: true
            window: "qs.modules.planner.PlannerWindow"
            title: "Shift calendar"
            command: "calendar"
            commandIcon: "calendar_month"
            detail: "Shift calendar: the month, its entries and other calendars"
        },
        ShellApp {
            key: "timer"
            name: "TIMER"
            icon: "hourglass_top"
            words: "countdown bell chrono"
            about: "Count down to a bell"
            lamp: Colours.sapphire
            on: Config.timer.enabled
            command: "timer"
            detail: "Timer: a countdown with a bell"
        },
        ShellApp {
            key: "stopwatch"
            name: "STOPWATCH"
            icon: "timer"
            words: "laps splits chrono"
            about: "Time something, with laps"
            lamp: Colours.sky
            on: Config.timer.enabled
            command: "stopwatch"
            detail: "Stopwatch: laps and splits"
        },
        ShellApp {
            key: "shiftlog"
            name: "SHIFT LOG"
            icon: "menu_book"
            words: "journal notes diary work orders todo"
            about: "Your journal, notes and work orders"
            lamp: Colours.peach
            holder: ShiftLog
            flag: "windowOpen"
            opens: () => ShiftLog.show("")
            // (a clipboard's size the first time in a session, then the
            // size you gave it)
            sessionSize: true
            carries: () => ({
                        page: ShiftLog.page,
                        leaf: ShiftLog.leaf
                    })
            resumes: c => ShiftLog.resume(c)
            window: "qs.modules.shiftlog.ShiftLogWindow"
            title: "Shift Log"
        },
        ShellApp {
            key: "notifs"
            name: "EVENT LOG"
            icon: "notifications"
            words: "notifications messages history"
            about: "Notifications, past and present"
            lamp: Colours.accent
            opens: () => ShellState.logRequested(false)
            plate: true
        },
        ShellApp {
            key: "alarms"
            name: "ALARMS"
            icon: "warning"
            words: "annunciator alarm history"
            about: "History of the annunciator's alarms"
            lamp: Colours.accent
            holder: ShellState
            flag: "alarmHistoryOpen"
            window: "qs.modules.annunciator.AlarmHistory"
            title: "Alarm history"
            // the alarm history: the annunciator's record, the journal's errors
            // and the shell's log
            ipc: "alarm-history"
            command: "alarms"
            commandIcon: "history"
            detail: "Alarm history: the annunciator's record, the journal, the shell's log"
        },
        ShellApp {
            key: "processes"
            name: "PROCESSES"
            icon: "memory"
            words: "tasks task manager kill cpu top"
            about: "What is running, and what it costs"
            lamp: Colours.hazard
            holder: Processes
            flag: "windowOpen"
            window: "qs.modules.processes.ProcessesWindow"
            title: "Processes"
        },
        ShellApp {
            key: "netmon"
            name: "NETMON"
            icon: "radar"
            words: "network effluent monitor traffic connections sockets ports firewall suspicious netstat"
            about: "Network traffic, connections and suspicious activity"
            lamp: Colours.accent
            holder: NetMon
            flag: "windowOpen"
            window: "qs.modules.netmon.NetMonWindow"
            title: "Effluent monitor"
        },
        ShellApp {
            key: "units"
            name: "UNITS"
            icon: "account_tree"
            words: "systemd services daemons journal"
            about: "systemd services and their journals"
            lamp: Colours.ion
            holder: Units
            flag: "windowOpen"
            opens: () => Units.show("", null)
            carries: () => ({
                        unit: Units.picked,
                        user: Units.pickedUser
                    })
            resumes: c => {
                if (typeof c.unit === "string" && c.unit !== "")
                    Units.pick(c.unit, c.user === true);
            }
            window: "qs.modules.units.UnitsWindow"
            title: "Units"
        },
        ShellApp {
            key: "storage"
            name: "STORAGE"
            icon: "storage"
            words: "disk usage space drives"
            about: "Disk usage and what fills the drives"
            lamp: Colours.hazard
            holder: Storage
            flag: "open"
            opens: () => Storage.show("")
            carries: () => Storage.carried()
            resumes: c => Storage.resume(c)
            window: "qs.modules.storage.StorageWindow"
            title: "Spent fuel pool"
        },
        ShellApp {
            key: "journal"
            name: "JOURNAL"
            icon: "receipt_long"
            words: "journal journalctl log logs syslog events systemd messages errors sequence recorder"
            about: "The system journal, live, by unit, priority or text"
            lamp: Colours.coolant
            holder: Journal
            flag: "open"
            carries: () => ({
                        unit: Journal.lines.unit,
                        priority: Journal.lines.priority,
                        text: Journal.lines.text
                    })
            resumes: c => {
                Journal.lines.unit = String(c.unit ?? "");
                Journal.lines.priority = Number(c.priority ?? 7);
                Journal.lines.text = String(c.text ?? "");
            }
            window: "qs.modules.journal.JournalWindow"
            title: "Sequence of events"
            // the sequence of events: the journal, live
            ipc: "journal"
            command: "journal"
            commandIcon: "receipt_long"
            detail: "Sequence of events: the journal, live and filtered"
        },
        ShellApp {
            key: "hardware"
            name: "HARDWARE"
            icon: "usb"
            words: "ports usb thunderbolt pci devices lspci lsusb hardware interface penetrations"
            about: "Every port of the machine and what it can do"
            lamp: Colours.ion
            holder: Hardware
            flag: "open"
            window: "qs.modules.hardware.HardwareWindow"
            title: "Penetrations"
            // the penetrations: each port and adapter of the machine and
            // what it can do
            ipc: "hardware"
            command: "hardware"
            commandIcon: "memory"
            detail: "Penetrations: every port and adapter, and what it can do"
        },
        ShellApp {
            key: "gitconsole"
            name: "GIT CONSOLE"
            icon: "commit"
            words: "git version control commit branch diff history repository configuration control"
            about: "Changes, commits, branches and history of a repository"
            lamp: Colours.coolant
            holder: GitConsole
            flag: "open"
            opens: () => GitConsole.show("")
            carries: () => ({
                        repo: GitConsole.repo,
                        file: GitConsole.chosenPath,
                        area: GitConsole.chosenArea,
                        commit: GitConsole.chosenCommit
                    })
            resumes: c => GitConsole.resume(c)
            window: "qs.modules.gitconsole.GitConsoleWindow"
            title: "Configuration control"
            command: "git"
            commandIcon: "commit"
            detail: "Configuration control: a repository's changes, branches and history"
        },
        ShellApp {
            key: "displays"
            name: "DISPLAYS"
            icon: "desktop_windows"
            words: "monitors screens resolution scale"
            about: "Arrange monitors, resolution and scale"
            lamp: Colours.blue
            holder: ShellState
            flag: "displaysWindowOpen"
            window: "qs.modules.displays.DisplaysWindow"
            title: "Displays"
            command: "displays"
            detail: "Displays: arrangement, resolution, scale, rotation, mirroring"
        },
        ShellApp {
            key: "network"
            name: "NETWORK"
            icon: "wifi"
            words: "wifi wi-fi ethernet vpn"
            about: "Wi-Fi, Ethernet and VPN connections"
            lamp: Colours.coolant
            holder: ShellState
            flag: "networkWindowOpen"
            window: "qs.modules.radios.NetworkWindow"
            title: "Network settings"
            // network settings
            ipc: "network-window"
            command: "network"
            commandIcon: "lan"
            detail: "Network settings: devices, addresses, saved connections"
        },
        ShellApp {
            key: "bluetooth"
            name: "BLUETOOTH"
            icon: "bluetooth"
            words: "devices pair headphones"
            about: "Pair and connect Bluetooth devices"
            lamp: Colours.blue
            holder: ShellState
            flag: "bluetoothWindowOpen"
            window: "qs.modules.radios.BluetoothWindow"
            title: "Bluetooth settings"
            // Bluetooth settings
            ipc: "bluetooth-window"
            command: "bluetooth"
            detail: "Bluetooth settings: adapters and every known device"
        },
        ShellApp {
            key: "plant"
            name: "PLANT ROOM"
            icon: "factory"
            words: "updates nixos rebuild flake"
            about: "System updates and NixOS rebuilds"
            lamp: Colours.uranium
            on: Config.updates.enabled
            holder: ShellState
            flag: "plantRoomOpen"
            window: "qs.modules.plantroom.PlantRoom"
            title: "Plant room"
            // the plant room: generations, flake inputs, garbage collection
            ipc: "plant-room"
            command: "plant"
            detail: "Plant room: generations, flake inputs, the store's waste"
        },
        ShellApp {
            key: "mimic"
            name: "MIMIC"
            icon: "grid_view"
            words: "workspaces windows overview"
            about: "Every workspace and window at a glance"
            lamp: Colours.coolant
            holder: Mimic
            flag: "open"
            window: "qs.modules.mimic.MimicPanel"
            command: "mimic"
            detail: "Mimic panel: every workspace at once"
        },
        ShellApp {
            key: "tools"
            name: "TOOL RACK"
            icon: "handyman"
            words: "tools instruments"
            about: "All of the small tools on one plate"
            lamp: Colours.hazard
            on: Config.tools.enabled
            opens: () => ShellState.toolsRequested(false, "tools")
            plate: true
        },
        ShellApp {
            key: "shot"
            name: "SCREENSHOT"
            icon: "screenshot_region"
            words: "capture region window grab"
            about: "Capture a region, a window or the screen"
            lamp: Colours.accent
            on: Config.tools.enabled
            command: "screenshot"
            detail: "Screenshot a region, window or screen"
        },
        ShellApp {
            key: "archive"
            name: "ARCHIVE"
            icon: "photo_library"
            words: "screenshots recordings pictures photos images viewer videos"
            about: "Your pictures, screenshots and recordings"
            lamp: Colours.accent
            on: Config.tools.enabled
            command: "archive"
            detail: "Archive: screenshots and recordings"
        },
        ShellApp {
            key: "trim"
            name: "TRIM VIDEO"
            icon: "content_cut"
            words: "video edit video editor movie cut crop clip join merge speed mute compress resize export recording ends"
            about: "Cut, join, crop and shrink videos"
            lamp: Colours.uranium
            on: Config.tools.enabled
            holder: VideoTrim
            flag: "open"
            closes: () => VideoTrim.close()
            window: "qs.modules.tools.TrimWindow"
            title: "Trim video"
            // (":trim", its old word, still finds it: a command is found by
            // what it starts with)
            command: "trimvideo"
            detail: "Trim video: edit video, cut, join, crop, make smaller"
        },
        ShellApp {
            key: "soundtrim"
            name: "TRIM SOUND"
            icon: "graphic_eq"
            words: "audio cut crop clip wav mp3 music editor ends"
            about: "Cut the ends off a sound file"
            lamp: Colours.coolant
            on: Config.tools.enabled
            command: "soundtrim"
            detail: "Trim sound: cut the ends off a sound file"
        },
        ShellApp {
            key: "text"
            name: "TEXT GRAB"
            icon: "document_scanner"
            words: "ocr read text"
            about: "Read text off the screen (OCR)"
            lamp: Colours.coolant
            on: Config.tools.enabled
            command: "text"
            detail: "Text grab: read the text in a region (OCR)"
        },
        ShellApp {
            key: "colour"
            name: "COLOUR PICK"
            icon: "colorize"
            words: "color picker pixel hex eyedropper"
            about: "Pick a colour from any pixel"
            lamp: Colours.hazard
            on: Config.tools.enabled
            command: "colour"
            detail: "Colour pick: sample a pixel"
        },
        ShellApp {
            key: "clipboard"
            name: "CLIPBOARD"
            icon: "content_paste"
            words: "history copy paste"
            about: "What you copied, to paste again"
            lamp: Colours.ion
            on: Config.tools.enabled
            command: "clipboard"
            detail: "Clipboard history"
        },
        ShellApp {
            key: "emoji"
            name: "EMOJI"
            icon: "add_reaction"
            words: "symbols unicode glyphs"
            about: "Emoji, symbols and glyphs to insert"
            lamp: Colours.uranium
            on: Config.tools.enabled
            command: "emoji"
            detail: "Emoji and symbols"
        },
        ShellApp {
            key: "cheatsheet"
            name: "CHEATSHEET"
            icon: "keyboard"
            words: "keys keybinds shortcuts gestures help"
            about: "The shell's keys and gestures"
            lamp: Colours.blue
            on: Config.tools.enabled
            holder: ShellState
            flag: "cheatsheetOpen"
            window: "qs.modules.cheatsheet.Cheatsheet"
            // the keybind cheatsheet
            ipc: "cheatsheet"
            command: "cheatsheet"
            detail: "Keybinds and gestures"
        },
        ShellApp {
            key: "keys"
            name: "KEY TRACE"
            icon: "keyboard_keys"
            words: "identify key keycode"
            about: "Shows which key you press"
            lamp: Colours.peach
            on: Config.tools.enabled
            command: "keys"
            detail: "Key trace: identify the key you press"
        },
        ShellApp {
            key: "qrread"
            name: "QR READ"
            icon: "qr_code_scanner"
            words: "scan code"
            about: "Scan a QR code on the screen"
            lamp: Colours.coolant
            on: Config.tools.enabled
            command: "qrread"
            detail: "QR read: decode a QR code in a region"
        },
        ShellApp {
            key: "qrmake"
            name: "QR MAKE"
            icon: "qr_code_2"
            words: "make code clipboard"
            about: "Make a QR code from the clipboard"
            lamp: Colours.ion
            on: Config.tools.enabled
            command: "qrmake"
            detail: "QR make: the clipboard as a QR code"
        },
        ShellApp {
            key: "ruler"
            name: "RULER"
            icon: "straighten"
            words: "measure pixels distance"
            about: "Measure distances on the screen in pixels"
            lamp: Colours.hazard
            on: Config.tools.enabled
            command: "ruler"
            detail: "Ruler: pixels between two points"
        },
        ShellApp {
            key: "magnifier"
            name: "MAGNIFIER"
            icon: "zoom_in"
            words: "zoom lens"
            about: "Zoom in on part of the screen"
            lamp: Colours.sky
            on: Config.tools.enabled
            command: "magnifier"
            detail: "Magnifier: a lens on the screen"
        },
        ShellApp {
            key: "osk"
            name: "KEYBOARD"
            icon: "keyboard_alt"
            words: "on-screen osk touch typing"
            about: "An on-screen keyboard for touch"
            lamp: Colours.sky
            on: Osk.enabled
            opens: () => Osk.open()
            plate: true
        },
        // Keys new to the rack stand after the last before them, so that
        // none moves from the place it had in RACK ORDER.
        ShellApp {
            key: "hash"
            name: "CHECKSUM"
            icon: "fingerprint"
            words: "hash md5 sha sha256 sum verify integrity"
            about: "MD5 and SHA sums of a text or a file"
            lamp: Colours.coolant
            on: Config.tools.enabled
            command: "hash"
            detail: "Checksum: MD5 and SHA sums of a text or file"
        },
        ShellApp {
            key: "scratch"
            name: "SCRATCH PAD"
            icon: "data_object"
            words: "base64 url encode decode json pretty minify"
            about: "Base64, URL encoding and JSON, either way"
            lamp: Colours.peach
            on: Config.tools.enabled
            command: "scratch"
            detail: "Scratch pad: base64, URL encoding, JSON"
        },
        ShellApp {
            key: "regex"
            name: "REGEX"
            icon: "regular_expression"
            words: "regular expression pattern match grep"
            about: "Try a regular expression on a text"
            lamp: Colours.sky
            on: Config.tools.enabled
            command: "regex"
            detail: "Regex: try a pattern on a text"
        },
        ShellApp {
            key: "converter"
            name: "CONVERTER"
            icon: "swap_horiz"
            words: "measure metric imperial temperature time zones clock"
            about: "Units, and a time across time zones"
            lamp: Colours.uranium
            on: Config.tools.enabled
            command: "convert"
            detail: "Converter: units, and a time across time zones"
        },
        ShellApp {
            key: "sysmon"
            name: "SYSTEM"
            icon: "monitoring"
            words: "system monitor performance cpu memory ram gpu disk network power battery sensors temperature fan btop htop iostat"
            about: "Every figure of the machine's work, by kind of hardware"
            lamp: Colours.coolant
            holder: Sysmon
            flag: "open"
            // (not that it was held: what it held is gone)
            carries: () => ({
                        tab: Sysmon.tab
                    })
            resumes: c => Sysmon.go(String(c.tab ?? ""))
            window: "qs.modules.sysmon.SysmonWindow"
            title: "Parameter display"
            command: "system"
            commandIcon: "monitoring"
            detail: "Parameter display: CPU, memory, GPU, disks, network, power, sensors"
        },
        ShellApp {
            key: "spreadsheet"
            name: "SPREADSHEET"
            icon: "table_chart"
            words: "heat balance sheet table cells csv tsv xlsx formula columns excel"
            about: "Cells, columns and formulas, in a CSV file"
            lamp: Colours.uranium
            holder: Spreadsheet
            flag: "windowOpen"
            opens: () => Spreadsheet.show("")
            carries: () => Spreadsheet.carried()
            resumes: c => Spreadsheet.resume(c)
            window: "qs.modules.spreadsheet.SpreadsheetWindow"
            title: "Heat balance"
            command: "sheet"
            commandIcon: "table_chart"
            detail: "Heat balance: a spreadsheet, kept as CSV"
        },
        ShellApp {
            key: "maps"
            name: "MAPS"
            icon: "map"
            words: "site survey map openstreetmap osm places atlas coordinates latitude longitude"
            about: "Look round the world, find a place and keep it"
            lamp: Colours.uranium
            holder: Maps
            flag: "windowOpen"
            // (the view and the saved places are in its file)
            carries: () => ({
                        mark: Maps.mark
                    })
            resumes: c => {
                if (Maps.valid(c.mark))
                    Maps.setMark(c.mark.lat, c.mark.lon, String(c.mark.name ?? ""));
            }
            window: "qs.modules.maps.MapsWindow"
            title: "Site survey"
            // the maps' window
            ipc: "maps"
            command: "maps"
            commandIcon: "map"
            detail: "Site survey: maps, and the places you keep"
        },
        ShellApp {
            key: "touchtest"
            name: "TOUCH TEST"
            icon: "touch_app"
            words: "touchscreen touch fingers gesture daemon swipe pinch tap zones palm on-screen keyboard osk test"
            about: "What each touch and gesture on the screen registered"
            lamp: Colours.cyan
            holder: TouchTest
            flag: "open"
            window: "qs.modules.touchtest.TouchTestWindow"
            title: "Touch test"
            // (a page to try things on: what it lists is of the moment)
            comesBack: false
            // the touch test page: each finger, the daemon's gestures, the
            // frame's touch zones and the keyboard's cue
            ipc: "touchtest"
            command: "touch"
            commandIcon: "touch_app"
            detail: "Touch test: what each touch and gesture registered"
        },
        ShellApp {
            key: "pictures"
            name: "IMAGE VIEWER"
            icon: "image"
            words: "image picture photo viewer radiography png jpg jpeg webp gif svg zoom pan look"
            about: "Look at a picture: zoom at the pointer, drag to move"
            lamp: Colours.coolant
            holder: PictureViewer
            flag: "open"
            opens: () => PictureViewer.show("")
            carries: () => ({
                        path: PictureViewer.path
                    })
            resumes: c => PictureViewer.resume(c)
            window: "qs.modules.pictures.PictureWindow"
            title: "Radiography"
            command: "image"
            detail: "Radiography: the picture viewer"
        }
    ]

    // the apps on the apparatus rack, in its order
    readonly property var onRack: all.filter(a => a.rack)
    // the apps with a window of their own (shell.qml makes them), but for
    // those whose window is another process's (services/AppProcesses.qml)
    readonly property var windowed: all.filter(a => a.window !== "" && a.process === "")
    // the apps with an IPC target of their own (ShellState makes them)
    readonly property var targets: all.filter(a => a.ipc !== "")
    // the apps the launcher has a command for, in the rack's order
    readonly property var commands: all.filter(a => a.command !== "")

    // criticality-shell ipc call <target> toggle | open | close, for the
    // apps whose window has no more to it than that (`ipc`)
    Variants {
        model: root.targets

        // (the app on a scope around the handler: what an IpcHandler holds
        // is offered over IPC, and an app can't be)
        Scope {
            id: entry

            required property ShellApp modelData

            IpcHandler {
                target: entry.modelData.ipc

                function toggle(): void {
                    entry.modelData.toggle();
                }
                function open(): void {
                    entry.modelData.open();
                }
                function close(): void {
                    entry.modelData.close();
                }
            }
        }
    }

    // the app of that key, or null
    function find(key: string): ShellApp {
        return all.find(a => a.key === key) ?? null;
    }
    // the app whose window has that title, or null
    function titled(title: string): ShellApp {
        return title ? all.find(a => a.title === title) ?? null : null;
    }
}
