// modules/assistant/AssistantPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The assistant's pane: Claude (services/Assistant.qml, through the Claude
// Code CLI and its sign-in), as the plate out of the frame shows it
// (AssistantPlate.qml) and the window of its own does (AssistantWindow.qml).
// Tabs, each a conversation of its own:
//
//   CLAUDE        no tools: it can't read a file or run a command
//   CLAUDE CODE   Claude Code, working in assistant.directory; it asks
//                 leave here before a command or a write. Up to five of
//                 them (CLAUDE CODE 2 ...), each its own claude: the second
//                 key of the tab row is the one on show, and opens the
//                 list of them (`sheet` "tabs"), where one is opened,
//                 gone to or closed (dropTab: at work, it asks first), and
//                 given a folder of its own to work in (`sheet` "folder"),
//                 with a warning on two tabs in one folder
//
// A reply (or what is selected in it) is passed on to another code tab as
// its next message by the key beside its copy key (`sheet` "pass").
//
// Enter sends, Shift+Enter starts a new line; Escape puts a list away,
// refuses leave, clears what is typed, and after that is the host's
// (`dismissed`: the plate goes away, the window stays). Ctrl+N starts the
// conversation afresh, Ctrl+Tab goes on to the next tab and Ctrl+Shift+Tab
// back, Ctrl+C stops a reply. While leave is asked, Enter gives it and
// Escape refuses. With agents at work, the stop key, Ctrl+C and ultracode
// turned off ask "are you sure?" first (`confirming`): a second Ctrl+C or
// the bar's key is the yes, Escape the no; so does closing a code tab at
// work.
//
// Under the conversation, a row of keys: attach a file (a small file list
// in the conversation's place), slash commands, the agents Claude has set
// going, the model, effort and ultracode, the permission mode, and
// dictation. Ctrl+V pastes a picture or copied files off the clipboard as
// attachments (words as words). The header has, on the plate, the lock
// left of its name, and on the right the past conversations, a new one
// and a more key, whose small plate of keys (`headOpen`, Ctrl+O) has the
// rest: focus mode and the key that sends the assistant to its other
// place (`place`: off the plate into the window, out of the window back
// onto the plate). The agents are on a plate over the conversation
// (`agentsOut`); lists (files, history, tabs) are shown in the
// conversation's place: `sheet`. A workflow at
// work has a line of its own under the status line: a rod of how far it
// has got and about how long it has left (`workflows`).
//
// Under the last message, a lit rule marks the end (END, or LIVE while a
// reply is coming), and once the last reply is in, its COPY and RETRY keys
// over the rule (`lastTurn`); scrolled up away from it, a key in a lane of its own
// under the conversation goes back down (endKey). The keys are `strong` ones, to be
// found at a glance; on the narrowest plate the agents and mode keys keep
// only a glyph (`bank.compact`), and in a low pane all of this draws in
// (`low`), so most of the height is still for the conversation.
//
// A reply finished on another tab lights that tab's lamp orange until it
// is looked at; a reply is looked at once the pane is in view on its tab
// with no list over it (`sees`). Which tab is in view is told to the
// service (`looking`), which leaves that tab out of its notifications; a
// clicked one brings its reply into view (bringIn). With the plate out and
// the window up, both show the same two conversations; what is typed is
// each one's own (and each tab's: `drafts`), and what is dictated or pasted goes to the one last
// given the keyboard (Assistant.isFront).
//
// What is read here can be selected with the mouse and copied (Ctrl+C):
// messages and code in themselves (a TextEdit that can't be typed in), the
// rest (times, a tool's row, the panel's notes, what leave is asked for,
// the status line, queued messages, an agent's line, a workflow's) through
// `Pick`. Not the legends: the header, the keys, the lists you pick from.
// A file or a picture dragged onto the pane is attached to the next
// message, and an attachment's name is changed by a click on it. The pane
// opens on the tab last on show (Assistant.lastTab). The faces and sizes
// of messages, code, commands and summaries are the config's
// (assistant.messageFont, ...).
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
    readonly property bool typing: entry.activeFocus
    // the editor's bench (the plate's): its key stands beside the tabs
    property bool benchOn: false
    property bool benchOut: false
    signal benchToggled
    // Escape with nothing left for it to clear
    signal dismissed
    // the header's key: to the assistant's other place
    signal popRequested

    onShownChanged: {
        // Its rows are let go as it hides and made anew as it shows: what
        // pointed into them goes, and the view goes back where it was
        // (kept at the end if it was there, as a reply grows meanwhile).
        if (!shown) {
            view.kept = view.stick ? -1 : view.last;
            view.keptInto = view.lastInto;
            chosenEdit = null;
            chosenRow = -1;
            choosing = false;
            chooseWait.stop();
        } else {
            view.back();
        }
        Assistant.present(root, shown);
        if (shown) {
            takeOver();
            Assistant.onTab(tab);
        }
    }
    onTypingChanged: if (typing && shown)
        Assistant.present(root, true)
    Component.onCompleted: {
        draftTab = tab;
        if (Assistant.channel(tab).tools)
            codeTab = tab;
        if (shown) {
            Assistant.present(root, true);
            takeOver();
            Assistant.onTab(tab);
        }
    }

    // what is typed, handed to the other place as the assistant goes there
    // (takeDraft: and gone from here)
    function draft(): string {
        return entry.text;
    }
    function takeDraft(): string {
        const t = entry.text;
        entry.clear();
        return t;
    }
    // handed over from the other place: its tab, and what was typed there
    // goes after what is typed here
    function takeOver(): void {
        const h = Assistant.handover;
        if (!h || h.to !== place || !shown)
            return;
        Assistant.handover = null;
        if (Assistant.tabFor(h.tab) !== "")
            tab = Assistant.tabFor(h.tab);
        if (h.text !== "") {
            entry.insert(entry.length, (entry.length > 0 && !/\s$/.test(entry.text) ? " " : "") + h.text);
            entry.cursorPosition = entry.length;
        }
        view.stick = true;
    }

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
    onTabChanged: {
        sheet = "";
        menu = "";
        headOpen = false;
        agentsOut = false;
        lightbox = null;
        confirming = "";
        // (`talk` may not have followed `tab` yet)
        if (Assistant.channel(tab).tools)
            codeTab = tab;
        turnDraft();
        if (shown)
            Assistant.onTab(tab);
    }
    // A tab closed (here, on the other pane, over IPC), or found closed
    // once the state file is read: the pane goes to the first code tab,
    // and what was typed there goes with the tab (one opened again with
    // that key starts with nothing said).
    function stayOnOpenTab(): void {
        if (!Assistant.loaded)
            return;
        const open = Assistant.openTabs;
        if (!Assistant.channel(codeTab).opened)
            codeTab = "code";
        if (Assistant.tabFor(tab) !== tab)
            tab = "code";
        for (const k of Object.keys(drafts))
            if (!open.includes(k))
                delete drafts[k];
    }
    readonly property var openTabs: Assistant.openTabs
    onOpenTabsChanged: Qt.callLater(stayOnOpenTab)
    Connections {
        target: Assistant

        function onLoadedChanged(): void {
            root.stayOnOpenTab();
        }
    }
    // Ctrl+Tab and Ctrl+Shift+Tab: the next open tab, or the one before,
    // round from the last to the first
    function stepTab(by: int): void {
        const open = Assistant.openTabs;
        const at = open.indexOf(tab);
        tab = open[((at < 0 ? 0 : at) + by + open.length) % open.length];
        view.stick = true;
    }
    // What is typed is each tab's own: going to the other tab puts this
    // one's words by and brings back what was left there. `draftTab` is
    // the tab the box's words belong to ("" until the pane is made).
    property var drafts: ({})
    property string draftTab: ""

    function turnDraft(): void {
        if (draftTab === "" || draftTab === tab)
            return;
        drafts[draftTab] = entry.text;
        draftTab = tab;
        entry.text = drafts[tab] ?? "";
        entry.cursorPosition = entry.length;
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

    // this tab's reply is on show: it is no longer new (cleared after
    // this binding has settled, not inside it)
    readonly property bool sees: root.inView && root.sheet === "" && root.talk.unseen
    onSeesChanged: if (sees)
        Qt.callLater(root.seen)

    function seen(): void {
        if (root.sees)
            root.talk.unseen = false;
    }
    // the tab whose conversation is on show, for the notifications (none
    // for a tab in view)
    readonly property string looking: inView && sheet === "" ? tab : ""
    onLookingChanged: Assistant.look(root, looking)
    Component.onDestruction: {
        Assistant.look(root, "");
        Assistant.present(root, false);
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
    // for) and the phase it is in
    function workflowName(a: var): string {
        const name = a.type || a.description || "workflow";
        return name + (a.phaseTitle ? " · " + a.phaseTitle : "");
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

    // the agents list: those at work, then those finished, latest first
    function agentRows(list: var): var {
        const at = list.filter(a => a.status === "run");
        const done = list.filter(a => a.status !== "run").reverse();
        let rows = [];
        if (at.length > 0)
            rows = rows.concat([
                {
                    head: true,
                    label: "AT WORK"
                }
            ], at.map(a => root.agentRow(a)));
        if (done.length > 0)
            rows = rows.concat([
                {
                    head: true,
                    label: "FINISHED"
                }
            ], done.map(a => root.agentRow(a)));
        return rows;
    }

    // an agent as a row of the agents list
    // (a running one's time ticks in the row itself, from `since`: the
    // list stays as it is from one second to the next)
    function agentRow(a: var): var {
        const took = a.status === "run" ? -1 : a.took >= 0 ? a.took : a.ended > 0 ? a.ended - a.started : -1;
        const word = ({
                run: "RUNNING",
                done: "DONE",
                failed: "FAILED",
                stopped: "STOPPED",
                ended: "ENDED"
            })[a.status] ?? a.status.toUpperCase();
        const said = [a.type + (a.kind === "workflow" ? " workflow" : "") + (a.background ? " · background" : "") + (a.depth > 1 ? " · nested" : "")];
        if (a.model !== "")
            said.push(a.model.replace(/^claude-/, ""));
        if (a.tools >= 0)
            said.push(a.tools + (a.tools === 1 ? " tool" : " tools"));
        if (a.tokens >= 0)
            said.push((a.tokens >= 1000 ? (a.tokens / 1000).toFixed(1) + "k" : a.tokens) + " tokens");
        if (a.kind === "workflow" && a.status === "run" && a.phases > 0)
            said.push("phase " + Math.max(1, a.phase) + " of " + a.phases);
        if (a.kind === "workflow" && a.units > 0)
            said.push(a.unitsDone + " of " + a.units + " agents through");
        if (a.status === "run" && a.last !== "")
            said.push(a.last + (a.doing !== "" ? ": " + a.doing : ""));
        else if (a.status !== "run" && a.summary !== "")
            said.push(a.summary.replace(/\s+/g, " "));
        return {
            label: a.description || a.type || "agent",
            detail: word + (took >= 0 ? " " + root.clock(took) : ""),
            since: a.status === "run" ? a.started : 0,
            note: said.filter(t => t.trim() !== "").join(" · "),
            icon: a.kind === "workflow" ? "account_tree" : a.background ? "schedule" : "smart_toy",
            lit: a.status === "run",
            ref: a.ref,
            act: a.ref !== "" ? "visibility" : "",
            actTip: "Where it was set going, in the conversation"
        };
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

    Connections {
        target: Assistant
        enabled: root.shown

        // (to the one last given the keyboard, of the plate and the window)
        function onPasteText(): void {
            if (Assistant.isFront(root))
                entry.paste();
        }
        function onPointTo(key: string, row: int): void {
            if (key === root.tab)
                Qt.callLater(root.bringIn, row);
        }
        function onDictated(text: string): void {
            if (!Assistant.isFront(root))
                return;
            const gap = entry.cursorPosition > 0 && !/\s$/.test(entry.text.slice(0, entry.cursorPosition)) ? " " : "";
            entry.insert(entry.cursorPosition, gap + text);
            root.engage();
        }
        function onHandoverChanged(): void {
            root.takeOver();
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

    // the keys to the box, without a word to anyone (a plate put back out
    // as it was)
    function focusEntry(): void {
        entry.forceActiveFocus();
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

    // Makes the Txt it is put in selectable: a TextEdit that can't be typed
    // in, over it, with the same words laid out the same way and drawn in
    // no colour, so only its selection shows, on the Txt's own words. The
    // Txt stays what is seen: its ellipsis and its line limit are kept, and
    // what is cut off can't be selected. Not for a Txt elided at the left
    // or in the middle (the words would not be where the Txt has them).
    // `glass`: on the display glass.
    component Pick: TextEdit {
        id: pick

        property Text of: parent as Text
        property bool glass: false

        anchors.fill: parent
        clip: true
        textFormat: TextEdit.PlainText
        // (capitals as the Txt shows them: the same widths, and what is
        // copied is what is read)
        text: !pick.of ? "" : pick.of.font.capitalization === Font.AllUppercase ? pick.of.text.toUpperCase() : pick.of.text
        font: pick.of?.font ?? Qt.font({})
        wrapMode: pick.of?.wrapMode ?? TextEdit.NoWrap
        horizontalAlignment: pick.of?.horizontalAlignment ?? TextEdit.AlignLeft
        verticalAlignment: pick.of?.verticalAlignment ?? TextEdit.AlignTop
        renderType: pick.of?.renderType ?? TextEdit.NativeRendering
        color: "transparent"
        selectedTextColor: "transparent"
        selectionColor: Colours.alpha(pick.glass ? Colours.displayCoolant : Colours.coolant, 0.35)
        readOnly: true
        selectByMouse: true

        TapHandler {
            onTapped: root.tapped(pick)
        }
    }

    // A list shown in the conversation's place: a title, a key to put it
    // away, and rows to pick from. items: [{head, label, detail, note,
    // warn, since, icon, lit, kept, act, actTip}] (`head`: a heading, not a choice;
    // `note`: a second, smaller line under the label, amber with `warn`;
    // `since`: epoch ms, the time from then ticking after the detail;
    // `kept`: no bin on it in a `removable` list; `act`: the icon of a key
    // of its own on the row, `acted` when clicked, `actTip` its tooltip). Not `pickable`: rows
    // only to read, with no pointer over them.
    component Sheet: Item {
        id: sheetRoot

        property string title
        property var items: []
        property bool removable: false
        property bool pickable: true
        property string empty: ""
        // A row can be named when its data has `rename` (what the field
        // starts with) and a `key`: its pencil opens a field over the
        // name, Enter gives `named`, Escape leaves it, and so does the
        // message box taking the keyboard. `namingKey` is the row being
        // named, "" for none. The rows are made again whenever the list
        // changes (a tab at work changes it at every line), which would
        // make the field again in the middle of a word: so while a row is
        // named the rows on show (`shown`) are held as they were, unless
        // a row comes or goes, which puts the field away.
        property string namingKey: ""
        property var shown: []
        // on a plate of its own (the agents'): its close key says
        // `closed`, and no list in the conversation's place goes
        property bool own: false
        // how tall it would be with every row in sight
        readonly property real fullHeight: sheetView.y + (items.length > 0 ? sheetRows.height : Tokens.s(60))
        signal closed
        signal picked(int index)
        signal removed(int index)
        signal acted(int index)
        signal named(int index, string name)

        function keysOf(list: var): string {
            return list.map(i => String(i.key ?? "")).join("\n");
        }

        anchors.fill: parent
        Component.onCompleted: shown = items
        onItemsChanged: {
            if (namingKey !== "" && keysOf(items) !== keysOf(shown))
                namingKey = "";
            if (namingKey === "")
                shown = items;
        }
        onNamingKeyChanged: if (namingKey === "")
            shown = items
        onVisibleChanged: namingKey = ""

        Connections {
            target: root

            function onTypingChanged(): void {
                if (root.typing)
                    sheetRoot.namingKey = "";
            }
        }

        Txt {
            width: parent.width - shut.width - Tokens.s(8)
            height: shut.height
            elide: Text.ElideLeft
            text: sheetRoot.title
            label: true
            // (a path in it stays as it is spelt)
            font.capitalization: Font.MixedCase
            color: Colours.peach
            font.pixelSize: Tokens.font.tiny
        }
        Key {
            id: shut

            anchors.right: parent.right
            width: Tokens.s(30)
            height: Tokens.s(26)
            cut: Tokens.s(4)
            strong: true
            icon: "close"
            iconSize: 16
            onClicked: {
                if (sheetRoot.own)
                    sheetRoot.closed();
                else
                    root.sheet = "";
                root.engage();
            }
        }

        Flickable {
            id: sheetView

            y: shut.height + Tokens.s(8)
            width: parent.width
            height: parent.height - y
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: sheetRows.height

            Column {
                id: sheetRows

                width: sheetView.width - Tokens.s(8)

                Repeater {
                    model: sheetRoot.shown

                    Item {
                        id: line

                        required property var modelData
                        required property int index
                        readonly property bool head: !!modelData.head
                        readonly property string note: String(modelData.note ?? "")
                        readonly property real noteH: line.note !== "" ? noteLine.implicitHeight + Tokens.s(2) : 0
                        readonly property bool naming: sheetRoot.namingKey !== "" && modelData.rename !== undefined && modelData.key === sheetRoot.namingKey

                        width: sheetRows.width
                        height: head ? Tokens.s(30) : Math.max(Tokens.s(34), name.implicitHeight + line.noteH + Tokens.s(12))

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 1
                            anchors.bottomMargin: 1
                            visible: !line.head && (lineArea.containsMouse || !!line.modelData.lit)
                            color: Colours.alpha(Colours.peach, line.modelData.lit ? 0.16 : 0.08)
                        }
                        Rectangle {
                            visible: !!line.modelData.lit
                            width: Tokens.s(2)
                            height: parent.height - 2
                            y: 1
                            color: Colours.peach
                        }
                        Icon {
                            id: glyph

                            visible: !line.head && !!line.modelData.icon
                            x: Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: line.modelData.icon ?? ""
                            size: 14
                            color: Colours.label
                        }
                        Txt {
                            id: name

                            x: line.head ? 0 : glyph.visible ? Tokens.s(32) : Tokens.s(10)
                            width: Math.max(0, more.x - x - Tokens.s(8))
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: line.head ? Tokens.s(4) : -line.noteH / 2
                            text: line.modelData.label ?? ""
                            elide: Text.ElideRight
                            label: line.head
                            color: line.head ? Colours.engraving : line.modelData.lit ? Colours.bright : Colours.text
                            font.pixelSize: line.head ? Tokens.font.tiny : Tokens.font.small
                            // (its place kept under the field)
                            opacity: line.naming ? 0 : 1
                        }
                        // the name's field, while the row is being named
                        Loader {
                            x: name.x
                            y: name.y - Tokens.s(2)
                            z: 2
                            width: name.width
                            height: name.height + Tokens.s(4)
                            active: line.naming
                            sourceComponent: Rectangle {
                                color: Colours.display
                                border.width: 1
                                border.color: Colours.peach

                                // (a press on its edge stays in it: under
                                // it the row's own click picks the tab)
                                MouseArea {
                                    anchors.fill: parent
                                    onPressed: mouse => {
                                        nameField.forceActiveFocus();
                                        nameField.cursorPosition = mouse.x < nameField.x ? 0 : nameField.length;
                                    }
                                }
                                TextInput {
                                    id: nameField

                                    objectName: "sheetNameField"

                                    Keys.forwardTo: [nameFieldVim]

                                    VimField {
                                        id: nameFieldVim
                                    }

                                    anchors.fill: parent
                                    anchors.leftMargin: Tokens.s(4)
                                    anchors.rightMargin: Tokens.s(4)
                                    verticalAlignment: TextInput.AlignVCenter
                                    clip: true
                                    maximumLength: Assistant.labelLength
                                    color: Colours.displayText
                                    selectionColor: Colours.peach
                                    selectedTextColor: Colours.crust
                                    selectByMouse: true
                                    font.family: Tokens.font.mono
                                    font.pixelSize: Tokens.font.small
                                    Component.onCompleted: {
                                        text = line.modelData.rename ?? "";
                                        forceActiveFocus();
                                        selectAll();
                                    }
                                    // (the list is made again by a new
                                    // name, and this field with it: last)
                                    onAccepted: {
                                        const i = line.index, to = text;
                                        sheetRoot.namingKey = "";
                                        root.engage();
                                        sheetRoot.named(i, to);
                                    }
                                    Keys.onEscapePressed: {
                                        sheetRoot.namingKey = "";
                                        root.engage();
                                    }
                                }
                            }
                        }
                        // (the selecting TextEdits go over the row's own
                        // MouseArea, below: only in a list that is read,
                        // not picked from)
                        Loader {
                            parent: name
                            anchors.fill: parent
                            z: 1
                            active: !sheetRoot.pickable && !line.head
                            sourceComponent: Pick {
                                of: name
                            }
                        }
                        Loader {
                            parent: noteLine
                            anchors.fill: parent
                            z: 1
                            active: !sheetRoot.pickable && noteLine.visible
                            sourceComponent: Pick {
                                of: noteLine
                            }
                        }
                        Txt {
                            id: noteLine

                            visible: line.note !== "" && !line.head
                            x: name.x
                            y: name.y + name.height + Tokens.s(2)
                            // (to the pencil, which keeps its place while
                            // it is out of sight for the field)
                            width: Math.max(0, (line.modelData.rename !== undefined ? pencil.x : act.visible ? act.x : parent.width) - x - Tokens.s(8))
                            text: line.note
                            elide: Text.ElideRight
                            color: line.modelData.warn ? Colours.hazard : Colours.engraving
                            font.family: root.summaryFace
                            font.pixelSize: root.summaryPx
                        }
                        Txt {
                            id: more

                            x: line.modelData.rename !== undefined ? pencil.x - width - Tokens.s(6) : act.visible ? act.x - width - Tokens.s(6) : drop.visible ? drop.x - width - Tokens.s(6) : parent.width - width - Tokens.s(8)
                            anchors.verticalCenter: name.verticalCenter
                            text: (line.modelData.detail ?? "") + (line.modelData.since > 0 ? " " + root.clock(root.now - line.modelData.since) : "")
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                        MouseArea {
                            id: lineArea

                            anchors.fill: parent
                            enabled: !line.head && sheetRoot.pickable
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tick");
                                sheetRoot.picked(line.index);
                                root.engage();
                            }
                        }
                        // the row's own key (`act`), left of where its bin
                        // comes
                        Icon {
                            id: act

                            objectName: "sheetAct"
                            visible: !line.head && !!line.modelData.act
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(8) + (sheetRoot.removable ? drop.width + Tokens.s(12) : 0)
                            anchors.verticalCenter: parent.verticalCenter
                            text: line.modelData.act ?? ""
                            size: 14
                            color: actArea.containsMouse ? Colours.bright : Colours.label

                            MouseArea {
                                id: actArea

                                anchors.fill: parent
                                anchors.margins: -Tokens.s(6)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("tick");
                                    sheetRoot.acted(line.index);
                                    root.engage();
                                }
                            }
                            SetTip {
                                want: actArea.containsMouse && !!line.modelData.actTip
                                text: line.modelData.actTip ?? ""
                            }
                        }
                        // the row's pencil (`rename`), left of its own key:
                        // the name's field
                        Icon {
                            id: pencil

                            objectName: "sheetRename"
                            visible: !line.head && line.modelData.rename !== undefined && !line.naming
                            anchors.right: parent.right
                            anchors.rightMargin: act.anchors.rightMargin + (act.visible ? act.width + Tokens.s(12) : 0)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "edit"
                            size: 14
                            color: pencilArea.containsMouse ? Colours.bright : Colours.label

                            MouseArea {
                                id: pencilArea

                                anchors.fill: parent
                                anchors.margins: -Tokens.s(6)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                // (the plate's keyboard first: a locked
                                // plate may have let it go)
                                onClicked: {
                                    Sounds.play("tick");
                                    root.engage();
                                    sheetRoot.namingKey = line.modelData.key ?? "";
                                }
                            }
                            SetTip {
                                want: pencilArea.containsMouse && !!line.modelData.renameTip
                                text: line.modelData.renameTip ?? ""
                            }
                        }
                        Icon {
                            id: drop

                            visible: sheetRoot.removable && !line.head && !line.modelData.kept && (lineArea.containsMouse || dropArea.containsMouse || actArea.containsMouse || pencilArea.containsMouse)
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "delete"
                            size: 14
                            color: dropArea.containsMouse ? Colours.accent : Colours.label

                            MouseArea {
                                id: dropArea

                                anchors.fill: parent
                                anchors.margins: -Tokens.s(6)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("dismiss");
                                    sheetRoot.removed(line.index);
                                    root.engage();
                                }
                            }
                        }
                    }
                }
            }

            Coast {
                target: sheetView
            }
        }

        Txt {
            anchors.centerIn: sheetView
            visible: sheetRoot.items.length === 0 && sheetRoot.empty !== ""
            text: sheetRoot.empty
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.small
        }
    }

    // A rod with no level to show (a workflow that does not say how far it
    // has got): a few lit cells go along it a step at a time, drawn as
    // RodBar draws (no fades: each step is a frame of the window it is
    // in, about eight a second). With animation off
    // (appearance.animationSpeed 0) it stands still, dimly lit all along.
    component Sweep: Item {
        id: sweep

        property int cells: 20
        property int lit: 4
        property bool running: true
        property color colour: Colours.hazard
        property color offColour: Colours.surface0
        property real gap: 2
        property int at: 0
        readonly property bool moving: Tokens.anim.speed > 0

        Timer {
            running: sweep.running && sweep.visible && sweep.moving
            interval: Math.max(60, 120 * Tokens.anim.speed)
            repeat: true
            onTriggered: sweep.at = (sweep.at + 1) % (sweep.cells + sweep.lit)
        }
        Repeater {
            model: sweep.cells

            Rectangle {
                required property int index
                readonly property real cellSize: (sweep.width - sweep.gap * (sweep.cells - 1)) / sweep.cells
                readonly property bool on: sweep.moving && index < sweep.at && index >= sweep.at - sweep.lit

                x: index * (cellSize + sweep.gap)
                width: cellSize
                height: sweep.height
                color: on ? sweep.colour : sweep.moving ? sweep.offColour : Colours.alpha(sweep.colour, 0.3)
            }
        }
    }

    // a small lamp: steady, or blinking while something is under way
    component Pip: Rectangle {
        id: pip

        property bool blink: false

        width: Tokens.s(6)
        height: Tokens.s(6)

        SequentialAnimation on opacity {
            running: pip.blink && pip.visible
            loops: Animation.Infinite
            alwaysRunToEnd: true

            NumberAnimation {
                to: 0.25
                duration: 450
            }
            NumberAnimation {
                to: 1
                duration: 450
            }
        }
    }

    // [lock] ASSISTANT ............ 5H · 7D [past] [new] [more]
    // (in a low pane, the tabs in the name's place)
    // (the rest of the header's keys are behind the more key: headMenu)
    Item {
        id: header

        width: parent.width
        // (as tall as its keys)
        height: Tokens.s(26)

        Rectangle {
            width: Tokens.s(3)
            height: parent.height
            color: Colours.peach
        }
        // the lock: a latching key that keeps the plate out (the
        // window is a window: it stays where it is put)
        Key {
            id: lockKey

            objectName: "lockKey"
            visible: !root.windowed
            x: Tokens.s(10)
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            width: Tokens.s(26)
            height: Tokens.s(26)
            cut: Tokens.s(4)
            strong: true
            latch: true
            lit: root.locked
            icon: root.locked ? "lock" : "lock_open"
            iconSize: 15
            onClicked: {
                root.locked = !root.locked;
                root.engage();
            }

            SetTip {
                want: lockKey.hovered && !lockKey.pressed
                text: root.locked ? "Locked out: a click elsewhere only takes the keyboard away" : "Lock the plate out"
            }
        }
        Txt {
            objectName: "headTitle"
            visible: !tabs.inHead
            x: lockKey.visible ? lockKey.x + lockKey.width + Tokens.s(10) : Tokens.s(12)
            width: Math.max(0, usage.x - x - Tokens.s(8))
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
            text: "ASSISTANT"
            color: Colours.text
            font.pixelSize: Tokens.font.body
            font.letterSpacing: Tokens.font.trackingWide
        }
        // how much of the plan's five hours and week is used, each in the
        // colour of whether it will last at this pace (Assistant.pace):
        // teal, green, amber, red. One whose time to start over is past
        // is not shown: nothing is known of the new one yet.
        Row {
            id: usage

            // now, for the pace: looked at again each minute it is on
            // show, and at each word on the use
            property real at: Date.now()
            readonly property var hues: [Colours.coolant, Colours.uranium, Colours.hazard, Colours.accent]
            readonly property bool has5h: Assistant.used5h >= 0 && !(Assistant.resets5h > 0 && Assistant.resets5h * 1000 <= at)
            readonly property bool has7d: Assistant.used7d >= 0 && !(Assistant.resets7d > 0 && Assistant.resets7d * 1000 <= at)
            readonly property bool hasOwn: Assistant.usedOwn >= 0 && !(Assistant.resetsOwn > 0 && Assistant.resetsOwn * 1000 <= at)

            function hue(used: real, level: int): color {
                return level >= 0 ? hues[level] : used >= 0.9 ? Colours.accent : Colours.engraving;
            }
            function tip(used: real, resets: real, span: real, since: real, name: string): string {
                const level = Assistant.pace(used, resets, span, at, since);
                let t = `${Math.round(used * 100)}% of ${name} allowance is used.`;
                if (level < 0)
                    return t;
                t += ` It starts over in ${Time.duration(Math.max(0, resets - at / 1000))}.`;
                if (used >= 1)
                    return t;
                const end = Math.round(Assistant.paceEnd(used, resets, span, at, since) * 100);
                return t + ` At this pace it comes to ${end}% by then: ` + ["there is no way it runs out.", "it should last.", "more likely than not it runs out first.", "it will very likely run out first."][level];
            }

            anchors.right: headKeys.left
            anchors.rightMargin: Tokens.s(10)
            anchors.verticalCenter: parent.verticalCenter
            // (on show while there is a figure at all, so that the clock
            // below runs until the last of them is out of date)
            visible: Assistant.used5h >= 0 || Assistant.used7d >= 0 || Assistant.usedOwn >= 0
            spacing: Tokens.s(5)

            Timer {
                interval: 60000
                repeat: true
                triggeredOnStart: true
                running: usage.visible
                onTriggered: usage.at = Date.now()
            }
            Connections {
                target: Assistant

                function onUsedAtChanged(): void {
                    usage.at = Date.now();
                }
            }
            Txt {
                id: usage5h

                objectName: "usage5h"
                visible: usage.has5h
                text: `5H ${Math.round(Assistant.used5h * 100)}%`
                label: true
                color: usage.hue(Assistant.used5h, Assistant.pace(Assistant.used5h, Assistant.resets5h, 5 * 3600, usage.at, Assistant.since5h))
                font.pixelSize: Tokens.font.tiny

                HoverHandler {
                    id: over5h
                }
                SetTip {
                    want: over5h.hovered
                    text: usage.tip(Assistant.used5h, Assistant.resets5h, 5 * 3600, Assistant.since5h, "the five hours'")
                }
            }
            Txt {
                visible: usage5h.visible && usage7d.visible
                text: "·"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                id: usage7d

                objectName: "usage7d"
                visible: usage.has7d
                text: `7D ${Math.round(Assistant.used7d * 100)}%`
                label: true
                color: usage.hue(Assistant.used7d, Assistant.pace(Assistant.used7d, Assistant.resets7d, 7 * 86400, usage.at, Assistant.since7d))
                font.pixelSize: Tokens.font.tiny

                HoverHandler {
                    id: over7d
                }
                SetTip {
                    want: over7d.hovered
                    text: usage.tip(Assistant.used7d, Assistant.resets7d, 7 * 86400, Assistant.since7d, "the week's")
                }
            }
            Txt {
                visible: (usage5h.visible || usage7d.visible) && usageOwn.visible
                text: "·"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            // a weekly limit of a model's own, fuller than the whole
            // week's: named after the model once a request on it counted
            // toward it
            Txt {
                id: usageOwn

                // (the rig reads it here)
                readonly property string tip: usage.tip(Assistant.usedOwn, Assistant.resetsOwn, 7 * 86400, Assistant.sinceOwn, Assistant.ownName ? `${Assistant.ownName}'s own weekly` : "a separate weekly") + " The whole week's is a separate figure (7D), the one the plan's page shows."

                objectName: "usageOwn"
                visible: usage.hasOwn
                text: `${Assistant.ownName || "LIMIT"} ${Math.round(Assistant.usedOwn * 100)}%`
                label: true
                color: usage.hue(Assistant.usedOwn, Assistant.pace(Assistant.usedOwn, Assistant.resetsOwn, 7 * 86400, usage.at, Assistant.sinceOwn))
                font.pixelSize: Tokens.font.tiny

                HoverHandler {
                    id: overOwn
                }
                SetTip {
                    want: overOwn.hovered
                    text: usageOwn.tip
                }
            }
        }
        Row {
            id: headKeys

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            spacing: Tokens.s(6)

            // this tab's past conversations
            Key {
                objectName: "historyKey"
                width: Tokens.s(30)
                height: Tokens.s(26)
                cut: Tokens.s(4)
                strong: true
                icon: "history"
                iconSize: 17
                latch: true
                lit: root.sheet === "history"
                lamp: Colours.peach
                onClicked: root.toggleSheet("history")
            }
            // a new conversation on this tab (this one is kept, under
            // the history key)
            Key {
                objectName: "newKey"
                width: Tokens.s(30)
                height: Tokens.s(26)
                cut: Tokens.s(4)
                strong: true
                icon: "add_comment"
                iconSize: 16
                enabled: root.talk.log.count > 0
                onClicked: {
                    root.talk.reset();
                    root.sheet = "";
                    root.engage();
                }
            }
            // the rest of the header's keys, on a small plate under it
            // (headMenu; Ctrl+O from the box)
            Key {
                id: moreKey

                objectName: "headMoreKey"
                width: Tokens.s(26)
                height: Tokens.s(26)
                cut: Tokens.s(4)
                strong: true
                icon: "arrow_drop_down"
                iconSize: 20
                latch: true
                lit: root.headOpen
                lamp: Colours.peach
                onClicked: root.toggleHead()

                SetTip {
                    want: moreKey.hovered && !moreKey.pressed && !root.headOpen
                    text: (root.talk.tools ? "Focus mode, " : "") + (root.windowed ? "back onto the plate" : "out into a window") + " (Ctrl+O)"
                }
            }
        }
    }

    Row {
        id: tabs

        // On a narrow plate (or at a big text size) the EDITOR key
        // keeps only its glyph (1), then the tabs lose theirs (2),
        // and then the code key's name loses its CLAUDE (3: CODE 2),
        // so the tabs' names are read whole, clear of the code key's
        // caret, for as long as they can be.
        readonly property real caretRoom: Tokens.s(20)
        readonly property real nameRoom: Math.ceil(tabWide.implicitWidth) + Tokens.s(14) + caretRoom
        readonly property real benchFull: Math.ceil(benchWide.implicitWidth) + Tokens.s(40)
        readonly property real benchSmall: Tokens.s(42)
        // the two tab keys' (CLAUDE and the code tabs')
        readonly property real keyWidth: (width - spacing - (benchKey.visible ? benchKey.width + spacing : 0)) / 2
        readonly property int tight: {
            // a tab key's room to spare beside the longest name, with a
            // bench key `w` wide beside them (0: none)
            const room = w => (width - spacing - (w > 0 ? w + spacing : 0)) / 2 - nameRoom - Tokens.s(8);
            if (!root.benchOn)
                return room(0) >= Tokens.s(22) ? 0 : room(0) >= 0 ? 2 : 3;
            return room(benchFull) >= Tokens.s(22) ? 0 : room(benchSmall) >= Tokens.s(22) ? 1 : room(benchSmall) >= 0 ? 2 : 3;
        }

        // In a low pane the tabs are up in the header, in the place of
        // its name, where the longest name can still be read whole beside
        // the plan's use and the header's keys; narrower, they keep a row
        // of their own.
        readonly property real headFrom: lockKey.visible ? lockKey.x + lockKey.width + Tokens.s(8) : Tokens.s(10)
        readonly property real headRoom: (usage.visible ? usage.x : headKeys.x) - Tokens.s(10) - headFrom
        readonly property bool inHead: root.low && headRoom >= (nameRoom + Tokens.s(8)) * 2 + spacing + (root.benchOn ? benchSmall + spacing : 0)
        readonly property real tall: inHead ? Tokens.s(26) : root.low ? Tokens.s(28) : Tokens.s(38)

        x: inHead ? headFrom : 0
        // (in the header, level with its keys)
        y: inHead ? (header.height - tall) / 2 - 1 : header.height + (root.low ? Tokens.s(6) : Tokens.s(10))
        width: inHead ? headRoom : parent.width
        spacing: root.low ? Tokens.s(6) : Tokens.s(8)

        Txt {
            id: tabWide

            visible: false
            // (the longest the code key can read: a tab's number, or a
            // longer name you gave one)
            text: root.codeTabs.reduce((a, c) => c.title.length > a.length ? c.title : a, "CLAUDE CODE 5")
            label: true
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
        }
        Txt {
            id: benchWide

            visible: false
            text: "EDITOR"
            label: true
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
        }

        // its lamp runs while it works, and is orange with a reply
        // not yet read on another tab
        Key {
            readonly property var its: Assistant.chat

            objectName: "chatKey"
            width: tabs.keyWidth
            height: tabs.tall
            cut: root.low ? Tokens.s(4) : Tokens.s(6)
            strong: true
            text: "CLAUDE"
            icon: tabs.tight > 1 ? "" : "forum"
            iconSize: 16
            fontSize: Tokens.font.small
            latch: true
            led: true
            lit: root.tab === "chat"
            ledLit: its.ask !== null || its.busy || its.unseen
            lamp: its.ask !== null ? Colours.accent : its.busy ? Colours.hazard : Colours.peach
            onClicked: {
                root.tab = "chat";
                view.stick = true;
                root.engage();
            }
        }
        // The Claude Code tabs: named for the one on show here (or last
        // on show), its lamp for all of them. On a code tab it opens the
        // list of them (the caret); from chat it goes to that one. The
        // caret lights for the code tabs it does not name: red for one
        // asking leave, orange for a reply unread, amber for one at
        // work, so one wanting you shows while you are on another.
        Key {
            id: codeKey

            objectName: "codeKey"
            readonly property var its: Assistant.channel(root.codeTab)
            readonly property var all: Assistant.channels.filter(c => c.tools && c.opened)
            readonly property var others: all.filter(c => c.key !== root.codeTab)
            // what the others are at: "ask" | "unseen" | "busy" | ""
            readonly property string othersWant: others.some(c => c.ask !== null) ? "ask" : others.some(c => c.unseen) ? "unseen" : others.some(c => c.busy) ? "busy" : ""

            width: tabs.keyWidth
            height: tabs.tall
            cut: root.low ? Tokens.s(4) : Tokens.s(6)
            strong: true
            // (only a tab's own name is shortened: one of yours is as
            // you wrote it)
            text: tabs.tight > 2 && its.label === "" ? its.title.replace("CLAUDE ", "") : its.title
            rightRoom: tabs.caretRoom
            icon: tabs.tight > 1 ? "" : "terminal"
            iconSize: 16
            fontSize: Tokens.font.small
            latch: true
            led: true
            lit: root.talk.tools
            ledLit: codeKey.all.some(c => c.ask !== null || c.busy || c.unseen)
            lamp: codeKey.all.some(c => c.ask !== null) ? Colours.accent : codeKey.all.some(c => c.busy) ? Colours.hazard : Colours.peach
            onClicked: {
                if (root.talk.tools) {
                    root.toggleSheet("tabs");
                    return;
                }
                root.tab = root.codeTab;
                view.stick = true;
                root.engage();
            }

            Icon {
                objectName: "codeCaret"
                anchors.right: parent.right
                anchors.rightMargin: Tokens.s(4)
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: Tokens.s(1)
                text: root.sheet === "tabs" ? "arrow_drop_up" : "arrow_drop_down"
                size: 16
                fill: codeKey.othersWant !== "" ? 1 : 0
                color: codeKey.othersWant === "ask" ? Colours.accent : codeKey.othersWant === "unseen" ? Colours.peach : codeKey.othersWant === "busy" ? Colours.hazard : Colours.text
            }
        }
        // the text editor out from under the plate's free edge
        // (the bench), and back: beside the tabs, so it is there
        // on either; lit while the bench is out
        Key {
            id: benchKey

            objectName: "benchKey"
            visible: root.benchOn
            width: tabs.tight > 0 ? tabs.benchSmall : Math.max(implicitWidth, tabs.benchFull)
            height: tabs.tall
            cut: root.low ? Tokens.s(4) : Tokens.s(6)
            strong: true
            text: tabs.tight > 0 ? "" : "EDITOR"
            icon: "edit_note"
            iconSize: 18
            fontSize: Tokens.font.small
            latch: true
            led: true
            lit: root.benchOut
            lamp: Colours.coolant
            onClicked: root.benchToggled()

            SetTip {
                want: benchKey.hovered && !benchKey.pressed
                text: Procedures.apart ? "PROCEDURES, the text editor, in its window" : root.place === "window" ? (root.benchOut ? "Put the editor away" : "PROCEDURES, the text editor, beside the conversation") : root.benchOut ? "Put the editor back under this plate" : "PROCEDURES, the text editor, out beside this plate"
            }
        }
    }

    // what has been said
    Item {
        id: listBox

        // the column held while the window is resized, and the words as
        // they were fading into them laid out again
        ReflowHold {
            id: talkHold

            objectName: "talkHold"
            z: 1
            x: view.x
            y: view.y
            width: view.width
            height: view.height
            host: root.host
            target: view
            ground: Colours.base
            liveWidth: view.width
        }

        y: tabs.y + tabs.height + (root.low ? Tokens.s(8) : Tokens.s(12))
        width: parent.width
        height: Math.max(0, foot.y - y - (root.low ? Tokens.s(6) : Tokens.s(10)))

        ListView {
            id: view

            // at the end, and kept there as the reply grows
            property bool stick: true
            property bool moving_: false
            // where it was read as the pane hid: the row at the top of the
            // view and how far down into it (-1: at the end)
            property int kept: -1
            property real keptInto: 0
            // where it is read, while there are rows to read: the rows go
            // as the pane hides and the view falls to the top with them,
            // in no set order with the pane's own word that it hid
            property int last: 0
            property real lastInto: 0
            // the rows just changed (another tab, the pane shown): the view
            // puts itself at their start as it takes them, after its count
            // has said so, so nothing is judged until it has, and only then
            // does it go to the end or back where it was read
            property bool settling: false

            // The conversation reads as a column of text: room either side
            // of it (assistant.margin), and no wider than a measure
            // (assistant.measure) however wide the plate or the window is,
            // in the middle of what there is.
            readonly property real gutter: Tokens.s(Math.max(0, Config.assistant.margin))
            // (the far side keeps clear of the mark that says how far down
            // the conversation the view is, whatever the margin)
            readonly property real far: Math.max(gutter, Tokens.s(8))
            // (the width the column is laid out in: the view's, held
            // while the window is resized)
            readonly property real room: talkHold.laidWidth - gutter - far
            readonly property real most: Config.assistant.measure > 0 ? Tokens.s(Config.assistant.measure) : talkHold.laidWidth
            readonly property real columnWidth: Math.max(Tokens.s(120), Math.min(room, most))
            readonly property real columnX: gutter + Math.round((room - columnWidth) / 2)
            // device pixels to a logical one (1.6 at a scale of 1.6)
            readonly property real dpr: QsWindow.window?.devicePixelRatio ?? 1

            // the row at the top of the view, and how far down into it
            function place(): var {
                const i = indexAt(1, contentY + 0.5);
                const it = i >= 0 ? itemAtIndex(i) : null;
                return it ? [i, contentY - it.y] : [Math.max(0, count - 1), 0];
            }

            // Put the view where it was read as the pane hid. Called as
            // the pane shows, and again when its rows are there: which
            // comes first is not set, and there is nowhere to go back to
            // until they are.
            function back(): void {
                if (kept < 0 || root.talk.log.count === 0) {
                    kept = -1;
                    stick = true;
                    return;
                }
                // (not at the end: it must not follow the rows down as
                // they are made)
                stick = false;
                if (!root.shown || count === 0 || settling)
                    return;
                const i = Math.min(kept, count - 1);
                const into = keptInto;
                kept = -1;
                // (laid out now, so the view is where it was before the
                // first frame)
                moving_ = true;
                positionViewAtIndex(i, ListView.Beginning);
                contentY = Math.min(contentY + into, originY + Math.max(0, contentHeight - height));
                moving_ = false;
                last = i;
                lastInto = into;
            }

            function toEnd(): void {
                // (laying out the end changes the height that called it)
                if (moving_)
                    return;
                moving_ = true;
                positionViewAtEnd();
                moving_ = false;
            }

            // Whether the view is at the end, judged against the whole
            // box and not the view: the view gives up the end key's lane
            // while the key shows, and judged against itself, a view a
            // lane short stays short of its end, so the key and its lane
            // would keep each other open.
            function atEnd(): bool {
                return contentY - originY >= contentHeight - listBox.height - Tokens.s(8);
            }

            // (with no rows there is nothing read: the place and the hold
            // on the end are those of the rows that were)
            function judge(): void {
                if (moving_ || settling || !root.shown || count === 0 || kept >= 0)
                    return;
                stick = atEnd();
                const at = place();
                last = at[0];
                lastInto = at[1];
            }

            objectName: "talkView"
            // The view coasts by fractions of a pixel (Coast), and text
            // drawn natively is set to whole device pixels: moved by a
            // fraction it shimmers against the rest of the plate as it
            // goes. The view takes the fraction back by where it stands in
            // its box (the plate's own place in its window counted: it can
            // be off the grid too), so the words are always on the pixel
            // grid wherever it is. Read again at each step of a scroll.
            y: {
                const top = listBox.mapToItem(null, 0, 0).y - contentY;
                return Math.round(top * dpr) / dpr - top;
            }
            width: parent.width
            // (the key back to the end has a lane of its own under the
            // words while it shows: over them, it would sit on a copy key)
            height: parent.height - (endKey.visible ? endKey.height + Tokens.s(6) : 0)
            visible: root.sheet === ""
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            // Only the rows in sight (and a little either side) are made,
            // and a row scrolled away is given to the next one that comes
            // in: a conversation of 300 rows makes a dozen or so, and a
            // change of the plate's width lays out those again, not all.
            reuseItems: true
            currentIndex: -1
            keyNavigationEnabled: false
            highlightFollowsCurrentItem: false
            // (a journal being caught up with brings its rows all at once:
            // they are made once it is, not laid out again at each)
            // A pane not shown (each screen's shut plate, the window
            // closed) makes no rows: they would be made and laid out again
            // at every flush of a reply no one sees. They are made as it
            // shows, at the end.
            readonly property var rows: root.talk.replaying || !root.shown ? null : root.talk.log
            // (the model is given here and not bound, so the view knows it
            // is settling before it takes them: it says its new count
            // before it says it has a new model)
            function take(): void {
                if (model === rows)
                    return;
                settling = true;
                // (rows held for reuse are let go first: one made for a row
                // of another conversation, given a row of the same number
                // in this one, kept the words of the row it was made for)
                reuseItems = false;
                Assistant.timed("putting a conversation up", () => model = rows);
                reuseItems = true;
                // (a new model makes its first row current, and the current
                // row is kept made wherever the view is)
                currentIndex = -1;
                Qt.callLater(settled);
            }
            onRowsChanged: take()
            function settled(): void {
                settling = false;
                // (its rows are made and laid out here, at the place it is
                // to be at)
                Assistant.timed("putting a conversation up", () => {
                    if (kept >= 0)
                        back();
                    else if (stick)
                        toEnd();
                });
            }
            onCountChanged: {
                if (settling)
                    return;
                if (kept >= 0)
                    back();
                else if (stick)
                    toEnd();
            }
            onContentYChanged: judge()
            // (judged again as what is read grows or shrinks under a view
            // that stays: a row folded back can bring the end to it.) The
            // end is followed once the change is over, not in it: the
            // height the view gives the rows it has not made is a guess
            // that changes as it moves, and a move away from the end
            // changes it before the move itself is told.
            onContentHeightChanged: {
                if (!stick)
                    judge();
                else
                    Qt.callLater(follow);
            }
            function follow(): void {
                if (stick)
                    toEnd();
            }
            onHeightChanged: if (stick)
                toEnd()
            // (the rows' parent goes by the name the column of rows had,
            // which the rig finds them by)
            Component.onCompleted: {
                contentItem.objectName = "talkColumn";
                take();
            }

            delegate: Item {
                id: row

                required property int index
                required property string role
                required property string body
                required property string tag
                required property string outcome
                required property real at
                required property string ref
                required property string why
                required property string pics
                // the pictures it was sent with: [{path, name}]
                readonly property var shots: {
                    if (role !== "you" || pics === "")
                        return [];
                    try {
                        const p = JSON.parse(pics);
                        return Array.isArray(p) ? p.filter(s => typeof s?.path === "string" && s.path.startsWith("/")) : [];
                    } catch (err) {
                        return [];
                    }
                }
                readonly property bool writing: root.talk.busy && root.talk.live === index
                // (which call it is, for wholeRows: its index moves when
                // old rows are let go of, and is another row's in the next
                // conversation)
                readonly property string callKey: root.talk.key + ":" + (ref !== "" ? ref : String(at))
                // focus mode: the first row of this row's stretch
                // of tool calls (-1: shown as it always is), and
                // whether this row draws the stretch's summary
                readonly property int stretch: root.focusing && role === "tool" ? (root.stretches.of[index] ?? -1) : -1
                readonly property bool heads: stretch >= 0 && stretch === index
                readonly property bool opened: stretch >= 0 && root.opened[root.stretchKey(stretch)] === true
                // a failed or refused call, and Claude's
                // questions, show in a folded stretch too
                readonly property bool loose: outcome === "err" || outcome === "denied" || tag === "AskUserQuestion" || tag === "ExitPlanMode"
                readonly property bool single: role === "tool" && (stretch < 0 || opened || loose)
                // (a call folded into the summary takes no room: a
                // row not visible is no height)
                readonly property real foldRoom: heads ? fold.height + (single ? Tokens.s(8) : 0) : 0

                // (said in so many words: `visible` is false too while
                // the view is still making the row, not yet in it, and a
                // row of no height then would have it make every row)
                readonly property bool shows: role !== "tool" || heads || single

                // (held by the view for another row: it keeps its place and
                // its old row's words until then, and is no row on show)
                property bool pooled: false

                visible: shows && !pooled
                width: view.columnWidth
                // (the room under it is its own: a row folded away takes
                // none, where a ListView's spacing would still be there)
                height: shows ? rowBody.height + Tokens.s(12) : 0

                // Given to another row as it scrolls out of sight (the
                // view reuses its rows): a selection in it, and what
                // its keys were showing, go with the row it was
                ListView.onPooled: {
                    pooled = true;
                    copied.stop();
                    if (root.chosenRow === index) {
                        root.chosenEdit = null;
                        root.chosenRow = -1;
                        root.choosing = false;
                    }
                }
                ListView.onReused: pooled = false

                // (the view sets its rows' x itself: the row's words are
                // moved over to the column inside it)
                Item {
                    id: rowBody

                    objectName: "talkRow"
                    x: view.columnX
                    width: parent.width
                    height: row.role === "tool" ? row.foldRoom + (row.single ? toolRow.height : 0) : row.role === "note" ? noteRow.height : row.role === "claude" ? reply.y + reply.height : said.y + said.height

                    // what you said stands out a little from the replies:
                    // a faint wash of its own colour behind it
                    Rectangle {
                        objectName: "youTint"
                        visible: row.role === "you"
                        anchors.fill: parent
                        anchors.topMargin: -Tokens.s(3)
                        anchors.bottomMargin: -Tokens.s(3)
                        color: Colours.alpha(Colours.coolant, 0.08)
                    }
                    // ---- you, and Claude ----
                    Rectangle {
                        visible: row.role === "you" || row.role === "claude"
                        width: Tokens.s(2)
                        height: parent.height
                        color: row.role === "you" ? Colours.coolant : Colours.peach
                        opacity: 0.8
                    }
                    Txt {
                        id: who

                        objectName: "who"
                        visible: row.role === "you" || row.role === "claude"
                        x: Tokens.s(10)
                        // (an update: the word on how a turn is
                        // going that the CLI marks as one)
                        text: row.role === "you" ? "YOU" : row.tag === "update" ? "CLAUDE · UPDATE" : "CLAUDE"
                        label: true
                        color: row.role === "you" ? Colours.coolant : Colours.peach
                        font.pixelSize: Tokens.font.tiny
                    }
                    // when it was said (none for a conversation kept
                    // from before messages were timed)
                    Txt {
                        visible: who.visible && row.at > 0
                        anchors.left: who.right
                        anchors.leftMargin: Tokens.s(8)
                        anchors.baseline: who.baseline
                        text: row.at > 0 ? root.saidAt(row.at) : ""
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny

                        Pick {}
                    }
                    // passes the reply (or what is selected in it) on
                    // to another code tab
                    Icon {
                        objectName: "passKey"
                        visible: row.role === "claude" && !row.writing && rowHover.hovered
                        anchors.right: copyKey.left
                        anchors.rightMargin: Tokens.s(14)
                        anchors.verticalCenter: who.verticalCenter
                        text: "forward"
                        size: 16
                        color: passArea.containsMouse ? Colours.bright : Colours.text

                        MouseArea {
                            id: passArea

                            anchors.fill: parent
                            anchors.margins: -Tokens.s(7)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tick");
                                root.passReply(row.index);
                            }
                        }
                        SetTip {
                            want: passArea.containsMouse && !passArea.pressed
                            text: "Pass on to another Claude Code tab: the reply, or what is selected in it"
                        }
                    }
                    // copies the reply (or what you asked)
                    Icon {
                        id: copyKey

                        objectName: "copyKey"
                        visible: who.visible && !row.writing && (rowHover.hovered || copied.running)
                        anchors.right: parent.right
                        anchors.verticalCenter: who.verticalCenter
                        text: copied.running ? "check" : "content_copy"
                        size: 16
                        color: copyArea.containsMouse ? Colours.bright : Colours.text

                        MouseArea {
                            id: copyArea

                            anchors.fill: parent
                            anchors.margins: -Tokens.s(7)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("copy");
                                Quickshell.execDetached(["wl-copy", "--", row.body]);
                                copied.restart();
                                root.engage();
                            }
                        }
                        Timer {
                            id: copied

                            interval: 1200
                        }
                    }
                    // The pictures a message was sent with, over its
                    // words: a row of thumbnails in cut-corner frames,
                    // each opened larger over the pane by a click
                    // (root.lightbox). Read from the file at its path
                    // (a picture pasted in is kept in the cache for
                    // it): one that has gone since is a GONE tile.
                    Flow {
                        id: shotRow

                        objectName: "shotRow"
                        visible: row.shots.length > 0
                        x: Tokens.s(10)
                        y: who.height + Tokens.s(6)
                        width: parent.width - x
                        height: visible ? implicitHeight : 0
                        spacing: Tokens.s(6)

                        Repeater {
                            model: row.shots

                            Item {
                                id: shot

                                required property var modelData
                                // (read by checks/check_assistant_shots.py)
                                readonly property int status: thumb.status
                                readonly property bool gone: thumb.status === Image.Error || thumb.status === Image.Null
                                readonly property bool hot: shotArea.containsMouse && !gone

                                objectName: "shotTile"
                                width: Tokens.s(104)
                                height: Tokens.s(72)

                                // (inset past the cut, so the picture's own
                                // square corners stay inside the frame)
                                Image {
                                    id: thumb

                                    objectName: "shotThumb"
                                    anchors.fill: parent
                                    anchors.margins: Tokens.s(5)
                                    visible: status === Image.Ready
                                    source: root.fileUrl(shot.modelData.path)
                                    sourceSize.width: Tokens.s(208)
                                    sourceSize.height: Tokens.s(144)
                                    asynchronous: true
                                    cache: false
                                    fillMode: Image.PreserveAspectCrop
                                    smooth: true
                                }
                                // (scan lines over the picture: a feed on
                                // a monitor of the board)
                                Column {
                                    anchors.fill: thumb
                                    visible: thumb.visible
                                    clip: true

                                    Repeater {
                                        model: Math.ceil(thumb.height / Tokens.s(3))

                                        Item {
                                            width: thumb.width
                                            height: Tokens.s(3)

                                            Rectangle {
                                                width: parent.width
                                                height: 1
                                                color: Colours.alpha(Colours.base, 0.18)
                                            }
                                        }
                                    }
                                }
                                // gone (or not a picture after all)
                                Column {
                                    visible: shot.gone
                                    anchors.centerIn: parent
                                    spacing: Tokens.s(2)

                                    Icon {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: "hide_image"
                                        size: 16
                                        color: Colours.engraving
                                    }
                                    Txt {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: "GONE"
                                        label: true
                                        color: Colours.engraving
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                }
                                CutBox {
                                    anchors.fill: parent
                                    tl: Tokens.s(8)
                                    br: Tokens.s(8)
                                    tr: 0
                                    bl: 0
                                    color: shot.gone ? Colours.alpha(Colours.engraving, 0.08) : "transparent"
                                    borderColor: shot.gone ? Colours.edgeStrong : shot.hot ? Colours.coolant : Colours.alpha(Colours.coolant, 0.55)
                                    borderWidth: shot.hot ? 2 : 1
                                }
                                MouseArea {
                                    id: shotArea

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: shot.gone ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: {
                                        if (shot.gone)
                                            return;
                                        Sounds.play("tick");
                                        root.openShot(shot.modelData);
                                    }
                                }
                                SetTip {
                                    want: shotArea.containsMouse
                                    text: shot.gone ? shot.modelData.name + ": the file has gone" : shot.modelData.name
                                }
                            }
                        }
                    }
                    // your own words, as typed (a TextEdit that can't be
                    // typed in, here and for Claude's below: the
                    // mouse selects in it and Ctrl+C copies)
                    TextEdit {
                        id: said

                        visible: row.role === "you"
                        x: Tokens.s(10)
                        y: who.height + Tokens.s(4) + (shotRow.visible ? shotRow.height + Tokens.s(8) : 0)
                        width: parent.width - x
                        textFormat: TextEdit.PlainText
                        text: row.role === "you" ? row.body : ""
                        wrapMode: TextEdit.Wrap
                        color: Zoom.ink(said, Colours.bright)
                        font.family: root.messageFace
                        font.pixelSize: root.messagePx
                        font.weight: Font.Medium
                        renderType: Zoom.renderType(said)
                        readOnly: true
                        selectByMouse: true
                        selectionColor: Colours.alpha(Colours.coolant, 0.35)
                        selectedTextColor: Colours.bright

                        TapHandler {
                            onTapped: root.tapped(parent)
                        }
                    }
                    // Claude's, a paragraph or a block of code at a time
                    Markdown {
                        id: reply

                        visible: row.role === "claude"
                        x: Tokens.s(10)
                        y: who.height + Tokens.s(4)
                        width: parent.width - x
                        text: row.role === "claude" ? row.body + (row.writing ? " ▍" : "") : ""
                        face: root.messageFace
                        px: root.messagePx
                        codeFace: root.codeFace
                        codePx: root.codePx
                        paths: Config.assistant.fileLinks
                        // (paths relative to a code tab's folder; the CLAUDE
                        // tab has none of its own)
                        folder: root.talk.tools ? root.talk.directory : ""
                        onTapped: words => root.tapped(words)
                        onChosen: words => root.chose(words, row.index)
                        onCopied: root.engage()
                    }

                    // ---- a stretch of tool calls, in focus mode ----
                    // One row for the stretch: a lamp, how many calls,
                    // what they did in a line, and the key that opens
                    // it to the calls themselves. A click anywhere on
                    // it opens or folds it.
                    Item {
                        id: fold

                        readonly property int last: row.heads ? (root.stretches.last[row.index] ?? row.index) : row.index
                        readonly property bool live: root.talk.busy && last === root.talk.log.count - 1

                        objectName: "toolFold"
                        visible: row.heads
                        width: parent.width
                        height: visible ? Math.max(foldSaid.implicitHeight, Tokens.s(18)) + Tokens.s(8) : 0

                        Rectangle {
                            anchors.fill: parent
                            color: Colours.alpha(Colours.uranium, foldArea.containsMouse ? 0.1 : 0.05)
                        }
                        Rectangle {
                            width: Tokens.s(2)
                            height: parent.height
                            color: Colours.uranium
                            opacity: 0.7
                        }
                        Pip {
                            id: foldPip

                            x: Tokens.s(10)
                            anchors.verticalCenter: foldCount.verticalCenter
                            blink: fold.live
                            color: fold.live ? Colours.hazard : Colours.uranium
                        }
                        Txt {
                            id: foldCount

                            anchors.left: foldPip.right
                            anchors.leftMargin: Tokens.s(8)
                            anchors.baseline: foldSaid.baseline
                            text: "TOOLS ×" + (fold.last - row.index + 1)
                            label: true
                            color: Colours.label
                            font.family: root.commandFace
                            font.pixelSize: Tokens.font.tiny
                        }
                        Txt {
                            id: foldSaid

                            objectName: "toolFoldSaid"
                            anchors.left: foldCount.right
                            anchors.leftMargin: Tokens.s(8)
                            anchors.right: foldKey.left
                            anchors.rightMargin: Tokens.s(8)
                            y: Tokens.s(4)
                            text: row.heads ? (root.stretches.said[row.index] ?? "") : ""
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            color: Colours.engraving
                            font.family: root.summaryFace
                            font.pixelSize: root.summaryPx
                        }
                        Icon {
                            id: foldKey

                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(4)
                            anchors.verticalCenter: foldCount.verticalCenter
                            text: row.opened ? "unfold_less" : "unfold_more"
                            size: 16
                            color: foldArea.containsMouse ? Colours.bright : Colours.text
                        }
                        MouseArea {
                            id: foldArea

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tab");
                                // (the view stays where it is as the
                                // stretch opens, as a tool row's own
                                // key leaves it)
                                view.stick = false;
                                root.toggleStretch(row.stretch);
                                view.forceLayout();
                                view.returnToBounds();
                                view.stick = view.atEnd();
                            }
                        }
                    }

                    // ---- a tool at work ----
                    // A tool's row: its lamp and name, then what the
                    // call is for where Claude says so with it (a Bash
                    // command's description), at the size of the
                    // conversation, and the command itself under that
                    // in the smaller print of commands; with nothing
                    // said of what it is for, the command beside the
                    // name as it always was. Two lines of the command
                    // at the most, until the key at the row's end
                    // lays the whole of it out (`whole`).
                    Column {
                        id: toolRow

                        objectName: "toolRow"
                        readonly property bool whole: root.wholeRows[row.callKey] === true
                        readonly property bool said: row.why !== ""
                        // the command goes under the name, the
                        // row's whole width, when something is said
                        // beside the name, when it is laid out whole,
                        // and when the name (an MCP tool's is long)
                        // leaves it less than half the row
                        readonly property bool under: toolRow.said || toolRow.whole || toolName.x + toolName.width > toolRow.width / 2
                        readonly property bool cut: (toolWhy.visible && toolWhy.truncated) || (toolBeside.visible && toolBeside.truncated) || (toolUnder.visible && toolUnder.truncated)
                        // (room for the key, while there is one)
                        readonly property real keyRoom: toolMore.visible ? toolMore.width + Tokens.s(10) : 0

                        visible: row.single
                        x: Tokens.s(10)
                        y: row.foldRoom
                        width: parent.width - x
                        spacing: Tokens.s(2)

                        Row {
                            id: toolHead

                            width: parent.width - toolRow.keyRoom
                            spacing: Tokens.s(8)

                            Pip {
                                anchors.verticalCenter: toolName.verticalCenter
                                blink: row.outcome === "run"
                                color: row.outcome === "ok" ? Colours.uranium : row.outcome === "run" ? Colours.hazard : row.outcome === "denied" ? Colours.engraving : Colours.accent
                            }
                            Txt {
                                id: toolName

                                anchors.baseline: toolRow.said ? toolWhy.baseline : undefined
                                text: row.tag + (row.outcome === "denied" ? " · REFUSED" : row.outcome === "err" ? " · FAILED" : "")
                                label: true
                                color: Colours.label
                                font.family: root.commandFace
                                font.pixelSize: Tokens.font.tiny

                                Pick {}
                            }
                            Txt {
                                id: toolWhy

                                objectName: "toolWhy"
                                visible: toolRow.said
                                width: Math.max(0, toolHead.width - x)
                                text: row.why
                                elide: Text.ElideRight
                                maximumLineCount: toolRow.whole ? 1000 : 2
                                wrapMode: Text.Wrap
                                color: Colours.label
                                font.family: root.messageFace
                                font.pixelSize: root.messagePx

                                Pick {}
                            }
                            Txt {
                                id: toolBeside

                                objectName: "toolBeside"
                                visible: !toolRow.under
                                width: Math.max(0, toolHead.width - x)
                                // (each branch's words only on its
                                // own kind of row: one not shown still
                                // lays out what it is given, and a
                                // reply's body changes at every flush)
                                text: row.role === "tool" ? row.body.replace(/\s+/g, " ") : ""
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                wrapMode: Text.WrapAnywhere
                                verticalAlignment: Text.AlignTop
                                color: Colours.engraving
                                font.family: root.commandFace
                                font.pixelSize: root.commandPx

                                Pick {}
                            }
                        }
                        Txt {
                            id: toolUnder

                            objectName: "toolUnder"
                            visible: toolRow.under && row.body !== ""
                            x: toolName.x
                            width: Math.max(0, toolRow.width - x - toolRow.keyRoom)
                            text: row.role !== "tool" ? "" : toolRow.whole ? row.body : row.body.replace(/\s+/g, " ")
                            elide: Text.ElideRight
                            maximumLineCount: toolRow.whole ? 100000 : 2
                            wrapMode: Text.WrapAnywhere
                            color: Colours.engraving
                            font.family: root.commandFace
                            font.pixelSize: root.commandPx

                            Pick {}
                        }
                    }
                    // the whole of a tool's command, and back to its
                    // first two lines: there only while there is more
                    // of it than the row shows
                    Icon {
                        id: toolMore

                        objectName: "toolMore"
                        visible: row.single && (toolRow.whole || toolRow.cut)
                        anchors.right: parent.right
                        y: row.foldRoom + Tokens.s(1)
                        text: toolRow.whole ? "unfold_less" : "unfold_more"
                        size: 16
                        color: toolMoreArea.containsMouse ? Colours.bright : Colours.text

                        MouseArea {
                            id: toolMoreArea

                            anchors.fill: parent
                            anchors.margins: -Tokens.s(7)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tab");
                                // (the view stays where it is as the
                                // row grows: it is not a reply coming
                                // in, to be followed to its end)
                                view.stick = false;
                                root.toggleWhole(row.callKey);
                                // (laid out now and not at the next
                                // frame: what follows reads the
                                // conversation's new height)
                                toolHead.forceLayout();
                                toolRow.forceLayout();
                                view.forceLayout();
                                view.returnToBounds();
                                view.stick = view.atEnd();
                            }
                        }
                    }

                    // ---- a word from the panel ----
                    Txt {
                        id: noteRow

                        visible: row.role === "note"
                        x: Tokens.s(10)
                        width: parent.width - x
                        text: row.role === "note" ? row.body : ""
                        label: true
                        wrapMode: Text.Wrap
                        maximumLineCount: 4
                        elide: Text.ElideRight
                        color: Colours.engraving
                        font.family: root.summaryFace
                        font.pixelSize: root.summaryPx

                        Pick {}
                    }

                    HoverHandler {
                        id: rowHover
                    }
                }
            }

            // The end of the conversation: a lit rule under the last
            // message with a tag on it, END once the last reply is in
            // and LIVE while one is coming, so that a scroll down
            // shows plainly there is no more. Drawn once: nothing on
            // it moves. (It has no `role`: what walks the rows passes
            // over it.)
            footer: Item {
                id: talkEnd

                readonly property color hue: root.talk.busy ? Colours.hazard : Colours.peach

                objectName: "talkEnd"
                visible: view.count > 0
                x: view.columnX
                width: view.columnWidth
                height: endTag.y + endTag.height + Tokens.s(6)

                // Under the last reply, once it is in: a little room, then
                // a row of small keys for it. COPY copies Claude's
                // messages since your last one, not its UPDATE rows
                // (lastReply); RETRY sends that message again. (No thumbs: the CLI has no way to rate a
                // reply from here.)
                Row {
                    id: replyActs

                    objectName: "replyActs"
                    visible: root.lastTurn !== null
                    x: Tokens.s(10)
                    y: Tokens.s(12)
                    spacing: Tokens.s(6)

                    Key {
                        id: replyCopy

                        objectName: "replyCopyKey"
                        height: Tokens.s(26)
                        cut: Tokens.s(4)
                        strong: true
                        icon: replyCopied.running ? "check" : "content_copy"
                        iconSize: 14
                        text: replyCopied.running ? "COPIED" : "COPY"
                        fontSize: Tokens.font.tiny
                        onClicked: {
                            const said = root.lastReply();
                            if (said === "")
                                return;
                            Sounds.play("copy");
                            Quickshell.execDetached(["wl-copy", "--", said]);
                            replyCopied.restart();
                            root.engage();
                        }

                        Timer {
                            id: replyCopied

                            interval: 1200
                        }
                        SetTip {
                            want: replyCopy.hovered && !replyCopy.pressed
                            text: "Copy the reply: all Claude said to your last message"
                        }
                    }
                    Key {
                        id: replyRetry

                        objectName: "replyRetryKey"
                        visible: (root.lastTurn?.you ?? -1) >= 0
                        enabled: root.ready && root.talk.reading.length === 0
                        height: Tokens.s(26)
                        cut: Tokens.s(4)
                        strong: true
                        icon: "refresh"
                        iconSize: 14
                        text: "RETRY"
                        fontSize: Tokens.font.tiny
                        onClicked: {
                            if (root.retry())
                                Sounds.play("tick");
                            else
                                Sounds.play("lockout");
                        }

                        SetTip {
                            want: replyRetry.hovered && !replyRetry.pressed
                            text: "Ask again: your last message sent once more, for another reply (what was attached to it is not)"
                        }
                    }
                }

                // the rule either side of the tag, lit toward it
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: endTag.left
                    anchors.rightMargin: Tokens.s(8)
                    anchors.verticalCenter: endTag.verticalCenter
                    height: 1
                    gradient: Gradient {
                        orientation: Gradient.Horizontal

                        GradientStop {
                            position: 0
                            color: Colours.alpha(talkEnd.hue, 0.08)
                        }
                        GradientStop {
                            position: 1
                            color: Colours.alpha(talkEnd.hue, 0.7)
                        }
                    }
                }
                Rectangle {
                    anchors.left: endTag.right
                    anchors.leftMargin: Tokens.s(8)
                    anchors.right: parent.right
                    anchors.verticalCenter: endTag.verticalCenter
                    height: 1
                    gradient: Gradient {
                        orientation: Gradient.Horizontal

                        GradientStop {
                            position: 0
                            color: Colours.alpha(talkEnd.hue, 0.7)
                        }
                        GradientStop {
                            position: 1
                            color: Colours.alpha(talkEnd.hue, 0.08)
                        }
                    }
                }
                CutBox {
                    id: endTag

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: replyActs.visible ? replyActs.y + replyActs.height + Tokens.s(10) : Tokens.s(4)
                    width: endWord.implicitWidth + Tokens.s(18)
                    height: endWord.implicitHeight + Tokens.s(6)
                    tl: Tokens.s(4)
                    br: Tokens.s(4)
                    color: Colours.alpha(talkEnd.hue, 0.1)
                    borderColor: Colours.alpha(talkEnd.hue, 0.6)

                    Txt {
                        id: endWord

                        objectName: "talkEndTag"
                        anchors.centerIn: parent
                        text: root.talk.busy ? "LIVE" : "END"
                        label: true
                        color: talkEnd.hue
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                }
            }

            Coast {
                id: talkCoast

                target: view
            }
        }

        // how far down the conversation you are
        Rectangle {
            visible: root.sheet === "" && view.contentHeight > view.height
            x: parent.width - 2
            y: view.visibleArea.yPosition * parent.height
            width: 2
            height: Math.max(Tokens.s(12), view.visibleArea.heightRatio * parent.height)
            color: Colours.alpha(Colours.peach, 0.6)
        }
        // Scrolled up away from the end: a key back down to it, with the
        // end's word on it (LIVE, its lamp lit, while a reply comes in
        // below). Gone again at the end, where the end mark says it. It
        // sits in the middle of a lane of its own under the conversation,
        // just over the box, and the view gives that lane up while it
        // shows, so that it covers nothing (a copy key at the foot of the
        // view least of all). (Whether it shows is judged against the whole
        // box, not the view it shortens.)
        Key {
            id: endKey

            objectName: "endKey"
            visible: root.sheet === "" && view.count > 0 && !view.stick && view.contentHeight > listBox.height
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            height: root.low ? Tokens.s(26) : Tokens.s(32)
            cut: Tokens.s(4)
            strong: true
            icon: "keyboard_double_arrow_down"
            iconSize: 16
            text: root.talk.busy ? "LIVE" : "END"
            fontSize: Tokens.font.tiny
            led: true
            ledLit: root.talk.busy
            lamp: Colours.hazard
            onClicked: {
                // (a coast or a flick still going would carry it off again)
                talkCoast.stop();
                view.cancelFlick();
                view.stick = true;
                view.toEnd();
                root.engage();
            }
        }

        // Whether a button is down on the conversation: the reply menu
        // waits for it to be let go. (Over the view, so that its handler
        // sees the press before the words take it; it only looks.)
        Item {
            anchors.fill: parent
            z: 4

            PointHandler {
                acceptedButtons: Qt.LeftButton
                onActiveChanged: root.dragging = active
            }
        }
        // The reply menu: a small plate of keys by the words selected in
        // a reply, over them where there is room and under them where
        // there is not, going with them as the conversation scrolls and
        // away when they are out of sight. REPLY quotes them into the
        // box (root.quote), COPY copies them, PASS ON sends them to
        // another Claude Code tab.
        Plate {
            id: chosenMenu

            objectName: "replyMenu"
            // where the selected words are on this box: their left end,
            // top and bottom (null: none, or scrolled out of sight)
            readonly property var span: {
                view.contentY;
                view.contentHeight;
                listBox.width;
                listBox.height;
                const e = root.choosing ? root.chosenEdit : null;
                if (e === null || e.selectedText === "")
                    return null;
                const a = e.positionToRectangle(e.selectionStart), b = e.positionToRectangle(e.selectionEnd);
                const p = e.mapToItem(listBox, a.x, a.y), q = e.mapToItem(listBox, b.x, b.y + b.height);
                return q.y < 0 || p.y > listBox.height ? null : {
                    x: p.x,
                    top: p.y,
                    bottom: q.y
                };
            }
            readonly property real gap: Tokens.s(6)

            visible: span !== null && root.sheet === ""
            z: 5
            width: chosenKeys.width + Tokens.s(12)
            height: chosenKeys.height + Tokens.s(10)
            x: span === null ? 0 : Math.max(Tokens.s(6), Math.min(listBox.width - width - Tokens.s(14), span.x))
            y: span === null ? 0 : span.top - height - gap >= 0 ? span.top - height - gap : Math.max(0, Math.min(listBox.height - height, span.bottom + gap))
            color: Colours.plateRaised
            accent: Colours.coolant
            cut: Tokens.s(4)

            // (a press on its rim or between its keys is the plate's:
            // it does not fall through to the words under it and let
            // go of the selection. The wheel goes through.)
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }
            Row {
                id: chosenKeys

                x: Tokens.s(6)
                y: Tokens.s(6)
                spacing: Tokens.s(6)

                Key {
                    objectName: "replyKey"
                    height: Tokens.s(30)
                    cut: Tokens.s(4)
                    strong: true
                    icon: "reply"
                    iconSize: 15
                    text: "REPLY"
                    fontSize: Tokens.font.tiny
                    onClicked: root.quote()
                }
                Key {
                    objectName: "chosenCopyKey"
                    height: Tokens.s(30)
                    cut: Tokens.s(4)
                    strong: true
                    icon: "content_copy"
                    iconSize: 15
                    text: "COPY"
                    fontSize: Tokens.font.tiny
                    onClicked: {
                        Sounds.play("copy");
                        root.copyChosen();
                    }
                }
                Key {
                    objectName: "chosenPassKey"
                    height: Tokens.s(30)
                    cut: Tokens.s(4)
                    strong: true
                    icon: "forward"
                    iconSize: 15
                    text: "PASS ON"
                    fontSize: Tokens.font.tiny
                    onClicked: root.passReply(root.chosenRow)
                }
            }
        }

        // nothing said yet, or nothing to say it to
        Column {
            anchors.centerIn: parent
            width: parent.width - Tokens.s(40)
            visible: root.sheet === "" && root.talk.log.count === 0
            spacing: Tokens.s(10)

            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                text: !root.ready ? "link_off" : root.talk.tools ? "terminal" : "forum"
                size: 40
                color: Colours.surface2
            }
            Txt {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: !Assistant.installed ? "CLAUDE CODE IS NOT INSTALLED" : !Assistant.signedIn ? "NOT SIGNED IN" : root.talk.title
                label: true
                font.pixelSize: Tokens.font.small
                color: Colours.engraving

                Pick {}
            }
            Txt {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: !Assistant.installed ? `no "${Assistant.command}" command was found` : !Assistant.signedIn ? `run "${Assistant.command} auth login" in a terminal` : root.talk.tools ? "reads files and runs commands in " + Assistant.tilde(root.talk.directory) + ", and asks first" + (root.talk.sharing.length > 0 ? "; " + root.talk.sharing.map(c => c.title).join(", ") + (root.talk.sharing.length === 1 ? " works" : " work") + (root.talk.sharesFolder ? " there too" : " in the same repository too") : "") : "no files, no commands: only talk"
                label: true
                font.capitalization: Font.MixedCase
                font.pixelSize: Tokens.font.tiny
                color: Colours.surface2

                Pick {}
            }
        }
    }

    // ---- the lists that stand in for the conversation ----
    Item {
        x: listBox.x
        y: listBox.y
        width: listBox.width
        height: listBox.height

        Sheet {
            visible: root.sheet === "history"
            // (the code tabs' is one: each row names the tab it was on)
            title: (root.talk.tools ? "CLAUDE CODE" : "CLAUDE") + " · PAST CONVERSATIONS"
            empty: "NONE PUT AWAY YET"
            removable: true
            // (one Claude Code keeps, not put away here, says where it was
            // had; its bin only leaves it out of the list from then on)
            items: root.talk.history.map(a => ({
                        label: a.title,
                        detail: Qt.formatDateTime(new Date(a.at), "d MMM hh:mm"),
                        note: a.outside ? root.whereHad(a.where) + (root.talk.tools && a.dir ? " · " + Assistant.tilde(a.dir) : "") : root.talk.tools ? Assistant.channel(a.tab || "code").title + (a.dir ? " · " + Assistant.tilde(a.dir) : "") : "",
                        icon: a.outside ? "terminal" : "chat_bubble"
                    }))
            onPicked: index => {
                root.talk.resume(index);
                root.sheet = "";
                view.stick = true;
            }
            onRemoved: index => root.talk.forget(index)
        }
        // the Claude Code tabs open, and a key for another
        Sheet {
            visible: root.sheet === "tabs"
            title: root.nameSaid !== "" ? "NOT NAMED · " + root.nameSaid.toUpperCase() : "CLAUDE CODE TABS · " + root.codeTabs.length + " OF " + Assistant.pool.length
            removable: true
            items: root.tabRows
            onNamed: (index, name) => root.nameTab(root.tabRows[index].key, name)
            onPicked: index => {
                const it = root.tabRows[index];
                if (it.add) {
                    const key = Assistant.openTab();
                    if (key !== "")
                        root.tab = key;
                } else {
                    root.tab = it.key;
                }
                root.sheet = "";
                view.stick = true;
            }
            onRemoved: index => root.dropTab(root.tabRows[index].key)
            onActed: index => root.pickFolder(root.tabRows[index].key)
        }
        // the folder a code tab works in, from the tabs list
        Sheet {
            id: folderSheet

            readonly property var its: Assistant.channel(root.folderTab)
            readonly property var choices: [
                {
                    label: "WORK IN THIS FOLDER",
                    detail: folderSheet.its.title,
                    icon: "check",
                    note: root.folderSaid,
                    warn: root.folderSaid !== "",
                    lit: root.folderDir === folderSheet.its.directory,
                    here: true
                },
                {
                    label: "FILE PICKER…",
                    icon: "folder_open",
                    picker: true
                }
            ].concat(folderSheet.its.folder !== "" ? [
                {
                    label: "THE SETTINGS' FOLDER",
                    // (a path, spelt as it is: not the detail's capitals)
                    note: Assistant.tilde(Assistant.expand(String(Config.assistant.directory || "~"))),
                    icon: "settings_backup_restore",
                    reset: true
                }
            ] : [], root.folderDir === "/" ? [] : [
                {
                    label: "..",
                    icon: "arrow_upward",
                    up: true
                }
            ], root.folderList.map(n => ({
                        label: n,
                        icon: "folder",
                        dir: true
                    })))

            visible: root.sheet === "folder"
            // (the tab's name on WORK IN THIS FOLDER: a long path, cut
            // from the left, keeps its end)
            title: "FOLDER · " + Assistant.tilde(root.folderDir)
            items: folderSheet.choices
            onPicked: index => {
                const it = folderSheet.choices[index];
                if (it.here)
                    root.useFolder(root.folderDir);
                else if (it.picker)
                    root.askFolder();
                else if (it.reset)
                    root.useFolder("");
                else if (it.up)
                    root.browseFolders(root.folderDir.replace(/\/[^\/]*$/, "") || "/");
                else
                    root.browseFolders((root.folderDir === "/" ? "" : root.folderDir) + "/" + it.label);
            }
        }
        // a reply passed on to another code tab
        Sheet {
            visible: root.sheet === "pass"
            title: "PASS " + (root.passing?.part ? "WHAT IS SELECTED" : "THE REPLY") + " ON TO" + (root.passSaid !== "" ? " · " + root.passSaid : "")
            items: root.passRows
            onPicked: index => root.passTo(index)
        }
        Sheet {
            id: fileSheet

            readonly property var choices: [
                {
                    label: "FILE PICKER…",
                    icon: "folder_open",
                    picker: true
                }
            ].concat(root.browseDir === "/" ? [] : [
                {
                    label: "..",
                    icon: "arrow_upward",
                    up: true
                }
            ], root.browseList.map(n => ({
                        label: n.replace(/\/$/, ""),
                        icon: n.endsWith("/") ? "folder" : "draft",
                        dir: n.endsWith("/")
                    })))

            visible: root.sheet === "files"
            title: "ATTACH · " + root.browseDir.replace(Assistant.home, "~")
            items: fileSheet.choices
            onPicked: index => {
                const it = fileSheet.choices[index];
                if (it.picker) {
                    root.askFiles();
                } else if (it.up) {
                    root.browse(root.browseDir.replace(/\/[^\/]*$/, "") || "/");
                } else if (it.dir) {
                    root.browse((root.browseDir === "/" ? "" : root.browseDir) + "/" + it.label);
                } else {
                    root.talk.attach((root.browseDir === "/" ? "" : root.browseDir) + "/" + it.label);
                    root.sheet = "";
                }
            }
        }
    }

    // leave asked, the status line and what is being typed
    Column {
        id: foot

        y: parent.height - height
        width: parent.width
        spacing: root.low ? Tokens.s(5) : Tokens.s(8)

        // "Are you sure?": agents at work would be cut short (confirming)
        Display {
            objectName: "sureBar"
            visible: root.confirming !== ""
            width: parent.width
            implicitHeight: sureBody.height + padY * 2
            padX: Tokens.s(10)
            padY: Tokens.s(8)

            Column {
                id: sureBody

                width: parent.width
                spacing: Tokens.s(8)

                Txt {
                    width: parent.width
                    text: root.confirming === "close" ? "ARE YOU SURE? " + Assistant.channel(root.closingTab).title + " IS AT WORK" : "ARE YOU SURE? " + root.agentsAtWork + (root.agentsAtWork === 1 ? " AGENT IS" : " AGENTS ARE") + " AT WORK"
                    label: true
                    elide: Text.ElideRight
                    color: Colours.displayHazard
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    width: parent.width
                    text: root.confirming === "close" ? "Closing it stops it now. Its conversation goes in the history." : root.confirming === "ultra" ? "Turning ultracode off now changes the turn " + (root.agentsAtWork === 1 ? "the agent is" : "the agents are") + " working in." : "Stopping ends " + (root.agentsAtWork === 1 ? "it" : "them") + " now."
                    wrapMode: Text.Wrap
                    color: Colours.displayText
                    font.pixelSize: Tokens.font.small
                }
                Row {
                    id: sureKeys

                    width: parent.width
                    spacing: Tokens.s(6)

                    Key {
                        objectName: "sureYes"
                        width: (sureKeys.width - sureKeys.spacing) / 2
                        height: bank.tall
                        strong: true
                        text: root.confirming === "close" ? "STOP AND CLOSE" : root.confirming === "ultra" ? "TURN IT OFF" : "STOP ^C"
                        fontSize: Tokens.font.tiny
                        lit: true
                        lamp: Colours.accent
                        onClicked: {
                            root.confirmed(true);
                            root.engage();
                        }
                    }
                    Key {
                        objectName: "sureNo"
                        width: (sureKeys.width - sureKeys.spacing) / 2
                        height: bank.tall
                        strong: true
                        text: "KEEP WORKING ESC"
                        fontSize: Tokens.font.tiny
                        onClicked: {
                            root.confirmed(false);
                            root.engage();
                        }
                    }
                }
            }
        }

        // Claude Code wants to use a tool
        Display {
            visible: root.talk.ask !== null
            width: parent.width
            implicitHeight: askBody.height + padY * 2
            padX: Tokens.s(10)
            padY: Tokens.s(8)

            Column {
                id: askBody

                width: parent.width
                spacing: Tokens.s(8)

                Txt {
                    width: parent.width
                    text: "LEAVE TO USE " + (root.talk.ask?.tool ?? "")
                    label: true
                    elide: Text.ElideRight
                    color: Colours.displayHazard
                    font.pixelSize: Tokens.font.tiny

                    Pick {
                        glass: true
                    }
                }
                Txt {
                    width: parent.width
                    visible: text !== ""
                    text: root.talk.ask?.summary ?? ""
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 8
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignTop
                    color: Colours.displayText
                    font.family: root.commandFace
                    font.pixelSize: root.commandPx

                    Pick {
                        glass: true
                    }
                }
                Row {
                    id: askKeys

                    width: parent.width
                    spacing: Tokens.s(6)

                    Key {
                        width: (askKeys.width - askKeys.spacing * 2) / 3
                        height: bank.tall
                        strong: true
                        text: "ALLOW ↵"
                        fontSize: Tokens.font.tiny
                        lit: true
                        lamp: Colours.uranium
                        onClicked: {
                            root.talk.respond(true);
                            root.engage();
                        }
                    }
                    // and every later use of this tool, until
                    // the conversation is started afresh
                    Key {
                        width: (askKeys.width - askKeys.spacing * 2) / 3
                        height: bank.tall
                        strong: true
                        text: "ALWAYS"
                        fontSize: Tokens.font.tiny
                        onClicked: {
                            root.talk.respond(true, true);
                            root.engage();
                        }
                    }
                    Key {
                        width: (askKeys.width - askKeys.spacing * 2) / 3
                        height: bank.tall
                        strong: true
                        text: "REFUSE ESC"
                        fontSize: Tokens.font.tiny
                        lamp: Colours.accent
                        onClicked: {
                            root.talk.respond(false);
                            root.engage();
                        }
                    }
                }
            }
        }

        Item {
            width: parent.width
            height: Tokens.s(14)

            Pip {
                id: busyLamp

                anchors.verticalCenter: parent.verticalCenter
                blink: root.talk.busy || root.talk.lingering || Assistant.dictating !== ""
                color: Assistant.dictating === "rec" ? Colours.accent : Assistant.dictating === "work" ? Colours.hazard : !root.talk.busy && !root.talk.lingering ? Colours.surface2 : root.talk.ask !== null ? Colours.accent : Colours.hazard
            }
            Txt {
                x: busyLamp.width + Tokens.s(8)
                width: Math.max(0, hint.x - x - Tokens.s(8))
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: Assistant.dictating === "rec" ? "LISTENING · THE MIC KEY STOPS" : Assistant.dictating === "work" ? "WRITING IT OUT" : !Assistant.installed ? "NOT INSTALLED" : !Assistant.signedIn ? "NOT SIGNED IN" : root.talk.busy ? root.talk.status : root.talk.lingering ? (root.talk.ask !== null ? "WAITING FOR LEAVE" : root.talk.agentsRunning > 0 ? "AGENTS AT WORK" : "BACKGROUND TASKS AT WORK") : root.talk.reading.length > 0 ? "READING THE FILE" : Assistant.dictationNote || "READY"
                label: true
                color: root.talk.busy || root.talk.lingering || Assistant.dictating !== "" ? Colours.hazard : Colours.engraving
                font.pixelSize: Tokens.font.tiny

                Pick {}
            }
            Txt {
                id: hint

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                // (a low pane shows one workflow: how many more there are
                // goes here, not on a line of its own)
                text: root.low && root.workflows.length > 1 ? "+" + (root.workflows.length - 1) + " MORE · AGENTS" : root.talk.busy || root.talk.lingering ? "↵ QUEUE · ^C STOP" : "↵ SEND · ⇧↵ LINE"
                label: true
                color: Colours.surface2
                font.pixelSize: Tokens.font.tiny
            }
        }

        // the workflows at work: a line each (three at most, one in a low
        // pane, then how many more), its rod filling as its phases go by, the tokens it has
        // spent so far and about how long it has left beside it
        // (Assistant.workflowStep); a sweep along the rod for one that
        // says nothing of how far it has got
        Column {
            objectName: "workflowBar"
            width: parent.width
            spacing: Tokens.s(3)
            visible: root.workflows.length > 0

            Repeater {
                // (a count, not the rows: the rows are new with every
                // message, and lines made again would lose their sweep's
                // place and what is selected in them)
                model: Math.min(root.low ? 1 : 3, root.workflows.length)

                Item {
                    id: flow

                    required property int index
                    readonly property var modelData: root.workflows[flow.index] ?? ({})
                    readonly property bool known: flow.modelData.share >= 0
                    // (the rod's length as the name gives way to it; fewer
                    // cells when it is short)
                    readonly property real rodFrom: flowName.x + flowName.width + Tokens.s(8)
                    // (up to the tokens, or to the time where none are said)
                    readonly property real rodTo: flowTokens.visible ? flowTokens.x : flowLeft.x
                    readonly property real rodWidth: Math.max(0, rodTo - rodFrom - Tokens.s(8))
                    readonly property int rodCells: rodWidth >= Tokens.s(100) ? 20 : 10

                    objectName: "workflowRow"
                    width: parent.width
                    height: Math.max(Tokens.s(16), flowName.implicitHeight)

                    Icon {
                        id: flowIcon

                        anchors.verticalCenter: parent.verticalCenter
                        text: "account_tree"
                        size: 12
                        color: Colours.hazard
                    }
                    Txt {
                        id: flowName

                        objectName: "workflowName"
                        x: flowIcon.width + Tokens.s(6)
                        // (a third of the line, giving way to a rod of
                        // s(60) at the least)
                        width: Math.max(0, Math.min(Math.round((parent.width - x) * 0.34), flow.rodTo - x - Tokens.s(16) - Tokens.s(60)))
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: root.workflowName(flow.modelData)
                        color: Colours.label
                        font.family: root.summaryFace
                        font.pixelSize: root.summaryPx

                        Pick {}
                    }
                    RodBar {
                        objectName: "workflowRod"
                        visible: flow.known
                        x: flow.rodFrom
                        width: flow.rodWidth
                        height: Tokens.s(5)
                        anchors.verticalCenter: parent.verticalCenter
                        cells: flow.rodCells
                        value: Math.max(0, flow.modelData.share)
                        colour: Colours.hazard
                        offColour: Colours.surface0
                        // (stepped by the stream, not faded: a fade would be
                        // a run of frames of the whole window)
                        animate: false
                    }
                    Sweep {
                        objectName: "workflowSweep"
                        visible: !flow.known
                        running: root.shown
                        x: flow.rodFrom
                        width: flow.rodWidth
                        cells: flow.rodCells
                        lit: flow.rodCells / 5
                        height: Tokens.s(5)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        id: flowTokens

                        objectName: "workflowTokens"
                        visible: text !== ""
                        anchors.right: flowLeft.left
                        anchors.rightMargin: Tokens.s(10)
                        anchors.verticalCenter: parent.verticalCenter
                        // (as wide as a figure of its longest kind, so the
                        // rod keeps its length as it counts up)
                        width: Math.max(implicitWidth, widestTokens.width)
                        horizontalAlignment: Text.AlignRight
                        text: root.workflowTokens(flow.modelData)
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny

                        TextMetrics {
                            id: widestTokens

                            font: flowTokens.font
                            text: "00.0K TOK"
                        }
                        Pick {}
                    }
                    Txt {
                        id: flowLeft

                        objectName: "workflowLeft"
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        // (as wide as its longest words, so the rod keeps
                        // its length as they change)
                        width: Math.max(implicitWidth, widest.width)
                        horizontalAlignment: Text.AlignRight
                        text: root.workflowWords(flow.modelData, root.now)
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny

                        TextMetrics {
                            id: widest

                            font: flowLeft.font
                            // (the widest they come to: an hour's figure,
                            // a digit to spare, as the digits differ)
                            text: "ABOUT 00 H 00 MIN LEFT"
                        }
                        Pick {}
                    }
                }
            }
            Txt {
                visible: !root.low && root.workflows.length > 3
                width: parent.width
                text: "+" + (root.workflows.length - 3) + " MORE · AGENTS"
                label: true
                elide: Text.ElideRight
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }

        // sent on while Claude was at work, and not read yet
        Column {
            width: parent.width
            spacing: Tokens.s(3)
            visible: queued.count > 0

            Repeater {
                id: queued

                model: root.talk.queue.concat(root.talk.later)

                Item {
                    id: waiting

                    required property var modelData

                    width: parent.width
                    height: Tokens.s(18)

                    Icon {
                        id: waitingIcon

                        anchors.verticalCenter: parent.verticalCenter
                        text: "schedule"
                        size: 12
                        color: Colours.hazard
                    }
                    Txt {
                        x: waitingIcon.width + Tokens.s(6)
                        width: parent.width - x
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: "QUEUED · " + waiting.modelData.shown.replace(/\s+/g, " ")
                        color: Colours.label
                        font.family: root.summaryFace
                        font.pixelSize: root.summaryPx

                        Pick {}
                    }
                }
            }
        }

        // what goes with the next message
        Flow {
            width: parent.width
            spacing: Tokens.s(6)
            visible: root.talk.attachments.length > 0

            Repeater {
                model: root.talk.attachments

                Rectangle {
                    id: chip

                    required property var modelData
                    required property int index

                    width: Math.min(parent.width, chipRow.width + Tokens.s(14))
                    height: Tokens.s(24)
                    color: Colours.alpha(Colours.peach, 0.1)
                    border.width: 1
                    border.color: Colours.alpha(Colours.peach, 0.5)

                    Row {
                        id: chipRow

                        x: Tokens.s(7)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s(6)

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: chip.modelData.kind === "image" ? "image" : chip.modelData.kind === "pdf" ? "picture_as_pdf" : "draft"
                            size: 12
                            color: Colours.peach
                        }
                        // its name; a click on it and it is typed over
                        // (Enter, or a click elsewhere, keeps the new
                        // one; Escape the old): what Claude is told the
                        // file is called
                        Item {
                            id: chipName

                            objectName: "chipName"
                            property bool editing: false

                            function begin(): void {
                                nameEdit.text = chip.modelData.name;
                                editing = true;
                                nameEdit.forceActiveFocus();
                                // (the name, not its ending)
                                const dot = nameEdit.text.lastIndexOf(".");
                                nameEdit.select(0, dot > 0 ? dot : nameEdit.length);
                            }
                            // (the attachments are made anew by a new
                            // name, and this chip with them: last thing)
                            function done(keep: bool, back: bool): void {
                                if (!editing)
                                    return;
                                editing = false;
                                if (back)
                                    root.engage();
                                if (keep)
                                    root.talk.rename(chip.index, nameEdit.text);
                            }

                            anchors.verticalCenter: parent.verticalCenter
                            width: editing ? Tokens.s(200) : nameShown.width
                            height: nameShown.implicitHeight

                            Txt {
                                id: nameShown

                                visible: !chipName.editing
                                width: Math.min(implicitWidth, Tokens.s(200))
                                elide: Text.ElideMiddle
                                text: chip.modelData.name
                                color: nameArea.containsMouse ? Colours.bright : Colours.text
                                font.pixelSize: Tokens.font.tiny
                            }
                            MouseArea {
                                id: nameArea

                                anchors.fill: parent
                                anchors.margins: -Tokens.s(4)
                                enabled: !chipName.editing
                                hoverEnabled: true
                                cursorShape: Qt.IBeamCursor
                                onClicked: {
                                    Sounds.play("tick");
                                    chipName.begin();
                                }
                            }
                            TextInput {
                                id: nameEdit

                                Keys.forwardTo: [nameEditVim]

                                VimField {
                                    id: nameEditVim
                                }

                                visible: chipName.editing
                                anchors.fill: parent
                                clip: true
                                verticalAlignment: TextInput.AlignVCenter
                                color: Colours.bright
                                selectionColor: Colours.alpha(Colours.peach, 0.4)
                                selectedTextColor: Colours.bright
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.tiny
                                font.weight: Font.Medium
                                renderType: Zoom.renderType(nameEdit)
                                selectByMouse: true
                                maximumLength: 120
                                onAccepted: chipName.done(true, true)
                                Keys.onEscapePressed: chipName.done(false, true)
                                // (`focus`, not `activeFocus`: the keys
                                // gone to something else on the pane,
                                // not the whole surface without them
                                // for a moment)
                                onFocusChanged: if (!focus)
                                    chipName.done(true, false)
                            }
                            Connections {
                                target: root

                                function onShownChanged(): void {
                                    if (!root.shown)
                                        chipName.done(true, false);
                                }
                            }
                        }
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "close"
                            size: 12
                            color: chipShut.containsMouse ? Colours.accent : Colours.label

                            MouseArea {
                                id: chipShut

                                anchors.fill: parent
                                anchors.margins: -Tokens.s(5)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("dismiss");
                                    root.talk.detach(chip.index);
                                    root.engage();
                                }
                            }
                        }
                    }
                }
            }
        }

        // attach · commands · agents · model and effort · mode · dictate
        Row {
            id: bank

            readonly property real small: Tokens.s(42)
            readonly property real tall: root.low ? Tokens.s(28) : Tokens.s(34)
            // the effort key of its own only where the model key keeps
            // room for its name; narrower (the floated window), effort is
            // a part of the model menu
            readonly property bool roomy: width >= Tokens.s(470)
            // the agents and mode keys as wide as their names, unless
            // that leaves the model key too little to read (the narrowest
            // plate or window): then they keep only a glyph, and the
            // mode's name is in its tip
            readonly property real agentsFull: Math.ceil(agentsWide.implicitWidth) + Tokens.s(16)
            readonly property real modeFull: Math.ceil(modeWide.implicitWidth) + Tokens.s(16)
            readonly property bool compact: width - small * 3 - agentsFull - modeFull - (roomy ? effortKey.width + spacing : 0) - spacing * 5 < Tokens.s(100)

            // Whether the pointer is over a key of the bank. A key that
            // can't be pressed hears no hover of its own, and a glyph
            // still wants its tip to say what it is (and why it is grey).
            function over(key: Item): bool {
                if (!bankHover.hovered)
                    return false;
                const p = bankHover.point.position;
                return p.x >= key.x && p.x < key.x + key.width && p.y >= key.y && p.y < key.y + key.height;
            }

            width: parent.width
            spacing: Tokens.s(6)

            HoverHandler {
                id: bankHover
            }

            Txt {
                id: agentsWide

                visible: false
                text: "AGENTS 99"
                label: true
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
            }
            // (the widest legend the mode key can show: every mode's name,
            // and NO TOOLS on the chat tab)
            Txt {
                id: modeWide

                visible: false
                text: Object.keys(Assistant.modes).concat(["NO TOOLS"]).join("\n")
                label: true
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
            }
            Txt {
                id: effortWide

                visible: false
                text: "MEDIUM"
                label: true
                font.pixelSize: Tokens.font.small
                font.weight: Font.Bold
            }

            Key {
                objectName: "attachKey"
                width: bank.small
                height: bank.tall
                cut: Tokens.s(4)
                strong: true
                icon: "attach_file"
                iconSize: 18
                latch: true
                lit: root.sheet === "files"
                lamp: Colours.peach
                onClicked: root.toggleSheet("files")
            }
            // slash commands: Claude Code's (the other tab has none)
            Key {
                id: commandKey

                objectName: "commandKey"
                width: bank.small
                height: bank.tall
                cut: Tokens.s(4)
                strong: true
                text: "/"
                fontSize: Tokens.font.large
                enabled: root.talk.tools
                latch: true
                lit: root.menu === "commands"
                lamp: Colours.peach
                onClicked: root.toggleMenu("commands")
            }
            // the agents Claude has set going (Claude Code's), and
            // how many are at work (compact: the count in the glyph's
            // place while there are any)
            Key {
                id: agentKey

                objectName: "agentKey"
                // (as wide with a count as without: the model
                // key beside it doesn't jump)
                width: bank.compact ? bank.small : bank.agentsFull
                height: bank.tall
                cut: Tokens.s(4)
                strong: true
                text: bank.compact ? (root.talk.agentsRunning > 0 ? String(root.talk.agentsRunning) : "") : root.talk.agentsRunning > 0 ? "AGENTS " + root.talk.agentsRunning : "AGENTS"
                icon: bank.compact && root.talk.agentsRunning === 0 ? "smart_toy" : ""
                iconSize: 18
                fontSize: Tokens.font.small
                enabled: root.talk.tools
                latch: true
                led: root.talk.tools
                ledLit: root.talk.agentsRunning > 0
                lit: root.agentsOut
                lamp: root.agentsOut ? Colours.peach : Colours.hazard
                onClicked: root.toggleAgents()

                SetTip {
                    objectName: "agentTip"
                    want: bank.compact && (agentKey.enabled ? agentKey.hovered && !agentKey.pressed : bank.over(agentKey))
                    text: !root.talk.tools ? "No agents on this tab: it has no tools" : "Agents" + (root.talk.agentsRunning > 0 ? `: ${root.talk.agentsRunning} at work` : "")
                }
            }
            Key {
                id: modelKey

                objectName: "modelKey"
                width: Math.max(0, bank.width - bank.small * 3 - agentKey.width - (effortKey.visible ? effortKey.width + bank.spacing : 0) - modeKey.width - bank.spacing * 5)
                height: bank.tall
                cut: Tokens.s(4)
                strong: true
                // (ULTRA first, where it can't be cut short)
                text: (root.ultraOn ? "ULTRA · " : "") + (root.talk.model || "MODEL") + (!bank.roomy && root.talk.effort ? " · " + root.talk.effort : "")
                fontSize: Tokens.font.small
                latch: true
                lit: root.menu === "model"
                lamp: Colours.peach
                onClicked: root.toggleMenu("model")
            }
            Key {
                id: effortKey

                objectName: "effortKey"
                visible: bank.roomy
                width: Math.ceil(effortWide.implicitWidth) + Tokens.s(16)
                height: bank.tall
                cut: Tokens.s(4)
                strong: true
                text: root.talk.effort || "EFFORT"
                fontSize: Tokens.font.small
                latch: true
                lit: root.menu === "effort"
                lamp: Colours.peach
                onClicked: root.toggleMenu("effort")
            }
            // the permission mode, from a menu (compact: a glyph for it)
            Key {
                id: modeKey

                objectName: "modeKey"
                readonly property var glyphs: ({
                        manual: "back_hand",
                        auto: "bolt",
                        edits: "edit_document",
                        plan: "checklist"
                    })

                width: bank.compact ? bank.small : bank.modeFull
                height: bank.tall
                cut: Tokens.s(4)
                strong: true
                text: bank.compact ? "" : root.talk.tools ? root.talk.mode : "NO TOOLS"
                icon: bank.compact ? (root.talk.tools ? modeKey.glyphs[root.talk.mode] ?? "tune" : "block") : ""
                iconSize: 18
                fontSize: Tokens.font.small
                enabled: root.talk.tools
                led: root.talk.tools
                lit: root.talk.tools && root.talk.mode !== "manual"
                lamp: root.talk.mode === "plan" ? Colours.coolant : root.talk.mode === "auto" ? Colours.accent : Colours.hazard
                latch: true
                onClicked: root.toggleMenu("mode")

                SetTip {
                    objectName: "modeTip"
                    want: bank.compact && (modeKey.enabled ? modeKey.hovered && !modeKey.pressed : bank.over(modeKey))
                    text: root.talk.tools ? "Permission mode: " + root.talk.mode : "No tools on this tab, so no permission mode"
                }
            }
            Key {
                objectName: "dictateKey"
                width: bank.small
                height: bank.tall
                cut: Tokens.s(4)
                strong: true
                icon: Assistant.dictating === "rec" ? "stop" : "mic"
                iconSize: 18
                lit: Assistant.dictating !== ""
                lamp: Assistant.dictating === "rec" ? Colours.accent : Colours.hazard
                enabled: Assistant.dictating !== "work"
                onClicked: {
                    Assistant.dictate();
                    root.engage();
                }
            }
        }

        Row {
            width: parent.width
            spacing: Tokens.s(8)

            Display {
                id: well

                width: parent.width - sendKey.width - parent.spacing
                implicitHeight: Math.min(root.low ? Tokens.s(110) : Tokens.s(150), Math.max(root.low ? Tokens.s(34) : Tokens.s(44), entry.contentHeight + padY * 2 + 2))
                padX: Tokens.s(10)
                padY: root.low ? Tokens.s(7) : Tokens.s(8)

                Flickable {
                    id: entryView

                    width: parent.width
                    height: parent.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    contentWidth: width
                    contentHeight: entry.contentHeight

                    TextEdit {
                        id: entry

                        Keys.forwardTo: [entryVim]

                        VimField {
                            id: entryVim

                            out: root.shown
                            // a question, a sheet or a permission asked:
                            // Escape answers it, the first time
                            passEscape: root.menu !== "" || root.headOpen || root.agentsOut || root.confirming !== "" || root.sheet !== "" || root.talk.ask !== null
                        }

                        width: entryView.width
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        color: Colours.displayText
                        selectionColor: Colours.alpha(Colours.peach, 0.4)
                        selectedTextColor: Colours.displayText
                        font.family: root.messageFace
                        font.pixelSize: root.messagePx
                        font.weight: Font.Medium
                        focus: root.shown
                        // keeps the cursor's line in the well
                        onCursorRectangleChanged: {
                            const r = cursorRectangle;
                            if (r.y < entryView.contentY)
                                entryView.contentY = r.y;
                            else if (r.y + r.height > entryView.contentY + entryView.height)
                                entryView.contentY = r.y + r.height - entryView.height;
                        }
                        cursorDelegate: Rectangle {
                            width: Tokens.s(2)
                            color: Colours.displayPeach
                            visible: entry.activeFocus && root.engaged
                        }

                        // a press in the box itself: the text takes it
                        // (the plate's own click, under it, never sees
                        // it), so a locked plate that had let go of the
                        // keyboard takes it back here
                        TapHandler {
                            onPressedChanged: if (pressed)
                                root.engage()
                        }

                        Keys.onPressed: event => {
                            const ctrl = event.modifiers & Qt.ControlModifier;
                            const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
                            const asking = root.talk.ask !== null;
                            // an open menu has the arrows, Enter and Escape
                            if (bankMenu.keyPressed(event) || headMenu.keyPressed(event)) {
                                event.accepted = true;
                                return;
                            }
                            if (event.key === Qt.Key_Escape) {
                                // (locked, the last Escape only lets go of the keyboard)
                                if (root.lightbox !== null)
                                    root.closeShot();
                                else if (root.confirming !== "")
                                    root.confirmed(false);
                                else if (root.agentsOut)
                                    root.agentsOut = false;
                                else if (root.sheet !== "")
                                    root.sheet = root.sheet === "folder" ? "tabs" : "";
                                else if (asking)
                                    root.talk.respond(false);
                                else if (entry.text !== "")
                                    entry.clear();
                                else
                                    root.dismissed();
                            } else if (enter && !(event.modifiers & Qt.ShiftModifier)) {
                                if (asking && entry.text.trim() === "")
                                    root.talk.respond(true);
                                else
                                    root.send();
                            } else if (ctrl && event.key === Qt.Key_C && entry.selectedText === "") {
                                root.stopAsked(true);
                            } else if (ctrl && event.key === Qt.Key_V) {
                                // a picture or files become attachments;
                                // words come back to be pasted (pasteText)
                                root.talk.pasteClip();
                            } else if (ctrl && event.key === Qt.Key_H) {
                                root.toggleSheet("history");
                            } else if (ctrl && event.key === Qt.Key_O) {
                                root.toggleHead();
                            } else if (ctrl && event.key === Qt.Key_D) {
                                Assistant.dictate();
                            } else if (ctrl && event.key === Qt.Key_N) {
                                root.sheet = "";
                                root.talk.reset();
                            } else if (ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
                                root.stepTab(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                            } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                                const by = (event.key === Qt.Key_PageUp ? -1 : 1) * view.height * 0.8;
                                view.contentY = Math.max(view.originY, Math.min(view.originY + Math.max(0, view.contentHeight - view.height), view.contentY + by));
                            } else {
                                return;
                            }
                            event.accepted = true;
                        }
                    }
                }

                Txt {
                    visible: entry.text === "" && entry.preeditText === ""
                    text: "ASK " + root.talk.title
                    label: true
                    color: Colours.displayLabel
                    opacity: 0.6
                    font.pixelSize: Tokens.font.small
                    height: entry.cursorRectangle.height
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                    cursorShape: Qt.IBeamCursor
                }
            }

            // sends; while a reply is coming, stops it, unless
            // there is something typed: that is sent on, to
            // wait its turn (Assistant: queue)
            Key {
                id: sendKey

                readonly property bool filled: entry.text.trim() !== "" || root.talk.attachments.length > 0
                // (after the reply, while agents work on in the
                // background, it stops them)
                readonly property bool stops: (root.talk.busy || root.talk.lingering) && !sendKey.filled

                objectName: "sendKey"
                anchors.bottom: parent.bottom
                width: Tokens.s(48)
                height: root.low ? Tokens.s(34) : Tokens.s(44)
                strong: true
                icon: sendKey.stops ? "stop" : "arrow_upward"
                iconSize: 22
                lit: sendKey.stops
                lamp: Colours.accent
                enabled: sendKey.stops || (root.ready && sendKey.filled)
                onClicked: {
                    if (sendKey.stops)
                        root.stopAsked(false);
                    else
                        root.send();
                    root.engage();
                }
            }
        }
    }

    // A file or a picture dragged onto the pane (from the file manager, a
    // browser's downloads, the desktop) is attached to the next message,
    // as one picked from the list is; words dragged in are typed.
    DropArea {
        id: dropZone

        objectName: "dropZone"
        anchors.fill: parent

        // the files of a drop, as paths (none for what isn't on this machine)
        function files(urls: var): var {
            const out = [];
            for (const u of urls ?? []) {
                const m = /^file:\/\/(?:localhost)?(\/.*)$/.exec(String(u));
                if (m)
                    out.push(decodeURIComponent(m[1]));
            }
            return out;
        }
        function take(urls: var, text: string): bool {
            const found = files(urls);
            for (const f of found)
                root.talk.attach(f);
            if (found.length === 0) {
                if (text.trim() === "")
                    return false;
                entry.insert(entry.cursorPosition, text);
            }
            root.sheet = "";
            root.engage();
            return true;
        }

        onDropped: drop => {
            if (dropZone.take(drop.hasUrls ? drop.urls : [], drop.hasText ? drop.text : ""))
                drop.accept(Qt.CopyAction);
        }
    }
    Rectangle {
        visible: dropZone.containsDrag
        x: listBox.x
        y: listBox.y
        width: listBox.width
        height: listBox.height
        color: Colours.alpha(Colours.base, 0.85)
        border.width: 1
        border.color: Colours.peach

        Column {
            anchors.centerIn: parent
            spacing: Tokens.s(8)

            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "attach_file"
                size: 32
                color: Colours.peach
            }
            Txt {
                text: "DROP TO ATTACH"
                label: true
                color: Colours.peach
                font.pixelSize: Tokens.font.small
            }
        }
    }

    // The bank's menus (model, effort, mode, commands): one plate rising
    // from the key pressed, over the conversation, kept inside the pane.
    PlateMenu {
        id: bankMenu

        readonly property var stock: [
            {
                key: "manual",
                detail: "asks before it acts"
            },
            {
                key: "auto",
                detail: "acts, asks when unsure"
            },
            {
                key: "edits",
                detail: "edits files unasked"
            },
            {
                key: "plan",
                detail: "plans, changes nothing"
            }
        ]
        readonly property var commandNames: root.talk.commands.length > 0 ? root.talk.commands : Assistant.stockCommands

        objectName: "bankMenu"
        visible: root.menu !== "" && root.shown
        z: 20
        anchor: root.menu === "model" ? modelKey : root.menu === "effort" ? effortKey : root.menu === "mode" ? modeKey : root.menu === "commands" ? commandKey : null
        title: root.menu === "model" ? (bank.roomy ? "MODEL" : "MODEL AND EFFORT") : root.menu === "effort" ? "EFFORT" : root.menu === "mode" ? "PERMISSION MODE" : root.menu === "commands" ? "COMMANDS" : ""
        items: root.menu === "model" ? Assistant.models.map(m => ({
                    label: m === "" ? "default" : m,
                    detail: m === "" ? ((root.talk.tools ? Config.assistant.codeModel : Config.assistant.model) || "the CLI's own") : "",
                    lit: root.talk.pickModel === m,
                    model: m
                })).concat(bank.roomy ? [] : [
            {
                head: true,
                label: "EFFORT"
            }
        ], bank.roomy ? [] : Assistant.efforts.map(e => ({
                    label: e === "" ? "default" : e,
                    lit: root.talk.effort === e,
                    effort: e
                })), [
            {
                head: true,
                label: "ULTRACODE"
            }
        ], root.talk.tools ? [
            {
                label: "off",
                lit: !root.ultraOn,
                ultra: false
            },
            {
                label: "on",
                detail: root.talk.ultracodeAvailable !== 0 ? "workflows of subagents" : root.talk.ultracode ? "asked for, not to be had here" : "not to be had here",
                lit: root.ultraOn,
                ultra: true
            }
        ] : [
            {
                label: "off",
                detail: "on the claude code tab only",
                lit: true,
                enabled: false
            }
        ]) : root.menu === "effort" ? Assistant.efforts.map(e => ({
                    label: e === "" ? "default" : e,
                    lit: root.talk.effort === e,
                    effort: e
                })) : root.menu === "mode" ? stock.map(m => ({
                    label: m.key,
                    detail: m.detail,
                    lit: root.talk.mode === m.key,
                    mode: m.key
                })) : root.menu === "commands" ? commandNames.map(c => ({
                    label: "/" + c,
                    command: c
                })) : []
        onDismissed: {
            root.menu = "";
            root.engage();
        }
        onPicked: index => {
            const it = items[index];
            if (it.command !== undefined) {
                // into what is being typed, for anything to be added
                entry.text = "/" + it.command + " ";
                entry.cursorPosition = entry.length;
            } else if (it.mode !== undefined) {
                root.talk.setMode(it.mode);
            } else if (it.ultra !== undefined) {
                root.menu = "";
                root.ultra(it.ultra);
                return;
            } else if (it.model !== undefined) {
                root.talk.pickModel = it.model;
                if (root.talk.tools)
                    Assistant.checkUltracode(root.talk.model);
                Assistant.save();
            } else {
                root.talk.effort = it.effort;
                Assistant.save();
            }
            root.menu = "";
            root.engage();
        }
    }

    // The header's more key's plate: the header's other keys (focus mode,
    // on a code tab, and the key to the assistant's other place), a small
    // plate of keys dropped from it, as the reply menu is a plate of keys
    // by the words. From the box, Up and Down (Tab) go from key to key,
    // Enter or Space presses the one ringed, and Escape, the more key
    // again or a press anywhere else put it up: never the plate or the
    // window.
    Item {
        id: headMenu

        // the keys on show, top to bottom, and the one the keyboard is on
        readonly property var keys: [focusKey, popKey].filter(k => k.visible)
        property int current: 0

        function keyPressed(event: var): bool {
            if (!visible || (event.modifiers & Qt.ControlModifier))
                return false;
            const n = keys.length;
            switch (event.key) {
            case Qt.Key_Up:
            case Qt.Key_Backtab:
                current = (current + n - 1) % n;
                break;
            case Qt.Key_Down:
            case Qt.Key_Tab:
                current = (current + 1) % n;
                break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
                if (keys[current])
                    keys[current].clicked();
                break;
            case Qt.Key_Escape:
                root.headOpen = false;
                break;
            default:
                return false;
            }
            return true;
        }

        anchors.fill: parent
        visible: root.headOpen && root.shown
        z: 20
        onVisibleChanged: current = 0
        onKeysChanged: current = Math.min(current, Math.max(0, keys.length - 1))

        // a press anywhere but on the plate puts it up
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: {
                root.headOpen = false;
                root.engage();
            }
            onWheel: wheel => wheel.accepted = true
        }
        Plate {
            id: headPlate

            objectName: "headMenu"
            x: Math.max(0, parent.width - width)
            y: header.height + Tokens.s(6)
            width: headCol.width + Tokens.s(12)
            height: headCol.height + Tokens.s(14)
            color: Colours.plateRaised
            accent: Colours.peach
            cut: Tokens.s(4)

            // (its own presses stop here)
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }
            // the key the keyboard is on
            Rectangle {
                readonly property Item on: headMenu.keys[headMenu.current] ?? null

                objectName: "headMenuRing"
                visible: on !== null
                x: headCol.x - Tokens.s(3)
                y: headCol.y + (on?.y ?? 0) - Tokens.s(3)
                width: headCol.width + Tokens.s(6)
                height: (on?.height ?? 0) + Tokens.s(6)
                color: "transparent"
                border.width: 1
                border.color: Colours.alpha(Colours.peach, 0.7)
            }
            Column {
                id: headCol

                readonly property real wide: Math.max(focusKey.visible ? focusKey.implicitWidth : 0, popKey.implicitWidth)

                x: Tokens.s(6)
                y: Tokens.s(8)
                width: wide
                spacing: Tokens.s(6)

                // focus mode (assistant.focus): a stretch of tool calls
                // as one summary row; a code tab's key only, as only a
                // code tab runs tools. Kept in shell.json, as the
                // setting is.
                Key {
                    id: focusKey

                    objectName: "focusKey"
                    visible: root.talk.tools
                    width: headCol.wide
                    height: Tokens.s(30)
                    cut: Tokens.s(4)
                    strong: true
                    icon: "summarize"
                    iconSize: 15
                    text: "FOCUS MODE"
                    fontSize: Tokens.font.tiny
                    latch: true
                    lit: Config.assistant.focus
                    lamp: Colours.uranium
                    onHoveredChanged: if (hovered)
                        headMenu.current = headMenu.keys.indexOf(focusKey)
                    onClicked: {
                        const on = !Config.assistant.focus;
                        // (at once; the file's change follows and says the same)
                        Config.assistant.focus = on;
                        const why = ShellJson.put("assistant.focus", on);
                        if (why)
                            Toasts.show("Focus mode not saved", why, "error", "error", -1);
                        root.headOpen = false;
                        root.engage();
                    }

                    SetTip {
                        want: focusKey.hovered && !focusKey.pressed
                        text: Config.assistant.focus ? "Focus mode: every tool call again" : "Focus mode: a summary row for each stretch of tool calls"
                    }
                }
                // to its other place: off the plate into a window of its
                // own, or out of the window back onto the plate
                Key {
                    id: popKey

                    objectName: "popKey"
                    width: headCol.wide
                    height: Tokens.s(30)
                    cut: Tokens.s(4)
                    strong: true
                    // (the plate's side of the screen: the left with the bar on the right)
                    icon: !root.windowed ? "open_in_new" : Config.bar.side === "right" ? "dock_to_left" : "dock_to_right"
                    iconSize: 15
                    text: root.windowed ? "ONTO THE PLATE" : "INTO A WINDOW"
                    fontSize: Tokens.font.tiny
                    onHoveredChanged: if (hovered)
                        headMenu.current = headMenu.keys.indexOf(popKey)
                    onClicked: {
                        root.headOpen = false;
                        root.popRequested();
                    }

                    SetTip {
                        want: popKey.hovered && !popKey.pressed
                        text: root.windowed ? "Back onto the plate out of the frame" : "Out into a window of its own"
                    }
                }
            }
        }
    }

    // The agents' plate: the agents Claude has set going in this
    // conversation, those at work first, each with what it is doing and
    // how long it has taken, risen from the AGENTS key over the
    // conversation, which stays on show under it. A row's eye key goes
    // to the call that set the agent going. The key again, Escape or a
    // press anywhere else puts it down.
    Item {
        id: agentPop

        objectName: "agentPop"
        // where the key is, in the plate's space (read again as it
        // opens, or as the pane changes size)
        readonly property point at: {
            visible;
            width;
            height;
            return agentKey.mapToItem(agentPop, 0, 0);
        }
        readonly property real gap: Tokens.s(6)

        anchors.fill: parent
        visible: root.agentsOut && root.shown
        z: 20

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: {
                root.agentsOut = false;
                root.engage();
            }
            onWheel: wheel => wheel.accepted = true
        }
        Item {
            id: agentPlate

            objectName: "agentPlate"
            readonly property real pad: Tokens.s(8)

            width: Math.min(parent.width - Tokens.s(8), Tokens.s(460))
            height: Math.max(Tokens.s(100), Math.min(agentPop.at.y - agentPop.gap - listBox.y, agentList.fullHeight + pad * 2 + Tokens.s(4)))
            x: Math.max(Tokens.s(4), Math.min(parent.width - width - Tokens.s(4), agentPop.at.x))
            y: Math.max(Tokens.s(4), agentPop.at.y - agentPop.gap - height)

            // (its own presses stop here)
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }
            CutBox {
                anchors.fill: parent
                tl: Tokens.s(8)
                br: Tokens.s(8)
                color: Colours.plateRaised
                borderColor: Colours.alpha(Colours.peach, 0.55)
            }
            // the lit strip along the top, and a tick at the foot over
            // the key it rose from
            Rectangle {
                x: Tokens.s(10)
                y: 1
                width: parent.width - Tokens.s(20)
                height: Tokens.s(2)
                color: Colours.peach
            }
            Rectangle {
                x: Math.max(Tokens.s(4), Math.min(parent.width - width - Tokens.s(10), agentPop.at.x - agentPlate.x + agentKey.width / 2 - width / 2))
                y: parent.height - height - 1
                width: Tokens.s(18)
                height: Tokens.s(2)
                color: Colours.alpha(Colours.peach, 0.7)
            }
            Sheet {
                id: agentList

                anchors.margins: agentPlate.pad
                anchors.topMargin: agentPlate.pad + Tokens.s(4)
                own: true
                title: "AGENTS · THIS CONVERSATION"
                empty: "NO AGENTS SET GOING YET"
                pickable: false
                // (made only while it is up)
                items: agentPop.visible ? root.agentRows(root.talk.agents) : []
                onClosed: root.agentsOut = false
                onActed: index => root.openAgent(String(agentList.shown[index]?.ref ?? ""))
            }
        }
    }

    // A picture of the conversation held up larger over the whole pane:
    // a monitor of the board brought up on one feed, its frame the shape
    // of the plates, its name and path under it. Escape (it has the keys
    // while it is up) or a click anywhere puts it down, and nothing else:
    // the window or the plate stays as it was.
    Item {
        id: lightboxView

        objectName: "lightbox"
        anchors.fill: parent
        visible: root.lightbox !== null
        z: 50
        Keys.onEscapePressed: root.closeShot()

        readonly property real pad: Tokens.s(16)
        readonly property real roomW: width - pad * 2 - Tokens.s(12)
        readonly property real roomH: height - pad * 2 - Tokens.s(12) - caption.height - title.height - Tokens.s(16)
        // the picture's own size, or what fits of it
        readonly property real fit: big.implicitWidth > 0 && big.implicitHeight > 0 ? Math.min(1, roomW / big.implicitWidth, roomH / big.implicitHeight) : 1

        Rectangle {
            anchors.fill: parent
            color: Colours.alpha(Colours.base, 0.94)
        }
        MouseArea {
            anchors.fill: parent
            enabled: lightboxView.visible
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            onClicked: {
                Sounds.play("tick");
                root.closeShot();
            }
            onWheel: wheel => wheel.accepted = true
        }
        Column {
            anchors.centerIn: parent
            spacing: Tokens.s(8)

            Item {
                id: title

                width: frame.width
                height: titleWord.implicitHeight

                Txt {
                    id: titleWord

                    text: "FEED · " + String(root.lightbox?.name ?? "").toUpperCase()
                    width: Math.min(implicitWidth, parent.width - closeWord.width - Tokens.s(12))
                    elide: Text.ElideMiddle
                    label: true
                    color: Colours.coolant
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    id: closeWord

                    anchors.right: parent.right
                    text: "ESC · CLOSE"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Item {
                id: frame

                width: Math.max(Tokens.s(160), Math.round(big.implicitWidth * lightboxView.fit) + Tokens.s(12))
                height: Math.max(Tokens.s(100), Math.round(big.implicitHeight * lightboxView.fit) + Tokens.s(12))

                Image {
                    id: big

                    objectName: "lightboxImage"
                    anchors.centerIn: parent
                    width: Math.round(implicitWidth * lightboxView.fit)
                    height: Math.round(implicitHeight * lightboxView.fit)
                    source: lightboxView.visible ? root.fileUrl(String(root.lightbox?.path ?? "")) : ""
                    // (decoded at no more than the pane can show: a
                    // photograph's full size is many times that. No
                    // fillMode: with PreserveAspectFit the decoder takes
                    // sourceSize as a box to fill and blows a small
                    // picture up; without, it only ever scales down.)
                    sourceSize.width: Math.max(1, Math.round(lightboxView.roomW))
                    sourceSize.height: Math.max(1, Math.round(lightboxView.roomH))
                    asynchronous: true
                    cache: false
                    smooth: true
                    mipmap: true
                }
                Txt {
                    visible: big.status === Image.Error
                    anchors.centerIn: parent
                    text: "GONE"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.small
                }
                CutBox {
                    anchors.fill: parent
                    tl: Tokens.s(12)
                    br: Tokens.s(12)
                    color: "transparent"
                    borderColor: Colours.coolant
                    borderWidth: 1
                }
                CornerTicks {
                    atTop: true
                    inset: -Tokens.s(6)
                    color: Colours.alpha(Colours.coolant, 0.6)
                }
            }
            Txt {
                id: caption

                width: frame.width
                text: Assistant.tilde(String(root.lightbox?.path ?? ""))
                elide: Text.ElideMiddle
                color: Colours.engraving
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.tiny
            }
        }
    }
}
