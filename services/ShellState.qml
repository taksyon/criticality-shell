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
//   qs -c criticality ipc call record toggle         (or start, stop, window)
//   qs -c criticality ipc call keepAwake set 60      (minutes; 0 off, -1 until off)
//   qs -c criticality ipc call emoji toggle          (or open, close, symbols)
//   qs -c criticality ipc call calc toggle           (or open, close)
//   qs -c criticality ipc call assistant toggle      (or open, close, chat, code, tab <key>)
//   qs -c criticality ipc call assistant-window toggle   (or open, close, chat, code)
//   qs -c criticality ipc call timer toggle          (or open, close, start 5m; services/Chrono.qml)
//   qs -c criticality ipc call checklist toggle      (or open, close, add <text> <group>; services/Checklist.qml)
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
    // the page it is on: "keys", or "ipc" for the list of the shell's IPC
    // calls (assets/ipc.json). It opens on the keys unless asked for the
    // other (`ipcref`).
    property string cheatsheetPage: "keys"
    onCheatsheetOpenChanged: {
        if (!cheatsheetOpen)
            cheatsheetPage = "keys";
    }

    // the cheatsheet on its page of IPC calls: up on the keys it turns the
    // page, up on the calls it goes away
    function toggleIpcRef(): void {
        if (cheatsheetOpen && cheatsheetPage === "ipc") {
            cheatsheetOpen = false;
            return;
        }
        cheatsheetPage = "ipc";
        cheatsheetOpen = true;
    }
    // the settings window (modules/settings): a window of its own. Open
    // it with summonSettings(), which brings it to you when it is open on
    // another workspace
    property bool settingsOpen: false
    // its title, which is how the shell finds it among Hyprland's windows
    readonly property string settingsTitle: "Shell settings"
    // the tab it is to open on, or to be sent to while open: a section's id
    // ("appearance", "bar", ...) or "all"; the window empties it as it goes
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
    signal settingsSectionRequested

    function showSettings(section: string): void {
        settingsSection = section;
        if (settingsOpen)
            settingsSectionRequested();
        summonSettings(false);
    }

    // Open the settings window, or follow you with it, as every window
    // of an app does (its keeper, services/WindowKeep.qml): with `toggle`
    // (its key, ipc toggle) it closes once it is in front of you.
    function summonSettings(toggle: bool): void {
        ShellApps.find("settings").summon(toggle);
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
        // picking for someone: they get the window, and nothing is focused
        if (switcherPurpose !== "") {
            const purpose = switcherPurpose;
            switcherPurpose = "";
            switcherOpen = false;
            windowPicked(purpose, address);
            return;
        }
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

    // The switcher as a picker of one window, for another part of the
    // shell (the recorder's "record"): it opens on the window in hand,
    // waits for Enter or a click, and says windowPicked(purpose, address)
    // instead of going there. Put away any other way, it says
    // windowPickCancelled(purpose).
    property string switcherPurpose: ""
    signal windowPicked(string purpose, string address)
    signal windowPickCancelled(string purpose)

    function pickWindow(purpose: string): void {
        if (switcherOpen && switcherPurpose !== "" && switcherPurpose !== purpose)
            windowPickCancelled(switcherPurpose);
        switcherPurpose = purpose;
        switcherHeld = false;
        if (switcherOpen)
            return;
        switcherFirst = 0;
        switcherFrom = Hypr.activeToplevel?.address ?? "";
        switcherOpen = true;
    }
    onSwitcherOpenChanged: if (!switcherOpen && switcherPurpose !== "") {
        const purpose = switcherPurpose;
        switcherPurpose = "";
        windowPickCancelled(purpose);
    }

    // windows on the focused monitor listen for these
    signal openRequested(string name)
    // the same panel brought out and never put away: one that is out
    // already stays (a toast's click, services/Toasts.qml)
    signal showRequested(string name)
    signal closeRequested
    // Put away whatever is out and has the keyboard: the cheatsheet alone
    // if it is up (it lies over the rest), else the panels, the tool rack,
    // an armed shutter (the preview is a window, closed as one). Whoever
    // closes something counts it in `dismissed`, so dismiss() can say
    // whether anything was.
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

    // Answers "closed" or "none", so a compositor's close-window key can
    // close a panel when one is out and the window otherwise (README).
    IpcHandler {
        target: "panels"

        // put away what is out: the window switcher first, then the
        // cheatsheet, else the panels out on the focused screen (the bar's,
        // the dashboard, the launcher, the tool rack and the like) and the
        // screenshot picker, but not a locked plate; says closed, or none
        // when nothing was out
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
    // somebody is at the lock: a key, a touch or the pointer in the last
    // while (the lock screen sets it)
    property bool lockAttended: false
    // the dashboard on the focused monitor listens for these; tab -1 keeps
    // the current one
    signal dashboardRequested(int tab, bool toggle)
    signal dashboardCloseRequested
    // step an open dashboard's page (+1 next, -1 previous)
    signal dashboardStepRequested(int step)
    // the dashboard's terminal tray, on the focused monitor
    signal terminalRequested(bool toggle)
    signal terminalCloseRequested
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
    // the assistant (Claude) on the focused monitor; tab "chat", "code",
    // another Claude Code tab's key ("codeb" ...) or "" for the one it was on
    signal assistantRequested(bool toggle, string tab)
    signal assistantCloseRequested
    // The assistant wherever it is: its window when that is open (brought
    // to you, as its key brings it), else the plate. For what is about a
    // conversation and not about one of the two: a question put over IPC,
    // a file attached, dictation.
    function assistantWanted(tab: string): void {
        if (Assistant.windowOpen)
            Assistant.summonWindow(false, tab);
        else
            assistantRequested(false, tab);
    }
    // One of its notifications clicked: shown where you are and nothing
    // moved. The window does where it is in view; one open on another
    // workspace stays there and the plate comes out. (It is brought only
    // where no plate can come out, over a fullscreen window: a click is
    // to show the reply.)
    function assistantNoticed(tab: string): void {
        if (!Assistant.windowOpen || !Assistant.windowInView)
            assistantRequested(false, tab);
        if (Assistant.windowOpen && (Assistant.windowInView || !Assistant.plateOut))
            Assistant.summonWindow(false, tab);
    }
    // a question over IPC sent on a tab: "sent", or why not (the tab's
    // folder gone, said there too; else a file still being read)
    function askedOf(c: var, text: string): string {
        if (c.send(text))
            return "sent";
        const lost = c.goneFolder();
        return lost !== "" ? "no folder: " + lost + " is not there" : "busy";
    }
    // the editor (Procedures) on the bench out of the assistant plate, on
    // the focused monitor: `toggle` puts it back if it is out; a path is
    // opened in it
    signal editorBenchRequested(bool toggle, string path)
    // the service bay's rail on the focused monitor (border.tools "bay"):
    // "show", "hide", "toggle", or "edit" for its EDIT RAIL page
    signal bayRequested(string how)
    // the timer and stopwatch on the focused monitor; mode "timer",
    // "stopwatch", or "" for the one shown last (Chrono has their IPC)
    signal chronoRequested(bool toggle, string mode)
    signal chronoCloseRequested
    // the checklist on the focused monitor (services/Checklist.qml has its
    // IPC)
    signal checklistRequested(bool toggle)
    signal checklistCloseRequested
    // the shift handover on the focused monitor (services/Handover.qml has
    // its IPC, and asks by itself at a login)
    signal handoverRequested(bool toggle)
    signal handoverCloseRequested
    // the tool rack on the focused monitor; page "tools" or "clipboard"
    signal toolsRequested(bool toggle, string page)
    signal toolsCloseRequested
    // one tool of the rack by its key (Toolbox.tools), after `delay` ms
    // for those that look at the screen
    signal toolRunRequested(string key, int delay)
    // the shutter (modules/shutter): purpose and auto as for its arm()
    signal screenshotRequested(string purpose, string auto)
    // the shutter's preview, on a picture file to mark up (the archive's
    // DARKROOM key); the file is left where it is
    signal darkroomRequested(string file)

    IpcHandler {
        target: "bar"

        // hide or show the bar
        function toggle(): void {
            root.barHidden = !root.barHidden;
        }

        // open one of the bar's panels: core, channels, alarms, audio,
        // network, bluetooth, battery, notifs, clock, session, window,
        // kblayout, updates, drives
        function open(panel: string): void {
            root.openRequested(panel);
        }

        // close the open panel
        function close(): void {
            root.closeRequested();
        }

        // put a profile on the bar (bar.profiles), by name: for a key,
        // or a script that knows where the machine is
        function profile(name: string): string {
            return BarLayout.applyProfile(name) ? "ok" : "no profile " + name + " (there are: " + (BarLayout.profileNames.join(", ") || "none") + ")";
        }

        // the bar's profiles, a line each, the one in force marked *, and
        // the outputs one is put on for by itself
        function profiles(): string {
            return BarLayout.profileNames.map(n => (n === Config.bar.profile ? "* " : "  ") + n + (BarLayout.outputsOf(n).length > 0 ? "\t" + BarLayout.outputsOf(n).join(", ") : "")).join("\n");
        }
    }

    IpcHandler {
        target: "dashboard"

        // the dashboard
        function toggle(): void {
            root.dashboardRequested(-1, true);
        }

        function close(): void {
            root.dashboardCloseRequested();
        }

        // open it on a tab: dashboard, media, performance, weather, operator,
        // simulator (or 0-5)
        function open(tab: string): void {
            root.dashboardRequested(root.tabIndex(tab), false);
        }

        // the next or previous tab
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

        // the launcher
        function toggle(): void {
            root.launcherRequested(true);
        }

        function open(): void {
            root.launcherRequested(false);
        }

        function close(): void {
            root.launcherCloseRequested();
        }
        // the order its programs stand in with nothing typed: used, recent, az or za
        function sort(order: string): string {
            if (!Apps.sorts.some(x => x.key === order))
                return "unknown order: " + Apps.sorts.map(x => x.key).join(" | ");
            return Apps.setSort(order) ? "ok" : Apps.refusal;
        }

        // an app started outside the launcher (a key of Hyprland's, say)
        // counts toward its "most used" as a launch from it does: the
        // command line it was started with, or its desktop id. Says the id
        // it counted for, or "" when no installed app starts that.
        function launched(command: string): string {
            const e = Apps.entryFor(command);
            if (!e)
                return "";
            Apps.told(e);
            return e.id;
        }

        // open it with that text typed, such as ":term" or ":scheme" (the
        // colon may be left off); "wallpaper colour" is the wallpaper's colour
        // selector, "nix ripgrep" searches nixpkgs and "pass" lists your
        // passwords
        function command(text: string): void {
            const t = text.trim();
            root.launcherCommandRequested(t.startsWith(":") ? t + " " : ":" + t + " ");
        }
    }

    IpcHandler {
        target: "controls"

        // the control panel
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

    IpcHandler {
        target: "apps"

        // the apparatus rack: the shell's own apps
        function toggle(): void {
            root.appsRequested(true);
        }
        function open(): void {
            root.appsRequested(false);
        }
        function close(): void {
            root.appsCloseRequested();
        }
        // <grid|list> its keys as a grid or a list
        function view(view: string): string {
            if (!RackState.views.includes(view))
                return "unknown view: " + RackState.views.join(" | ");
            // (false: apps.json can't be read)
            return RackState.setView(view) ? "ok" : RackState.refusal;
        }
        // the order its keys stand in: rack, az, za, used or recent
        function sort(order: string): string {
            if (!RackState.sorts.some(x => x.key === order))
                return "unknown order: " + RackState.sorts.map(x => x.key).join(" | ");
            return RackState.setSort(order) ? "ok" : RackState.refusal;
        }
    }

    // bind with hl.dsp.global("criticality:apps")
    GlobalShortcut {
        appid: "criticality"
        name: "apps"
        description: "Toggle the apparatus rack (the shell's own apps)"
        onPressed: root.appsRequested(true)
    }

    IpcHandler {
        target: "emoji"

        // the emoji picker
        function toggle(): void {
            root.emojiRequested(true, "");
        }
        function open(): void {
            root.emojiRequested(false, "");
        }
        function close(): void {
            root.emojiCloseRequested();
        }
        // the picker, on the Unicode symbols; again to close it
        function symbols(): void {
            root.emojiRequested(true, "symbols");
        }
        // the picker, on the Nerd Fonts glyphs; again to close it
        function nerd(): void {
            root.emojiRequested(true, "nerd");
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

    IpcHandler {
        target: "calendar"

        // the shift calendar's window: the month, its entries and the
        // subscribed calendars
        function toggle(): void {
            ShellApps.find("calendar").toggle();
        }
        function open(): void {
            ShellApps.find("calendar").open();
        }
        function close(): void {
            ShellApps.find("calendar").close();
        }
        // log an entry: day 2026-12-18, today or tomorrow; time 14:30, 2pm, or
        // "" for all day; reminded ten minutes ahead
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
            // ("" when refused: calendar.json can't be read)
            return Agenda.add({
                title: title,
                date: k,
                time: at,
                repeat: "none",
                remind: 10
            }) ? "logged for " + k + (at ? " " + at : "") : Agenda.refusal || "the calendar isn't loaded yet";
        }
    }

    // bind with hl.dsp.global("criticality:calendar")
    GlobalShortcut {
        appid: "criticality"
        name: "calendar"
        description: "Toggle the calendar's window"
        onPressed: ShellApps.find("calendar").toggle()
    }

    IpcHandler {
        target: "calc"

        // the calculator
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
    //                                       | jobs | stopJob <tab key (chat, code, codeb ...) | name | all>
    //                                       | tabs | newTab | tab <key>
    //                                       | askTab <key> <text> | closeTab <key>
    // crit-shell ipc call bay toggle | open | close | edit
    IpcHandler {
        target: "bay"

        // the service bay's rail on the focused screen (border.tools "bay")
        function toggle(): void {
            root.bayRequested("toggle");
        }
        function open(): void {
            root.bayRequested("show");
        }
        function close(): void {
            root.bayRequested("hide");
        }
        // EDIT RAIL beside it (a right click on the rail): which tools
        // have a key and in what order; again puts the page back
        function edit(): void {
            root.bayRequested("edit");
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
        // with it is still being read, "no folder: <it> is not there" for a
        // code tab whose folder has gone
        function ask(text: string): string {
            root.assistantWanted("chat");
            return Assistant.chat.send(text) ? "sent" : "busy";
        }
        function askCode(text: string): string {
            root.assistantWanted("code");
            return root.askedOf(Assistant.code, text);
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
        // listed, a tab's key (chat, code, codeb ...) for that tab's, "all"
        function jobs(): string {
            return Assistant.jobs();
        }
        function stopJob(which: string): string {
            return Assistant.stopJob(which);
        }
        // the tabs open, a line each: its key, its name, what it is doing,
        // a code tab's folder, and its engine where that is not claude
        function tabs(): string {
            return Assistant.tabs();
        }
        // another Claude Code tab (five at most), with the plate out on
        // it: its key (codeb, codec, ...), or why not
        function newTab(): string {
            const key = Assistant.openTab();
            if (key === "")
                return "no room: all " + Assistant.pool.length + " " + (Assistant.allClaude ? "claude code" : "code") + " tabs are open";
            root.assistantRequested(false, key);
            return key;
        }
        // the plate on a tab open, by its key (as `tabs` lists them)
        function tab(key: string): string {
            if (!Assistant.openTabs.includes(key))
                return "no such tab: " + key + " (open: " + Assistant.openTabs.join(" ") + ")";
            root.assistantRequested(false, key);
            return "shown";
        }
        // put a question to the tab of that key: sent, busy, no folder (its
        // folder gone), or no such tab
        function askTab(key: string, text: string): string {
            if (!Assistant.openTabs.includes(key))
                return "no such tab: " + key + " (open: " + Assistant.openTabs.join(" ") + ")";
            root.assistantWanted(key);
            return root.askedOf(Assistant.channel(key), text);
        }
        // the same with the words in a text file, and nothing brought out
        // on the screen
        function askFile(key: string, path: string): string {
            return Assistant.askFile(key, path);
        }
        // a tab as `crit-remote` reads it, in JSON (Assistant.follow): its
        // rows from number `from` on, how the calls of the rows `open` stand
        function follow(key: string, from: int, open: string): string {
            return Assistant.follow(key, from, open);
        }
        // answer the leave asked on a tab, by the id `follow` gives it:
        // allow, always or refuse; says allowed, refused, or why not
        function answer(key: string, id: string, how: string): string {
            return Assistant.answerLeave(key, id, how);
        }
        // who answers on the tab of that key: claude, codex or local (an
        // open model). Another than the one on it begins a new
        // conversation there, the one on it put away: set, busy, or no
        // such tab or engine
        function engine(key: string, name: string): string {
            if (!Assistant.openTabs.includes(key))
                return "no such tab: " + key + " (open: " + Assistant.openTabs.join(" ") + ")";
            return Assistant.channel(key).setEngine(name);
        }
        // close a Claude Code tab, its conversation put away in the
        // history: only while it is idle (closed, busy, kept or no such tab)
        function closeTab(key: string): string {
            return Assistant.closeTab(key);
        }
        // the folder a Claude Code tab works in from its next message (""
        // for assistant.directory): set, set and who else works there, or
        // why not (no such folder, at work)
        function folder(key: string, path: string): string {
            return Assistant.setFolder(key, path);
        }
        // a name of your own for a Claude Code tab, by its key, in place
        // of CLAUDE CODE n ("" takes it back): named, unnamed, or why not
        // (taken, no such tab)
        function rename(key: string, name: string): string {
            return Assistant.renameTab(key, name);
        }
        // a Claude Code session started elsewhere (a terminal, another
        // machine) taken up on a code tab by its id, in the folder it was
        // made in: resumed, or why not (no such session, at work, taken)
        function resume(key: string, id: string): string {
            return Assistant.resumeSession(key, id);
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

    IpcHandler {
        target: "terminal"

        // the dashboard's terminal tray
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

    // bind with hl.dsp.global("criticality:checklist")
    GlobalShortcut {
        appid: "criticality"
        name: "checklist"
        description: "Toggle the checklist"
        onPressed: root.checklistRequested(true)
    }

    IpcHandler {
        target: "settings"

        // the settings window (open on another workspace: brought to yours)
        function toggle(): void {
            // open, bring it here, or close it once it is here
            root.summonSettings(true);
        }
        function open(): void {
            root.summonSettings(false);
        }
        function close(): void {
            root.settingsOpen = false;
        }
        // open it on a tab: common, appearance, bar, plant, alarms, sounds,
        // panels, launcher, fuelmap, terminal, editor, lock, capture, screens,
        // network, bluetooth, osk, logging, nixos (the plant room), machine
        // (what this machine has of its own), trials (what is switched off
        // until tried), all
        function section(id: string): void {
            root.showSettings(id);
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

    // bind with hl.dsp.global("criticality:ipcref")
    GlobalShortcut {
        appid: "criticality"
        name: "ipcref"
        description: "Toggle the list of the shell's IPC calls (the cheatsheet's second page)"
        onPressed: root.toggleIpcRef()
    }

    IpcHandler {
        target: "ipcref"

        // the list of these calls on a card: the cheatsheet's second page
        // (Tab on the card turns to it too)
        function toggle(): void {
            root.toggleIpcRef();
        }
        function open(): void {
            root.cheatsheetPage = "ipc";
            root.cheatsheetOpen = true;
        }
        function close(): void {
            if (root.cheatsheetPage === "ipc")
                root.cheatsheetOpen = false;
        }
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

    IpcHandler {
        target: "switcher"

        // the window switcher (Alt+Tab)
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
        // open it, or step on or back in it
        function next(): void {
            root.switcher(1, false);
        }
        function prev(): void {
            root.switcher(-1, false);
        }
    }

    IpcHandler {
        target: "tools"

        // the tool rack
        function toggle(): void {
            root.toolsRequested(true, "tools");
        }
        function open(): void {
            root.toolsRequested(false, "tools");
        }
        function close(): void {
            root.toolsCloseRequested();
        }
        // the clipboard history; again to close it
        function clipboard(): void {
            root.toolsRequested(true, "clipboard");
        }
        // one tool by itself: shot, text, colour, emoji, clipboard,
        // cheatsheet, calc, timer, stopwatch, keys; term, the dashboard's
        // terminal; or any app of the apparatus rack by its key: files,
        // settings, grapher, units, ...
        function run(key: string): void {
            root.toolRunRequested(key, 0);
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

        // the level gauges (volume, backlight)
        function open(): void {
            // (not "show": the ipc command line takes that as its own)
            root.osdRequested();
        }
    }

    IpcHandler {
        target: "brightness"

        // a step of backlight
        function up(): void {
            Brightness.increment();
        }

        function down(): void {
            Brightness.decrement();
        }

        // the backlight, 0-100, or a step from where it is: +5, -3
        function set(percent: string): void {
            const t = percent.trim();
            const v = parseFloat(t);
            if (isNaN(v))
                return;
            if (t.startsWith("+") || t.startsWith("-"))
                Brightness.stepBy(v / 100);
            else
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
