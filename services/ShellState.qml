// services/ShellState.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config

// Shell-wide state and the IPC surface:
//   qs -c criticality ipc call bar toggle
//   qs -c criticality ipc call bar open session     (or core, audio, ...)
//   qs -c criticality ipc call bar close
//   qs -c criticality ipc call dashboard toggle      (or open media, close)
//   qs -c criticality ipc call launcher toggle       (or open, close)
//   qs -c criticality ipc call osd open
//   qs -c criticality ipc call controls toggle       (or open, close)
//   qs -c criticality ipc call apps toggle           (or open, close)
//   qs -c criticality ipc call record toggle         (or start, stop)
//   qs -c criticality ipc call keepAwake set 60      (minutes; 0 off, -1 until off)
//   qs -c criticality ipc call emoji toggle          (or open, close, symbols)
//   qs -c criticality ipc call calc toggle           (or open, close)
//   qs -c criticality ipc call assistant toggle      (or open, close, chat, code)
//   qs -c criticality ipc call assistant-window toggle   (or open, close, chat, code)
//   qs -c criticality ipc call timer toggle          (or open, close, start 5m; services/Chrono.qml)
//   qs -c criticality ipc call terminal toggle       (or open, close)
//   qs -c criticality ipc call calendar toggle       (or open, close, add)
//   qs -c criticality ipc call cheatsheet toggle     (or open, close)
//   qs -c criticality ipc call tools toggle          (or open, close, clipboard, run keys)
//   qs -c criticality ipc call notifs toggle         (or open, close, clear, silence)
//   qs -c criticality ipc call brightness up         (or down, set 40)
//   qs -c criticality ipc call panels dismiss        (close what's out)
Singleton {
    id: root

    // runtime override of Config.bar.persistent (toggled over IPC)
    property bool barHidden: false
    // the keybind cheatsheet (modules/cheatsheet), on the focused monitor
    property bool cheatsheetOpen: false
    // how far its sections are zoomed (1 is life size), until the shell
    // restarts
    property real cheatsheetZoom: 1
    // its window while it's up, for the drawers' focus grab to let through
    property var cheatsheetWindow: null
    // the settings window (modules/settings): a window of its own. Open
    // it with summonSettings(), which brings it to you when it is open on
    // another workspace
    property bool settingsOpen: false
    // its title, which is how the shell finds it among Hyprland's windows
    readonly property string settingsTitle: "Shell settings"
    // the tab it opens on, or is sent to while open: a section's id
    // ("appearance", "bar", ...) or "all"
    property string settingsSection: ""
    // the network and Bluetooth windows (modules/radios), opened from
    // their popouts
    property bool networkWindowOpen: false
    property bool bluetoothWindowOpen: false
    // the alarm history (modules/annunciator), opened from the annunciator
    property bool alarmHistoryOpen: false
    // the graphing calculator (modules/grapher), opened from the calculator
    property bool grapherOpen: false
    // the plant room (modules/plantroom), opened from the updates panel
    property bool plantRoomOpen: false
    // the displays window (modules/displays): crit-shell ipc call displays
    property bool displaysWindowOpen: false
    // the launcher is up (on whichever screen has it), for the bar's key
    property bool launcherOpen: false
    // the dashboard is down, on whichever screen (the bar's dashboard key)
    property bool dashboardOpen: false
    // the page it shows (an index into dashboardTabs): back to the first
    // one each time it has stowed
    property int dashboardTab: 0
    signal settingsSectionRequested(string name)

    function showSettings(section: string): void {
        settingsSection = section;
        if (settingsOpen)
            settingsSectionRequested(section);
        summonSettings(false);
    }

    // Open the settings window, or follow you with it: open on another
    // workspace (another monitor's too) it moves to the one in front of
    // you (Hypr.hereWorkspace) and takes the keyboard; open on this one it
    // takes the keyboard, or with `toggle` (its key, ipc toggle) closes.
    // So its key brings it from elsewhere and only a second press puts it
    // away. Off Hyprland it opens and closes as ever.
    function summonSettings(toggle: bool): void {
        const t = settingsOpen ? Hypr.shellToplevel(settingsTitle) : null;
        const plan = Hypr.summonPlan(settingsOpen, toggle, t?.workspace ?? null, Hypr.hereWorkspace());
        if (plan === "open")
            settingsOpen = true;
        else if (plan === "close")
            settingsOpen = false;
        else if (t) {
            settingsSummoned = t;
            settingsBring = plan === "bring";
            settingsSummon.restart();
        }
    }
    property HyprlandToplevel settingsSummoned: null
    property bool settingsBring: false
    // A moment later, as the switcher's: a panel it was asked from (the
    // launcher, the control panel) may still hold the keyboard, and would
    // hand it back to the window it came from as it closes.
    Timer {
        id: settingsSummon

        interval: 60
        onTriggered: {
            const t = root.settingsSummoned;
            root.settingsSummoned = null;
            if (!t || !root.settingsOpen)
                return;
            if (root.settingsBring)
                Hypr.bringWindow(t, Hypr.hereWorkspace());
            else
                Hypr.focusWindow(t.address);
        }
    }

    // the window switcher (modules/switcher), on the focused monitor.
    // Opened by its key it is `held`: each press steps on, and letting go
    // of the modifier goes to the window picked. Opened any other way it
    // waits for Enter.
    property bool switcherOpen: false
    property bool switcherHeld: false
    // the step it was opened with (1 the window before this one, -1 the
    // oldest)
    property int switcherFirst: 1
    // the window in hand as it was asked for (its address; "" none): once
    // the plate has the keyboard, Hyprland says no window has
    property string switcherFrom: ""
    signal switcherStepRequested(int by)
    signal switcherCommitRequested

    // Go to the window picked. The plate goes first: while it has the
    // keyboard a focus is undone as it closes (Hyprland gives the keyboard
    // back to the window that had it), so the window is asked for once the
    // plate is gone.
    property string switcherTarget: ""

    function switcherGo(address: string): void {
        switcherOpen = false;
        switcherTarget = address;
        switcherLeave.restart();
    }
    Timer {
        id: switcherLeave

        interval: 60
        onTriggered: if (root.switcherTarget !== "") {
            Hypr.focusWindow(root.switcherTarget);
            root.switcherTarget = "";
        }
    }

    function switcher(by: int, held: bool): void {
        if (switcherOpen) {
            switcherStepRequested(by);
            return;
        }
        switcherHeld = held;
        switcherFirst = by;
        switcherFrom = Hypr.activeToplevel?.address ?? "";
        switcherOpen = true;
    }

    // windows on the focused monitor listen for these
    signal openRequested(string name)
    signal closeRequested
    // Put away whatever is out and has the keyboard: the cheatsheet alone
    // if it is up (it lies over the rest), then the calendar alone if it
    // is (the dashboard stays), else the panels, the tool rack, an armed
    // shutter (the preview is a window, closed as one). Whoever closes
    // something counts it in `dismissed`, so dismiss() can say whether
    // anything was.
    signal dismissRequested
    property int dismissed: 0

    function dismiss(): bool {
        const before = dismissed;
        if (switcherOpen) {
            switcherOpen = false;
            dismissed++;
            return true;
        }
        if (cheatsheetOpen) {
            cheatsheetOpen = false;
            dismissed++;
            return true;
        }
        dismissRequested();
        return dismissed !== before;
    }

    // criticality-shell ipc call panels dismiss
    // Answers "closed" or "none", so a compositor's close-window key can
    // close a panel when one is out and the window otherwise (README).
    IpcHandler {
        target: "panels"

        function dismiss(): string {
            return root.dismiss() ? "closed" : "none";
        }
    }

    // the lock screen (modules/lock) listens for this
    signal lockRequested
    // the shell is about to put the machine to sleep (Session.sleepWith):
    // the lock lets go of the fingerprint reader
    signal sleepComing
    // the session is locked (the lock screen sets it): the idle countdown
    // stands down
    property bool sessionLocked: false
    // the dashboard on the focused monitor listens for these; tab -1 keeps
    // the current one
    signal dashboardRequested(int tab, bool toggle)
    signal dashboardCloseRequested
    // step an open dashboard's page (+1 next, -1 previous)
    signal dashboardStepRequested(int step)
    // the dashboard's terminal tray, on the focused monitor
    signal terminalRequested(bool toggle)
    signal terminalCloseRequested
    // the full calendar on the focused monitor; day "2026-12-18" to open
    // on, or "" for the one it was on
    signal calendarRequested(bool toggle, string day)
    signal calendarCloseRequested
    // the launcher on the focused monitor listens for these
    signal launcherRequested(bool toggle)
    signal launcherCloseRequested
    // open the launcher on a command line, e.g. ":wallpaper "
    signal launcherCommandRequested(string text)
    // bring out the level gauges on the focused monitor
    signal osdRequested
    // the control panel on the focused monitor
    signal controlsRequested(bool toggle)
    signal controlsCloseRequested
    // the apparatus rack (modules/apps): every app of the shell's as a key
    signal appsRequested(bool toggle)
    signal appsCloseRequested
    // the emoji picker on the focused monitor; mode "emoji", "symbols", or
    // "" for the table used last
    signal emojiRequested(bool toggle, string mode)
    signal emojiCloseRequested
    // the notification log on the focused monitor
    signal logRequested(bool toggle)
    signal logCloseRequested
    // the calculator on the focused monitor
    signal calcRequested(bool toggle)
    signal calcCloseRequested
    // the assistant (Claude) on the focused monitor; tab "chat", "code" or
    // "" for the one it was on
    signal assistantRequested(bool toggle, string tab)
    signal assistantCloseRequested
    // The assistant wherever it is: its window when that is open (brought
    // to you, as its key brings it), else the plate. For what is about a
    // conversation and not about one of the two: a question put over IPC,
    // a file attached, dictation, a notification clicked.
    function assistantWanted(tab: string): void {
        if (Assistant.windowOpen)
            Assistant.summonWindow(false, tab);
        else
            assistantRequested(false, tab);
    }
    // the editor (Procedures) on the bench out of the assistant plate, on
    // the focused monitor: `toggle` puts it back if it is out; a path is
    // opened in it
    signal editorBenchRequested(bool toggle, string path)
    // the service bay's rail on the focused monitor (border.tools "bay"):
    // "show", "hide" or "toggle"
    signal bayRequested(string how)
    // the timer and stopwatch on the focused monitor; mode "timer",
    // "stopwatch", or "" for the one shown last (Chrono has their IPC)
    signal chronoRequested(bool toggle, string mode)
    signal chronoCloseRequested
    // the tool rack on the focused monitor; page "tools" or "clipboard"
    signal toolsRequested(bool toggle, string page)
    signal toolsCloseRequested
    // one tool of the rack by its key (Toolbox.tools), after `delay` ms
    // for those that look at the screen
    signal toolRunRequested(string key, int delay)
    // the shutter (modules/shutter): purpose and auto as for its arm()
    signal screenshotRequested(string purpose, string auto)

    IpcHandler {
        target: "bar"

        function toggle(): void {
            root.barHidden = !root.barHidden;
        }

        function open(name: string): void {
            root.openRequested(name);
        }

        function close(): void {
            root.closeRequested();
        }
    }

    // criticality-shell ipc call dashboard toggle | open [tab] | close | next | prev
    // tab: dashboard, media, performance, weather (or 0-3)
    IpcHandler {
        target: "dashboard"

        function toggle(): void {
            root.dashboardRequested(-1, true);
        }

        function open(tab: string): void {
            root.dashboardRequested(root.tabIndex(tab), false);
        }

        function close(): void {
            root.dashboardCloseRequested();
        }

        function next(): void {
            root.dashboardStepRequested(1);
        }

        function prev(): void {
            root.dashboardStepRequested(-1);
        }
    }

    // bind with hl.dsp.global("criticality:dashboard")
    GlobalShortcut {
        appid: "criticality"
        name: "dashboard"
        description: "Toggle the dashboard"
        onPressed: root.dashboardRequested(-1, true)
    }

    // page an open dashboard; for a touchpad swipe, see the README
    GlobalShortcut {
        appid: "criticality"
        name: "dashboardNext"
        description: "Next dashboard page"
        onPressed: root.dashboardStepRequested(1)
    }
    GlobalShortcut {
        appid: "criticality"
        name: "dashboardPrev"
        description: "Previous dashboard page"
        onPressed: root.dashboardStepRequested(-1)
    }

    IpcHandler {
        target: "launcher"

        function toggle(): void {
            root.launcherRequested(true);
        }

        function open(): void {
            root.launcherRequested(false);
        }

        function close(): void {
            root.launcherCloseRequested();
        }

        // open it on a command: `launcher command wallpaper` is :wallpaper
        function command(text: string): void {
            const t = text.trim();
            root.launcherCommandRequested(t.startsWith(":") ? t + " " : ":" + t + " ");
        }
    }

    // criticality-shell ipc call controls toggle | open | close
    IpcHandler {
        target: "controls"

        function toggle(): void {
            root.controlsRequested(true);
        }
        function open(): void {
            root.controlsRequested(false);
        }
        function close(): void {
            root.controlsCloseRequested();
        }
    }

    // bind with hl.dsp.global("criticality:controls")
    GlobalShortcut {
        appid: "criticality"
        name: "controls"
        description: "Toggle the control panel"
        onPressed: root.controlsRequested(true)
    }

    // criticality-shell ipc call apps toggle | open | close | view <grid|list>
    //   | sort <rack|az|za|used|recent>
    IpcHandler {
        target: "apps"

        function toggle(): void {
            root.appsRequested(true);
        }
        function open(): void {
            root.appsRequested(false);
        }
        function close(): void {
            root.appsCloseRequested();
        }
        // grid | list
        function view(v: string): string {
            return RackState.setView(v) ? "ok" : "unknown view: " + RackState.views.join(" | ");
        }
        // rack | az | za | used | recent
        function sort(s: string): string {
            return RackState.setSort(s) ? "ok" : "unknown order: " + RackState.sorts.map(x => x.key).join(" | ");
        }
    }

    // bind with hl.dsp.global("criticality:apps")
    GlobalShortcut {
        appid: "criticality"
        name: "apps"
        description: "Toggle the apparatus rack (the shell's own apps)"
        onPressed: root.appsRequested(true)
    }

    // criticality-shell ipc call emoji toggle | open | close | symbols | nerd
    IpcHandler {
        target: "emoji"

        function toggle(): void {
            root.emojiRequested(true, "");
        }
        function open(): void {
            root.emojiRequested(false, "");
        }
        // open (or switch to) the Unicode symbols; again to close
        function symbols(): void {
            root.emojiRequested(true, "symbols");
        }
        // the same for the Nerd Fonts glyphs
        function nerd(): void {
            root.emojiRequested(true, "nerd");
        }
        function close(): void {
            root.emojiCloseRequested();
        }
    }

    // bind with hl.dsp.global("criticality:emoji")
    GlobalShortcut {
        appid: "criticality"
        name: "emoji"
        description: "Toggle the emoji picker"
        onPressed: root.emojiRequested(true, "")
    }
    GlobalShortcut {
        appid: "criticality"
        name: "symbols"
        description: "Open the picker on the Unicode symbols"
        onPressed: root.emojiRequested(true, "symbols")
    }

    // criticality-shell ipc call calendar toggle | open | close
    //                                      | add <day> <time> <title>
    IpcHandler {
        target: "calendar"

        function toggle(): void {
            root.calendarRequested(true, "");
        }
        function open(): void {
            root.calendarRequested(false, "");
        }
        function close(): void {
            root.calendarCloseRequested();
        }
        // day: 2026-12-18, today or tomorrow; time: 14:30, 2pm, or "" for
        // all day. Reminded ten minutes ahead.
        function add(day: string, time: string, title: string): string {
            const t = Agenda.today;
            const k = day === "today" || day === "" ? Agenda.todayKey : day === "tomorrow" ? Agenda.key(new Date(t.getFullYear(), t.getMonth(), t.getDate() + 1)) : day;
            if (!Agenda.validDay(k))
                return "not a day: " + day + " (as 2026-12-18, today or tomorrow)";
            const at = Agenda.parseTime(time);
            if (at === null)
                return "not a time: " + time + " (as 14:30 or 2pm, or \"\" for all day)";
            if (!title.trim())
                return "needs a title";
            return Agenda.add({
                title: title,
                date: k,
                time: at,
                repeat: "none",
                remind: 10
            }) ? "logged for " + k + (at ? " " + at : "") : "the calendar isn't loaded yet";
        }
    }

    // bind with hl.dsp.global("criticality:calendar")
    GlobalShortcut {
        appid: "criticality"
        name: "calendar"
        description: "Toggle the full calendar"
        onPressed: root.calendarRequested(true, "")
    }

    // criticality-shell ipc call calc toggle | open | close
    IpcHandler {
        target: "calc"

        function toggle(): void {
            root.calcRequested(true);
        }
        function open(): void {
            root.calcRequested(false);
        }
        function close(): void {
            root.calcCloseRequested();
        }
    }

    // criticality-shell ipc call assistant toggle | open | close | chat | code
    //                                       | ask <text> | askCode <text>
    //                                       | attach <file> | attachCode <file> | dictate
    //                                       | jobs | stopJob <chat | code | name | all>
    // crit-shell ipc call bay toggle | open | close
    IpcHandler {
        target: "bay"

        function toggle(): void {
            root.bayRequested("toggle");
        }
        function open(): void {
            root.bayRequested("show");
        }
        function close(): void {
            root.bayRequested("hide");
        }
    }

    IpcHandler {
        target: "assistant"

        // (onto the tab asking leave, or with a reply not yet read)
        function toggle(): void {
            root.assistantRequested(true, Assistant.wanted);
        }
        function open(): void {
            root.assistantRequested(false, Assistant.wanted);
        }
        function close(): void {
            root.assistantCloseRequested();
        }
        // straight to one tab
        function chat(): void {
            root.assistantRequested(false, "chat");
        }
        function code(): void {
            root.assistantRequested(false, "code");
        }
        // put a question to Claude (or to Claude Code) and bring the plate
        // out (the window, if that is open): "busy" while a file to go
        // with it is still being read
        function ask(text: string): string {
            root.assistantWanted("chat");
            return Assistant.chat.send(text) ? "sent" : "busy";
        }
        function askCode(text: string): string {
            root.assistantWanted("code");
            return Assistant.code.send(text) ? "sent" : "busy";
        }
        // a file (a picture, a PDF, text) to go with the next message
        function attach(path: string): void {
            root.assistantWanted("chat");
            Assistant.chat.attach(path);
        }
        function attachCode(path: string): void {
            root.assistantWanted("code");
            Assistant.code.attach(path);
        }
        // start dictating, or stop and have it written out
        function dictate(): void {
            root.assistantWanted("");
            Assistant.dictate();
        }
        // the claudes kept running apart from the shell (assistant.detached),
        // a line each; and one of them stopped for good: "chat-<id>" as
        // listed, "chat" or "code" for that tab's, "all"
        function jobs(): string {
            return Assistant.jobs();
        }
        function stopJob(which: string): string {
            return Assistant.stopJob(which);
        }
    }

    // criticality-shell ipc call assistant-window toggle | open | close | chat | code
    // The assistant in a window of its own (modules/assistant/AssistantWindow.qml):
    // asked for while it is open on another workspace, it comes to you.
    IpcHandler {
        target: "assistant-window"

        // (onto the tab asking leave, or with a reply not yet read)
        function toggle(): void {
            Assistant.summonWindow(true, Assistant.wanted);
        }
        function open(): void {
            Assistant.summonWindow(false, Assistant.wanted);
        }
        function close(): void {
            Assistant.windowOpen = false;
        }
        // straight to one tab
        function chat(): void {
            Assistant.summonWindow(false, "chat");
        }
        function code(): void {
            Assistant.summonWindow(false, "code");
        }
    }

    // criticality-shell ipc call terminal toggle | open | close
    IpcHandler {
        target: "terminal"

        function toggle(): void {
            root.terminalRequested(true);
        }
        function open(): void {
            root.terminalRequested(false);
        }
        function close(): void {
            root.terminalCloseRequested();
        }
    }

    // bind with hl.dsp.global("criticality:terminal")
    GlobalShortcut {
        appid: "criticality"
        name: "terminal"
        description: "Toggle the dashboard's terminal tray"
        onPressed: root.terminalRequested(true)
    }

    // bind with hl.dsp.global("criticality:assistant")
    GlobalShortcut {
        appid: "criticality"
        name: "assistant"
        description: "Toggle the assistant (Claude)"
        onPressed: root.assistantRequested(true, Assistant.wanted)
    }

    // bind with hl.dsp.global("criticality:assistantWindow")
    GlobalShortcut {
        appid: "criticality"
        name: "assistantWindow"
        description: "The assistant (Claude) in a window of its own: open it, bring it here, or put it away"
        onPressed: Assistant.summonWindow(true, Assistant.wanted)
    }

    // bind with hl.dsp.global("criticality:calculator")
    GlobalShortcut {
        appid: "criticality"
        name: "calculator"
        description: "Toggle the calculator"
        onPressed: root.calcRequested(true)
    }

    // bind with hl.dsp.global("criticality:timer") / ("criticality:stopwatch")
    GlobalShortcut {
        appid: "criticality"
        name: "timer"
        description: "Toggle the timer"
        onPressed: root.chronoRequested(true, "timer")
    }
    GlobalShortcut {
        appid: "criticality"
        name: "stopwatch"
        description: "Toggle the stopwatch"
        onPressed: root.chronoRequested(true, "stopwatch")
    }

    // criticality-shell ipc call cheatsheet toggle | open | close
    IpcHandler {
        target: "cheatsheet"

        function toggle(): void {
            root.cheatsheetOpen = !root.cheatsheetOpen;
        }
        function open(): void {
            root.cheatsheetOpen = true;
        }
        function close(): void {
            root.cheatsheetOpen = false;
        }
    }

    // criticality-shell ipc call settings toggle | open | close | section <id>
    IpcHandler {
        target: "settings"

        // open, bring it here, or close it once it is here
        function toggle(): void {
            root.summonSettings(true);
        }
        function open(): void {
            root.summonSettings(false);
        }
        function close(): void {
            root.settingsOpen = false;
        }
        // open on a tab: appearance, bar, plant, alarms, sounds, panels,
        // launcher, terminal, lock, capture, osk, logging, all
        function section(id: string): void {
            root.showSettings(id);
        }
    }

    // criticality-shell ipc call network-window toggle | open | close
    IpcHandler {
        target: "network-window"

        function toggle(): void {
            root.networkWindowOpen = !root.networkWindowOpen;
        }
        function open(): void {
            root.networkWindowOpen = true;
        }
        function close(): void {
            root.networkWindowOpen = false;
        }
    }
    // criticality-shell ipc call bluetooth-window toggle | open | close
    IpcHandler {
        target: "bluetooth-window"

        function toggle(): void {
            root.bluetoothWindowOpen = !root.bluetoothWindowOpen;
        }
        function open(): void {
            root.bluetoothWindowOpen = true;
        }
        function close(): void {
            root.bluetoothWindowOpen = false;
        }
    }

    // criticality-shell ipc call grapher toggle | open | close
    IpcHandler {
        target: "grapher"

        function toggle(): void {
            root.grapherOpen = !root.grapherOpen;
        }
        function open(): void {
            root.grapherOpen = true;
        }
        function close(): void {
            root.grapherOpen = false;
        }
    }

    // criticality-shell ipc call alarm-history toggle | open | close
    IpcHandler {
        target: "alarm-history"

        function toggle(): void {
            root.alarmHistoryOpen = !root.alarmHistoryOpen;
        }
        function open(): void {
            root.alarmHistoryOpen = true;
        }
        function close(): void {
            root.alarmHistoryOpen = false;
        }
    }

    // criticality-shell ipc call plant-room toggle | open | close
    IpcHandler {
        target: "plant-room"

        function toggle(): void {
            root.plantRoomOpen = !root.plantRoomOpen;
        }
        function open(): void {
            root.plantRoomOpen = true;
        }
        function close(): void {
            root.plantRoomOpen = false;
        }
    }

    // bind with hl.dsp.global("criticality:settings")
    GlobalShortcut {
        appid: "criticality"
        name: "settings"
        description: "Toggle the settings window (or bring it here)"
        onPressed: root.summonSettings(true)
    }

    // bind with hl.dsp.global("criticality:cheatsheet")
    GlobalShortcut {
        appid: "criticality"
        name: "cheatsheet"
        description: "Toggle the keybind cheatsheet"
        onPressed: root.cheatsheetOpen = !root.cheatsheetOpen
    }

    // bind with hl.dsp.global("criticality:switcher") and ...:switcherBack
    // (criticality.lua does, to Alt+Tab and Alt+Shift+Tab, and has the
    // modifier's release call switcherCommit)
    GlobalShortcut {
        appid: "criticality"
        name: "switcher"
        description: "Switch windows: the next one back"
        onPressed: root.switcher(1, true)
    }
    GlobalShortcut {
        appid: "criticality"
        name: "switcherBack"
        description: "Switch windows: the other way round"
        onPressed: root.switcher(-1, true)
    }
    // (a bind on release sends only `released`)
    GlobalShortcut {
        appid: "criticality"
        name: "switcherCommit"
        description: "Go to the window picked in the switcher"
        onPressed: root.switcherCommitRequested()
        onReleased: root.switcherCommitRequested()
    }

    // criticality-shell ipc call switcher toggle | open | close | next | prev
    IpcHandler {
        target: "switcher"

        function toggle(): void {
            if (root.switcherOpen)
                root.switcherOpen = false;
            else
                root.switcher(1, false);
        }
        function open(): void {
            if (!root.switcherOpen)
                root.switcher(1, false);
        }
        function close(): void {
            root.switcherOpen = false;
        }
        function next(): void {
            root.switcher(1, false);
        }
        function prev(): void {
            root.switcher(-1, false);
        }
    }

    // criticality-shell ipc call tools toggle | open | close | clipboard
    IpcHandler {
        target: "tools"

        function toggle(): void {
            root.toolsRequested(true, "tools");
        }
        function open(): void {
            root.toolsRequested(false, "tools");
        }
        // straight to the clipboard history; again to close
        function clipboard(): void {
            root.toolsRequested(true, "clipboard");
        }
        // one tool by itself: shot, text, colour, emoji, clipboard,
        // cheatsheet, calc, timer, stopwatch, keys; and term, the
        // dashboard's terminal
        function run(key: string): void {
            root.toolRunRequested(key, 0);
        }
        function close(): void {
            root.toolsCloseRequested();
        }
    }

    // bind with hl.dsp.global("criticality:tools") / ("criticality:clipboard")
    GlobalShortcut {
        appid: "criticality"
        name: "tools"
        description: "Toggle the tool rack"
        onPressed: root.toolsRequested(true, "tools")
    }
    GlobalShortcut {
        appid: "criticality"
        name: "clipboard"
        description: "Toggle the clipboard history"
        onPressed: root.toolsRequested(true, "clipboard")
    }

    // the notification log (the name Caelestia gives its sidebar), and
    // clearing it
    GlobalShortcut {
        appid: "criticality"
        name: "sidebar"
        description: "Toggle the notification log"
        onPressed: root.logRequested(true)
    }
    GlobalShortcut {
        appid: "criticality"
        name: "clearNotifs"
        description: "Clear every notification"
        onPressed: Notifs.clear()
    }

    // the power panel (Caelestia's session menu)
    GlobalShortcut {
        appid: "criticality"
        name: "session"
        description: "Open the plant power control (session) panel"
        onPressed: root.openRequested("session")
    }

    // media keys, for whichever player the dashboard has in hand
    GlobalShortcut {
        appid: "criticality"
        name: "mediaToggle"
        description: "Play or pause"
        onPressed: Players.active?.togglePlaying()
    }
    GlobalShortcut {
        appid: "criticality"
        name: "mediaNext"
        description: "Next track"
        onPressed: Players.active?.next()
    }
    GlobalShortcut {
        appid: "criticality"
        name: "mediaPrev"
        description: "Previous track"
        onPressed: Players.active?.previous()
    }
    GlobalShortcut {
        appid: "criticality"
        name: "mediaStop"
        description: "Stop playback"
        onPressed: Players.active?.stop()
    }

    IpcHandler {
        target: "osd"

        // (not "show": the ipc command line takes that as its own)
        function open(): void {
            root.osdRequested();
        }
    }

    // percent: 0-100
    IpcHandler {
        target: "brightness"

        function up(): void {
            Brightness.increment();
        }

        function down(): void {
            Brightness.decrement();
        }

        function set(percent: string): void {
            const v = parseFloat(percent);
            if (!isNaN(v))
                Brightness.set(v / 100);
        }
    }

    // bind with hl.dsp.global("criticality:launcher"). A release bind (the
    // Super tap: SUPER + SUPER_L with release) sends only a release, a plain
    // bind a press (and maybe a release after it), so toggle on whichever
    // comes first and let a release that follows a press go by.
    GlobalShortcut {
        property bool held: false

        appid: "criticality"
        name: "launcher"
        description: "Toggle the app launcher"
        onPressed: {
            held = true;
            root.launcherRequested(true);
        }
        onReleased: {
            if (held)
                held = false;
            else
                root.launcherRequested(true);
        }
    }

    // the backlight keys; the level gauges show the change
    GlobalShortcut {
        appid: "criticality"
        name: "brightnessUp"
        description: "Raise the screen brightness"
        onPressed: Brightness.increment()
    }
    GlobalShortcut {
        appid: "criticality"
        name: "brightnessDown"
        description: "Lower the screen brightness"
        onPressed: Brightness.decrement()
    }

    readonly property list<string> dashboardTabs: ["dashboard", "media", "performance", "weather", "operator", "simulator"]

    function tabIndex(tab: string): int {
        const t = String(tab ?? "").trim().toLowerCase();
        if (/^[0-9]+$/.test(t))
            return Math.min(Number(t), dashboardTabs.length - 1);
        return dashboardTabs.indexOf(t);
    }
}
