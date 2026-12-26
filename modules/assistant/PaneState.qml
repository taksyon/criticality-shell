// modules/assistant/PaneState.qml
import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// What the assistant's pane is at, and what its keys do, with nothing
// drawn: the tab on show, the list, menu or plate that is up, focus mode's
// folds, the folder and file lists, the words selected, what is asked
// before it is done, and the words of the workflows' lines. AssistantPane.qml is
// this with its parts laid out in it, and each part (PaneHeader,
// Conversation, PaneFoot ...) is handed it as `pane`.
Item {
    id: root

    // where it stands: "plate" (out of the frame) or "window"
    property string place: "plate"
    readonly property bool windowed: place === "window"
    // A low pane (a window tiled with another over or under it, the column
    // over the editor): what stands round the conversation draws in, so
    // most of the height is still for reading. The tabs go up into the
    // header where they fit beside its keys (`tabs.inHead`), the keys and
    // the gaps are shorter, and the workflows have one line. Judged by the
    // pane's own height alone, which nothing in it changes.
    readonly property bool low: height > 0 && height < Tokens.s(560)
    // the window it is in, whose resize holds the conversation's column
    // at its width till it rests (AppWindow.resizing; none on the plate)
    property AppWindow host: null
    // up: the plate is out, the window is open (wherever it is)
    property bool shown: false
    // and where it can be seen, which a window on another workspace is not
    // (Assistant.windowInView): a conversation is looked at only there
    property bool inView: shown
    // the plate's lock key, and whether the plate has the keyboard (always
    // while unlocked; in the window, always)
    property bool locked: false
    property bool engaged: true
    // the keys are in the box to type to Claude
    readonly property bool typing: entry?.activeFocus ?? false
    // the box to type in, the conversation's view and the picture held up
    // over the pane, as the pane that holds this has them
    property TextEdit entry: null
    property var view: null
    property Item lightboxView: null
    // the editor's bench (the plate's): its key stands beside the tabs
    property bool benchOn: false
    property bool benchOut: false
    signal benchToggled
    // Escape with nothing left for it to clear
    signal dismissed
    // the header's key: to the assistant's other place
    signal popRequested
    // a right click on a link in what is said, at a point of `words`
    signal linkAsked(string link, TextEdit words, point at)

    // a tab's key: "chat", "code", "codeb" ... (Assistant.pool)
    property string tab: "chat"
    readonly property var talk: Assistant.channel(tab)
    readonly property bool ready: Assistant.installed && Assistant.signedIn

    // ---- focus mode (assistant.focus) ----
    // A view over the conversation and nothing more: on a code tab each
    // stretch of tool rows (the rows between two of anything else) is
    // drawn as one summary row, made here from the rows' own tags and
    // bodies (no model is asked), and the log itself is never touched,
    // so turning it off draws every row again as it was.
    readonly property bool focusing: Config.assistant.focus && root.talk.tools
    // per row of the log, the index of the first row of its stretch (-1
    // for a row that is no tool's); per first row, its last and its
    // summary. Made again as rows come and go (the log's count), and
    // only while focusing.
    readonly property var stretches: {
        const log = root.talk.log;
        const n = log.count;
        const of = [], last = ({}), said = ({});
        // (a pane not shown has no rows to fold: worked out once it is)
        if (!root.focusing || root.talk.replaying || !root.shown)
            return {
                of: of,
                last: last,
                said: said
            };
        let start = -1, calls = [];
        const close = () => {
            if (start >= 0) {
                last[start] = start + calls.length - 1;
                said[start] = root.toolSummary(calls);
            }
            start = -1;
            calls = [];
        };
        for (let i = 0; i < n; i++) {
            const r = log.get(i);
            if (r.role !== "tool") {
                close();
                of.push(-1);
                continue;
            }
            if (start < 0)
                start = i;
            calls.push({
                tag: r.tag,
                body: r.body
            });
            of.push(start);
        }
        close();
        return {
            of: of,
            last: last,
            said: said
        };
    }
    // the stretches opened to their calls, by tab and the first call's id
    // (a stretch's index moves when old rows are let go of; its id does
    // not)
    property var opened: ({})

    function stretchKey(start: int): string {
        const r = start >= 0 && start < root.talk.log.count ? root.talk.log.get(start) : null;
        return r ? root.talk.key + ":" + (r.ref !== "" ? r.ref : String(r.at)) : "";
    }
    function toggleStretch(start: int): void {
        const k = root.stretchKey(start);
        const o = Object.assign({}, root.opened);
        if (o[k])
            delete o[k];
        else
            o[k] = true;
        root.opened = o;
    }
    // The tool rows laid out whole (the key at a row's end), by tab and
    // the row's own call (its ref, or when it was said), as a stretch is
    // (stretchKey): the view gives a row scrolled out of sight to the next
    // that comes in, which must not come in laid out whole, and the row's
    // own comes back so. Not by its place: the row at that place in the
    // next conversation (a new one, one taken back) is another call.
    property var wholeRows: ({})

    function toggleWhole(key: string): void {
        const o = Object.assign({}, root.wholeRows);
        if (o[key])
            delete o[key];
        else
            o[key] = true;
        root.wholeRows = o;
    }
    // "Read 4 files, ran 3 commands, edited 2 files": what a stretch of
    // calls did, by the kind of each call, in the order each kind first
    // came. A file read twice is one file.
    function toolSummary(calls: var): string {
        const kinds = [];
        const by = ({});
        const count = (kind, one, many, what) => {
            if (!by[kind]) {
                by[kind] = {
                    one: one,
                    many: many,
                    seen: [],
                    n: 0
                };
                kinds.push(kind);
            }
            const k = by[kind];
            if (what === undefined || !k.seen.includes(what)) {
                k.n++;
                if (what !== undefined)
                    k.seen.push(what);
            }
        };
        for (const c of calls) {
            const t = c.tag;
            if (t === "Read")
                count("read", "read 1 file", "read %n files", c.body);
            else if (t === "Edit" || t === "MultiEdit" || t === "NotebookEdit")
                count("edit", "edited 1 file", "edited %n files", c.body);
            else if (t === "Write")
                count("write", "wrote 1 file", "wrote %n files", c.body);
            else if (t === "Bash" || t === "BashOutput" || t === "KillShell")
                count("bash", "ran 1 command", "ran %n commands");
            else if (t === "Grep" || t === "Glob")
                count("find", "searched once", "searched %n times");
            else if (t === "WebFetch")
                count("fetch", "fetched 1 page", "fetched %n pages");
            else if (t === "WebSearch")
                count("web", "searched the web once", "searched the web %n times");
            else if (t === "Agent" || t === "Task")
                count("agent", "started 1 agent", "started %n agents");
            else if (t === "TodoWrite")
                count("todo", "updated the to-do list", "updated the to-do list %n times");
            else
                count("other", "used 1 other tool", "used %n other tools");
        }
        const s = kinds.map(k => by[k].n === 1 ? by[k].one : by[k].many.replace("%n", by[k].n)).join(", ");
        return s.charAt(0).toUpperCase() + s.slice(1);
    }
    // the Claude Code tab last on show here: the second key of the tab
    // row names it, and goes to it from the chat tab
    property string codeTab: "code"
    // a list in the conversation's place: "" | history | files | tabs |
    // folder | pass
    property string sheet: ""
    // the history on show: Claude Code's own past conversations are
    // looked for again, each time and only then (Assistant.lookOutside)
    readonly property bool historyShown: shown && sheet === "history"
    onHistoryShownChanged: if (historyShown)
        talk.lookOutside()
    // a menu rising from its key in the bank, over the conversation:
    // "" | model | effort | mode | commands (one PlateMenu, `bankMenu`)
    property string menu: ""
    // the header's more key's plate is down (headMenu: focus mode, the
    // other place)
    property bool headOpen: false
    // the agents' plate over the conversation, risen from the AGENTS key
    // (agentPop): the conversation stays on show under it
    property bool agentsOut: false
    // a picture of the conversation held up over the pane, or null:
    // {path, name} (openShot; Escape or a click puts it down)
    property var lightbox: null
    // Ctrl+Tab and Ctrl+Shift+Tab: the next open tab, or the one before,
    // round from the last to the first
    function stepTab(by: int): void {
        const open = Assistant.openTabs;
        const at = open.indexOf(tab);
        tab = open[((at < 0 ? 0 : at) + by + open.length) % open.length];
        view.stick = true;
    }
    // the Claude Code tabs open, and the tabs list's rows: one a tab, with
    // what it is doing, its folder (then, in amber, a warning with another
    // tab working there too, or in the same git repository) and its first
    // message, a pencil to give it a name of your own (emptied, its number
    // again) and a key to pick its folder; then NEW CLAUDE CODE TAB while
    // there is room
    readonly property var codeTabs: Assistant.channels.filter(c => c.tools && c.opened)
    readonly property var tabRows: codeTabs.map(c => ({
                key: c.key,
                label: c.title,
                detail: c.ask !== null ? "ASKS LEAVE" : c.busy ? "WORKING" : c.lingering ? "AGENTS AT WORK" : c.unseen ? "NEW MESSAGE" : "",
                note: [Assistant.tilde(c.directory)].concat(c.sharing.length === 0 ? [] : [(c.sharesFolder ? "SAME FOLDER AS " : "SAME REPOSITORY AS ") + (c.sharing.length === 1 ? c.sharing[0].title : c.sharing.length + " OTHER TABS")], root.firstWords(c) !== "" ? [root.firstWords(c)] : []).join(" · "),
                warn: c.sharing.length > 0,
                icon: "terminal",
                act: "folder_open",
                actTip: "Pick the folder " + c.name + " works in",
                rename: c.name,
                renameTip: "Name this tab (emptied: " + c.ownName + " again)",
                lit: c.key === root.tab,
                kept: c.key === "code"
            })).concat(codeTabs.length < Assistant.pool.length ? [
        {
            label: "NEW CLAUDE CODE TAB",
            icon: "add",
            kept: true,
            add: true
        }
    ] : [])

    // a conversation's first message, to tell its tab by
    function firstWords(c: var): string {
        for (let i = 0; i < c.log.count; i++)
            if (c.log.get(i).role === "you")
                return c.log.get(i).body.split("\n")[0];
        return "";
    }

    // why a tab's new name was not taken (Assistant.renameTab), said in
    // the tabs list's heading until the list is shut or a name is taken
    property string nameSaid: ""
    function nameTab(key: string, name: string): void {
        const said = Assistant.renameTab(key, name);
        nameSaid = said === "named" || said === "unnamed" ? "" : said;
        Sounds.play(nameSaid === "" ? "key-up" : "lockout");
    }
    onSheetChanged: {
        nameSaid = "";
        if (sheet !== "")
            menu = "";
    }

    // The folder list (`sheet` "folder"), from a tab's row of the tabs
    // list: the folders to go through, hidden ones too, from the one the
    // tab works in; WORK IN THIS FOLDER picks the one on show
    // (Assistant.setFolder), and the tab's working directory follows from
    // its next message. A refusal (gone, the tab at work) is said on that
    // row; picked, the tabs list is back.
    property string folderTab: ""
    property string folderDir: ""
    property var folderList: []
    property string folderSaid: ""

    function pickFolder(key: string): void {
        const c = Assistant.channel(key);
        folderTab = key;
        folderSaid = "";
        sheet = "folder";
        browseFolders(Assistant.isFolder(c.directory) ? c.directory : Assistant.home);
        engage();
    }
    function browseFolders(dir: string): void {
        folderDir = dir.replace(/\/+$/, "") || "/";
        folderList = [];
        folderLister.running = false;
        folderLister.command = ["ls", "-1pLA", "--", folderDir];
        folderLister.running = true;
    }
    // the folder on show, or "" for the setting's: back to the tabs list
    // once it is set
    function useFolder(dir: string): void {
        const said = Assistant.setFolder(folderTab, dir);
        if (!said.startsWith("set")) {
            folderSaid = said;
            return;
        }
        sheet = "tabs";
    }

    // The same two asked of the file picker, a window of its own: the plate
    // may be shut by the time it answers, so what is picked goes to the
    // conversation, or the tab, it was asked for.
    function askFolder(): void {
        const key = folderTab;
        FilePicker.ask({
            caller: "assistant:folder",
            owner: root,
            mode: "folder",
            title: "The folder this tab works in",
            folder: folderDir
        }, answer => {
            if (!answer.ok)
                return;
            const said = Assistant.setFolder(key, answer.path);
            if (sheet !== "folder" || folderTab !== key)
                return;
            if (said.startsWith("set"))
                sheet = "tabs";
            else
                folderSaid = said;
        });
    }
    function askFiles(): void {
        const talk = root.talk;
        sheet = "";
        FilePicker.ask({
            caller: "assistant",
            owner: talk,
            mode: "many",
            title: "Attach files",
            accept: "ATTACH"
        }, answer => {
            for (const p of answer.ok ? answer.paths : [])
                talk.attach(p);
        });
    }

    Process {
        id: folderLister

        stdout: StdioCollector {
            onStreamFinished: root.folderList = text.split("\n").filter(n => n.endsWith("/")).map(n => n.slice(0, -1))
        }
    }

    // Pass on (`sheet` "pass"): a reply, or what is selected in it, sent
    // to another Claude Code tab as its next message, saying where it
    // came from (Assistant.passTo): a turn begun there, or queued with
    // that tab in a turn (a tab whose folder is gone takes nothing).
    // `passing` {from, text, part}: part, the words are a selection.
    property var passing: null
    property string passSaid: ""
    readonly property var passRows: Assistant.channels.filter(c => c.tools && c.opened && c.key !== root.tab).map(c => ({
                key: c.key,
                label: c.title,
                detail: c.goneFolder() !== "" ? "FOLDER NOT THERE" : c.busy ? "AT WORK: QUEUED THERE" : c.lingering ? "AGENTS AT WORK" : "",
                note: Assistant.tilde(c.directory),
                icon: "terminal"
            })).concat(root.codeTabs.length < Assistant.pool.length ? [
        {
            label: "NEW CLAUDE CODE TAB",
            icon: "add",
            add: true
        }
    ] : [])

    // the words selected in a reply last, and its row (selected words are
    // only those of one paragraph or block of code)
    property TextEdit chosenEdit: null
    property int chosenRow: -1

    // (`choosing`: the mouse has let go of them, or they have held still
    // a moment where no mouse chose them: the reply menu comes up by
    // them. `dragging`: a button is down on the conversation.)
    property bool choosing: false
    property bool dragging: false

    onDraggingChanged: if (!dragging && chosenEdit !== null)
        chooseWait.restart()

    // (words of nothing but space are no choice: there is nothing in
    // them to answer, copy or pass on)
    function chose(words: TextEdit, row: int): void {
        if (words.selectedText.trim() !== "") {
            chosenEdit = words;
            chosenRow = row;
            choosing = false;
            chooseWait.restart();
        } else if (chosenEdit === words) {
            chosenEdit = null;
            chosenRow = -1;
            choosing = false;
            chooseWait.stop();
        }
    }
    // The reply menu's REPLY: the selected words go into the box as a
    // quote, under what is written there already, with the cursor under
    // them. Each use adds a quote of its own, so one message can answer
    // several parts of a reply, each under the words it answers.
    // the words chosen, as words: a selection over more than one
    // paragraph has their breaks as U+2029, and a line break inside one
    // as U+2028
    function chosenWords(): string {
        return chosenEdit === null ? "" : chosenEdit.selectedText.replace(/[\u2028\u2029]/g, "\n");
    }
    function quote(): void {
        const said = chosenWords().trim();
        if (said === "")
            return;
        const lines = said.split("\n").map(l => l.trim() === "" ? ">" : "> " + l).join("\n");
        const had = entry.text.replace(/\s+$/, "");
        chosenEdit.deselect();
        entry.text = (had === "" ? "" : had + "\n\n") + lines + "\n\n";
        entry.cursorPosition = entry.length;
        engage();
    }
    function copyChosen(): void {
        if (chosenWords() === "")
            return;
        Quickshell.execDetached(["wl-copy", "--", chosenWords()]);
        chosenEdit.deselect();
        engage();
    }

    readonly property alias chooseWait: chooseWait
    Timer {
        id: chooseWait

        interval: 200
        // (not while a button is held on them: letting go starts this
        // again, onDraggingChanged)
        onTriggered: root.choosing = root.chosenEdit !== null && !root.dragging
    }
    // the pass-on key on a reply: what is selected in it, or all of it
    function passReply(row: int): void {
        if (row < 0 || row >= talk.log.count)
            return;
        const part = chosenEdit !== null && chosenRow === row && chosenEdit.selectedText !== "";
        passing = {
            from: tab,
            text: part ? chosenWords() : talk.log.get(row).body,
            part: part
        };
        passSaid = "";
        sheet = "pass";
        engage();
    }
    function passTo(index: int): void {
        const it = passRows[index];
        if (!it || !passing)
            return;
        const key = it.add ? Assistant.openTab() : it.key;
        const said = key === "" ? "no room for another tab" : Assistant.passTo(passing.from, key, passing.text);
        if (said !== "sent" && said !== "queued") {
            passSaid = said;
            return;
        }
        passing = null;
        sheet = "";
    }

    // a notification clicked: the row it was about, its start at the top
    // (the conversation's end if it is near there)
    function bringIn(row: int): void {
        sheet = "";
        if (row < 0 || row >= view.count)
            return;
        // (the rows of a tab just changed to may not be laid out yet; the
        // view stops at its end, so a row near there brings the end)
        view.forceLayout();
        view.letGo();
        view.positionViewAtIndex(row, ListView.Beginning);
    }
    // now, for the agents' running times, ticking while they are shown
    property double now: Date.now()
    // ultracode asked for on a code tab, and not refused by the CLI
    readonly property bool ultraOn: root.talk.tools && root.talk.ultracode && root.talk.ultracodeAvailable !== 0

    // "Are you sure?" before what would cut agents at work short: "" |
    // stop (the stop key, Ctrl+C) | ultra (ultracode turned off) | close
    // (a code tab at work closed: `closingTab`). Asked in the foot, over
    // the box; gone when the agents are (or the tab is idle).
    property string confirming: ""
    readonly property int agentsAtWork: root.talk.agentsRunning
    onAgentsAtWorkChanged: if (agentsAtWork === 0 && confirming !== "close")
        confirming = ""
    property string closingTab: ""
    readonly property bool closingIdle: closingTab !== "" && Assistant.channel(closingTab).idle
    onClosingIdleChanged: if (closingIdle && confirming === "close")
        confirming = ""

    // the bin on a tab's row of the tabs list: an idle tab closes, one at
    // work asks first
    function dropTab(key: string): void {
        const c = Assistant.channel(key);
        if (!c.opened || key === "code" || !c.tools)
            return;
        if (c.idle) {
            confirming = "";
            Assistant.closeTab(key);
            return;
        }
        closingTab = key;
        confirming = "close";
    }

    // the stop key (`again` false) and Ctrl+C (true: a second Ctrl+C is
    // the yes, as in a terminal)
    function stopAsked(again: bool): void {
        if (agentsAtWork > 0 && !(again && confirming === "stop")) {
            confirming = "stop";
            return;
        }
        confirming = "";
        root.talk.stop();
    }
    // ultracode on or off, from the model list (the code tab's alone: the
    // other has no tools)
    function ultra(on: bool): void {
        if (!root.talk.tools || (on && root.talk.ultracodeAvailable === 0))
            return;
        if (!on && root.talk.ultracode && agentsAtWork > 0) {
            confirming = "ultra";
            return;
        }
        confirming = "";
        root.talk.setUltracode(on);
    }
    function confirmed(yes: bool): void {
        const what = confirming;
        confirming = "";
        if (!yes)
            return;
        if (what === "stop") {
            root.talk.stop();
        } else if (what === "ultra") {
            root.talk.setUltracode(false);
        } else if (what === "close") {
            // stopped, and closed once it has stopped (Channel.closing)
            const c = Assistant.channel(closingTab);
            closingTab = "";
            if (c.idle) {
                Assistant.closeTab(c.key);
            } else {
                c.closing = true;
                c.halt();
            }
        }
    }
    // the file list's directory, and what is in it (directories end in /)
    property string browseDir: ""
    property var browseList: []

    // where a conversation Claude Code keeps was had, by the entrypoint
    // its transcript names (the panel's own, here or on another machine,
    // is a program's: elsewhere)
    function whereHad(entry: string): string {
        return entry === "cli" ? "IN A TERMINAL" : String(entry).indexOf("vscode") >= 0 ? "IN VS CODE" : "ELSEWHERE";
    }
    function toggleSheet(name: string): void {
        sheet = sheet === name ? "" : name;
        headOpen = false;
        agentsOut = false;
        if (sheet === "files")
            browse(browseDir || root.talk.directory);
        now = Date.now();
        engage();
    }
    function toggleMenu(name: string): void {
        menu = menu === name ? "" : name;
        headOpen = false;
        agentsOut = false;
        if (menu !== "")
            sheet = "";
        if (menu === "model" && talk.tools)
            Assistant.checkUltracode(talk.model);
        engage();
    }

    // The header's more key: its plate down, or back up. One plate at a
    // time: the bank's menu and the agents' go.
    function toggleHead(): void {
        headOpen = !headOpen;
        menu = "";
        agentsOut = false;
        engage();
    }
    // The AGENTS key: the agents' plate up over the conversation, or
    // down again. The conversation is what it stands over: a list in its
    // place goes.
    function toggleAgents(): void {
        agentsOut = !agentsOut;
        menu = "";
        headOpen = false;
        if (agentsOut)
            sheet = "";
        now = Date.now();
        engage();
    }
    // an agent's key on that plate: the conversation goes to the call
    // that set it going, and the plate down to show it
    function openAgent(ref: string): bool {
        const l = talk.log;
        for (let i = l.count - 1; i >= 0; i--) {
            const r = l.get(i);
            if (r.role === "tool" && r.ref === ref) {
                agentsOut = false;
                view.stick = false;
                // (a call folded into its stretch has no height: the
                // view would land on the row after it, so the stretch
                // is opened first)
                const of = root.focusing ? (root.stretches.of[i] ?? -1) : -1;
                if (of >= 0 && root.opened[root.stretchKey(of)] !== true)
                    root.toggleStretch(of);
                bringIn(i);
                engage();
                return true;
            }
        }
        Sounds.play("lockout");
        return false;
    }

    // (and for the workflows' lines in the foot, while the pane is up)
    Timer {
        running: root.talk.agentsRunning > 0 && ((root.agentsOut && root.shown) || (root.shown && root.workflows.length > 0))
        interval: 1000
        repeat: true
        onTriggered: root.now = Date.now()
    }

    // the workflows at work on this tab, oldest first: a line each in the
    // foot, with how far it has got and about how long it has left
    readonly property var workflows: root.talk.workflowsRunning
    onWorkflowsChanged: now = Date.now()

    // a workflow, as its line names it: the script's name (or what it is
    // for)
    function workflowName(a: var): string {
        return a.type || a.description || "workflow";
    }
    // the stage it is in, as the tip on its name says it: "Stage 2 of 3:
    // check", as much of that as is known
    function workflowStage(a: var): string {
        const title = String(a.phaseTitle ?? "").trim();
        if (a.phases > 0)
            return "Stage " + Math.max(1, a.phase) + " of " + a.phases + (title !== "" ? ": " + title : "");
        return title !== "" ? "Stage: " + title : "No stage said yet";
    }

    // what a workflow's line says of its time at `t`: ESTIMATING until
    // there is an estimate, then ABOUT 4 MIN LEFT, ABOUT 1 H 05 MIN LEFT,
    // UNDER A MINUTE LEFT, and PAST ITS ESTIMATE once that has run out
    // with it still at work; with no share to go by, or a phase calling
    // its agents one at a time, how many of its agents so far are
    // through, or how long it has run
    function workflowWords(a: var, t: real): string {
        if (!(a.share >= 0) || a.serial)
            return a.units > 0 ? a.unitsDone + "/" + a.units + " AGENTS DONE" : "RUNNING " + root.clock(t - (a.started || t));
        const left = Assistant.workflowLeft(a, t);
        if (left < 0)
            return "ESTIMATING";
        if (left <= 0)
            return "PAST ITS ESTIMATE";
        if (left < 60000)
            return "UNDER A MINUTE LEFT";
        const m = Math.round(left / 60000);
        return m < 60 ? "ABOUT " + m + " MIN LEFT" : "ABOUT " + Math.floor(m / 60) + " H " + String(m % 60).padStart(2, "0") + " MIN LEFT";
    }

    // the tokens a workflow has spent so far, all its agents', for its
    // line: 640 TOK, 41.2K TOK, 412K TOK, 1.24M TOK; nothing until the CLI
    // has said
    function workflowTokens(a: var): string {
        const n = Number(a?.tokens);
        if (!(n >= 0))
            return "";
        if (n < 1000)
            return Math.round(n) + " TOK";
        if (n < 99950)
            return (n / 1000).toFixed(1) + "K TOK";
        if (n < 999500)
            return Math.round(n / 1000) + "K TOK";
        return (n / 1000000).toFixed(2) + "M TOK";
    }

    // when a message was said: the time, with the day before it when that
    // isn't today
    function saidAt(at: real): string {
        const d = new Date(at);
        const today = d.toDateString() === new Date().toDateString();
        return Qt.formatDateTime(d, today ? "hh:mm" : "d MMM hh:mm");
    }

    // a time taken, as m:ss (h:mm:ss past the hour)
    function clock(ms: real): string {
        const t = Math.max(0, Math.floor(ms / 1000));
        const h = Math.floor(t / 3600);
        const m = Math.floor(t / 60) % 60;
        const sec = String(t % 60).padStart(2, "0");
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + sec : m + ":" + sec;
    }

    function browse(dir: string): void {
        browseDir = dir.replace(/\/+$/, "") || "/";
        lister.running = false;
        lister.command = ["ls", "-1pL", "--group-directories-first", "--", browseDir];
        lister.running = true;
    }

    Process {
        id: lister

        stdout: StdioCollector {
            onStreamFinished: root.browseList = text.split("\n").filter(n => n !== "")
        }
    }

    // a local file as a URL an Image reads: each part of the path escaped,
    // so a name with # or ? in it is still the file's
    function fileUrl(path: string): string {
        return path === "" ? "" : "file://" + path.split("/").map(encodeURIComponent).join("/");
    }
    function openShot(shot: var): void {
        menu = "";
        lightbox = {
            path: String(shot.path),
            name: String(shot.name ?? String(shot.path).split("/").pop())
        };
        lightboxView.forceActiveFocus();
    }
    function closeShot(): void {
        if (lightbox === null)
            return;
        lightbox = null;
        engage();
    }

    function engage(): void {
        engaged = true;
        entry.forceActiveFocus();
        if (shown)
            Assistant.present(root, true);
    }

    function send(): void {
        if (!ready) {
            Assistant.check();
            return;
        }
        if (talk.send(entry.text)) {
            entry.clear();
            view.stick = true;
        }
    }

    // The last turn, for the keys under it (talkEnd): the row of your
    // last message and whether Claude has said anything since. Read once
    // the turn is over (nothing while a reply comes in, row by row), and
    // again as a row comes or goes.
    readonly property var lastTurn: {
        const l = talk.log;
        const n = l.count;
        if (talk.busy || n === 0)
            return null;
        for (let i = n - 1; i >= 0; i--) {
            const r = l.get(i);
            if (r.role === "claude" && r.tag !== "update") {
                for (let j = i - 1; j >= 0; j--)
                    if (l.get(j).role === "you")
                        return {
                            you: j,
                            reply: i
                        };
                return {
                    you: -1,
                    reply: i
                };
            }
            if (r.role === "you")
                return null;
        }
        return null;
    }
    // what COPY copies: every row headed CLAUDE since your last message,
    // in order, a blank line between them; not the rows headed CLAUDE ·
    // UPDATE (its word on how the work went), nor the tools' rows
    function lastReply(): string {
        const t = lastTurn;
        if (t === null)
            return "";
        const said = [];
        for (let i = t.you + 1; i < talk.log.count; i++) {
            const r = talk.log.get(i);
            if (r.role === "claude" && r.tag !== "update" && r.body.trim() !== "")
                said.push(r.body.trim());
        }
        return said.join("\n\n");
    }
    // your last message's words, without the line naming what went with
    // it (its attachments are not sent again: their bytes are gone)
    function lastAsked(): string {
        const t = lastTurn;
        if (t === null || t.you < 0)
            return "";
        return talk.log.get(t.you).body.replace(/(^|\n)⎘ [^\n]*$/, "").trim();
    }
    // the RETRY key: your last message sent again, for another reply
    // (after the one there is: the CLI keeps no way to take one back)
    function retry(): bool {
        const said = lastAsked();
        if (said === "" || !ready)
            return false;
        if (!talk.receive(said))
            return false;
        view.stick = true;
        engage();
        return true;
    }

    // A press on words that can be selected gives them the keyboard (for
    // Ctrl+C), and the plate under them never sees it. A click that
    // selected nothing was a click on the pane: the keys go back to the
    // box, as from a click anywhere else on it.
    function tapped(words: TextEdit): void {
        if (words.selectedText === "")
            engage();
    }

    // The faces and sizes of what is read: the config's, or the shell's
    // own where it names none ("" and 0).
    function face(name: string): string {
        return name !== "" ? name : Tokens.font.mono;
    }
    function size(px: int, own: int): int {
        return px > 0 ? Math.max(6, Tokens.font.px(px)) : own;
    }
    readonly property string messageFace: face(Config.assistant.messageFont)
    readonly property int messagePx: size(Config.assistant.messageFontSize, Tokens.font.body)
    readonly property string codeFace: face(Config.assistant.codeFont)
    readonly property int codePx: size(Config.assistant.codeFontSize, Tokens.font.small)
    readonly property string commandFace: face(Config.assistant.commandFont)
    readonly property int commandPx: size(Config.assistant.commandFontSize, Tokens.font.small)
    readonly property string summaryFace: face(Config.assistant.summaryFont)
    readonly property int summaryPx: size(Config.assistant.summaryFontSize, Tokens.font.tiny)
}
