// modules/assistant/PaneState.qml
import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components

// What the assistant's pane is at, and what its keys do, with nothing
// drawn: the tab on show, the list, menu or plate that is up, focus mode's
// folds, the folder and file lists, the words selected and what is asked
// before it is done. How it says things is its base type's (PaneWords).
// AssistantPane.qml is this with its parts laid out in it, and each part
// (TalkHeader, Conversation, PaneFoot ...) is handed it as `pane`.
PaneWords {
    id: root

    // where it stands: "plate" (out of the frame) or "window"
    property string place: "plate"
    readonly property bool windowed: place === "window"
    // A low pane (a window tiled with another over or under it, the column
    // over the editor): what stands round the conversation draws in, so
    // most of the height is still for reading. The tabs go up into the
    // header where they fit beside its keys (`tabs.inHead`), the keys and
    // the gaps are shorter, the workflows have one line, and the bank of
    // keys is a menu by the box (LowMenu). Judged by the pane's own height
    // alone, which nothing in it changes.
    readonly property bool low: height > 0 && !tall.over
    readonly property Latch tall: Latch {
        value: root.height
        at: Tokens.s(568)
        slack: Tokens.s(8)
    }
    // A wide window (AssistantWindow says; never the plate): laid out as a
    // desk. A column at the left has the tabs, the past conversations and
    // how much of the plan is used (SideColumn; a rail of keys, SideRail,
    // folded or where the column would leave the conversation too little),
    // the conversation is in the middle under a strip of its own (DeskBar),
    // the box to type in is one piece with its keys in it (Composer), and
    // wider still, a column at the right has what is under way (WorkColumn).
    property bool desk: false
    readonly property bool sideOpen: desk && Assistant.deskSide && sideFits.over
    readonly property Latch sideFits: Latch {
        value: root.width
        at: Tokens.s(770)
        slack: Tokens.s(20)
    }
    readonly property Latch workFits: Latch {
        value: root.width
        at: Tokens.s(1180)
        slack: Tokens.s(30)
    }
    // the right column has its place (kept on the CLAUDE tab too, which has
    // no tools and nothing under way: the conversation stays where it is
    // from tab to tab), and what is under way is in it
    readonly property bool workRoom: desk && Assistant.deskWork && workFits.over
    readonly property bool workShown: workRoom && talk.tools
    // folded away by its key, where it would have its place: the strip over
    // the conversation has the key that brings it back (DeskBar)
    readonly property bool workFolded: desk && !Assistant.deskWork && workFits.over && talk.tools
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
    // the slash commands, and what is made of one typed
    readonly property SlashCommands slash: SlashCommands {
        pane: root
    }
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
    signal linkAsked(string link, Item words, point at)

    // a tab's key: "chat", "code", "codeb" ... (Assistant.pool)
    property string tab: "chat"
    readonly property var talk: Assistant.channel(tab)
    readonly property bool ready: talk.ready
    // What Codex or the model server has is asked as a tab with it comes on
    // show, and again as where it is asked changes under one (for claude
    // nothing is)
    readonly property string engineAsk: shown ? Assistant.engineAsk(talk.engine) : ""
    onEngineAskChanged: if (engineAsk !== "")
        Assistant.askEngine(talk.engine)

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
        if (!root.focusing || root.talk.replaying || root.talk.filling || !root.shown)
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
    // The boxes of task lists ticked in Claude's replies, {box: on} by the
    // reply as above. For the eye alone: the reply is as it was said, and
    // Claude is told nothing.
    property var ticks: ({})

    function tick(key: string, box: int, on: bool): void {
        root.ticks = Object.assign({}, root.ticks, {
            [key]: Object.assign({}, root.ticks[key], {
                [box]: on
            })
        });
    }
    // the Claude Code tab last on show here: the second key of the tab
    // row names it, and goes to it from the chat tab
    property string codeTab: "code"
    // a list in the conversation's place: "" | history | files | tabs |
    // folder | pass
    property string sheet: ""
    // that list as it stands there (in a low pane the files are a page of
    // the menu, and the conversation stays on show)
    readonly property string listed: low && sheet === "files" ? "" : sheet
    // the history on show, by whose it is (the code tabs' is one): Claude
    // Code's own past conversations are looked for again, each time and
    // only then (Assistant.lookOutside)
    readonly property string pastOf: (shown && sheet === "history") || (sideOpen && inView) ? talk.shelf.key + " " + talk.engine : ""
    onPastOfChanged: if (pastOf !== "")
        talk.lookOutside()
    // whose they are headed as: CLAUDE CODE, unless another engine's are in
    // the same list, or its tabs beside this one
    readonly property string pastOwner: (talk.tools ? codeTabs : [talk]).every(c => c.engine === "claude") && !talk.shelf.archive.some(a => Assistant.engineOf(a.engine) !== "claude") ? (talk.tools ? "CLAUDE CODE" : "CLAUDE") : talk.tools ? "CODE TABS" : "CHAT"
    // Ctrl+H with the left column open: its search line has the history
    signal searchAsked
    // a menu rising from its key in the bank, over the conversation:
    // "" | model | effort | mode | commands (one PlateMenu, `bankMenu`; a
    // page of the low pane's menu there)
    property string menu: ""
    // the left column folded to its rail, or out again (Ctrl+B; not where
    // it has no room)
    function foldSide(): void {
        if (sideFits.over)
            Assistant.foldDesk("side", Assistant.deskSide);
        engage();
    }
    // A low pane's keys are behind one by the box, whose menu rises over the
    // conversation: `bankOut`, its first page, the keys; else the page of
    // one of them, which is the menu, list or plate that key brings up in a
    // taller pane (so that a pane made taller or lower keeps it).
    property bool bankOut: false
    readonly property string keysPage: !low ? "" : menu !== "" ? menu : sheet === "files" ? "files" : agentsOut ? "agents" : ""
    readonly property bool keysUp: low && (bankOut || keysPage !== "")
    onLowChanged: if (!low)
        bankOut = false

    function toggleKeys(): void {
        const up = keysUp;
        shutKeys();
        if (!up) {
            headOpen = false;
            bankOut = true;
        }
        engage();
    }
    // back to the first page (never down between the two: the menu knows
    // which key it came back from)
    function backKeys(): void {
        bankOut = low;
        shutPage();
    }
    function shutKeys(): void {
        bankOut = false;
        shutPage();
    }
    function shutPage(): void {
        menu = "";
        agentsOut = false;
        if (sheet === "files")
            sheet = "";
    }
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
    // to a tab, at its conversation's end (a press on it)
    function goToTab(key: string): void {
        if (key === "")
            return;
        tab = key;
        sheet = "";
        view.stick = true;
        engage();
    }
    // a new conversation on this tab; this one goes to the past ones
    function startAfresh(): void {
        talk.reset();
        sheet = "";
        engage();
    }
    // the Claude Code tabs open, and the tabs list's rows: one a tab, with
    // what it is doing, its folder in the folder's own colour (the same on
    // every tab that works there; then, in amber, a warning with another in
    // a different folder of the same git repository) and its first message, a pencil to give it a name of your own (emptied, its number
    // again) and a key to pick its folder; then NEW CLAUDE CODE TAB while
    // there is room
    readonly property var codeTabs: Assistant.channels.filter(c => c.tools && c.opened)
    readonly property var tabRows: codeTabs.map(c => ({
                key: c.key,
                label: c.title,
                detail: c.ask !== null ? "ASKS LEAVE" : c.busy ? "WORKING" : c.lingering ? "AGENTS AT WORK" : c.unseen ? "NEW MESSAGE" : "",
                place: Assistant.tilde(c.directory),
                placeInk: Assistant.folderInk(c),
                note: (c.neighbours.length === 0 ? [] : [root.neighbourWords(c)]).concat(root.firstWords(c) !== "" ? [root.firstWords(c)] : []).join(" · "),
                warn: c.neighbours.length > 0,
                icon: "terminal",
                act: "folder_open",
                actTip: "Pick the folder " + c.name + " works in",
                rename: c.name,
                renameTip: "Name this tab (emptied: " + c.ownName + " again)",
                lit: c.key === root.tab,
                kept: c.key === "code"
            })).concat(codeTabs.length < Assistant.pool.length ? [
        {
            label: Assistant.newTabWords,
            icon: "add",
            kept: true,
            add: true
        }
    ] : [])

    function neighbourWords(c: var): string {
        return "SAME REPOSITORY AS " + (c.neighbours.length === 1 ? c.neighbours[0].title : c.neighbours.length + " OTHER TABS");
    }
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
    // the tab whose name is being typed over on the desk's column (SideTab)
    property string namingTab: ""
    // and what is typed of it so far, or null before its field is there:
    // the column may go away under it, and come back
    property var namingText: null
    function beginName(key: string): void {
        engage();
        namingText = null;
        namingTab = key;
    }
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
    // (on a desk the tabs are on show anyway: the conversation is back)
    readonly property string folderBack: desk ? "" : "tabs"
    property string folderDir: ""
    // as `ls` gives them (by the language set, which mostly passes over
    // case, dots and dashes, and takes 10 before 9), or by name, whichever
    // was picked last (Assistant.foldersByName)
    property var foldersListed: []
    readonly property var folderList: Assistant.foldersByName ? foldersListed.slice().sort(byName) : foldersListed
    property string folderSaid: ""

    // Two names in natural order, whatever their case: the numbers in them
    // by what they come to. Hidden ones first, together, as in the file
    // manager.
    function byName(a: string, b: string): int {
        const hidden = (b.startsWith(".") ? 1 : 0) - (a.startsWith(".") ? 1 : 0);
        if (hidden !== 0)
            return hidden;
        const parts = n => n.toLowerCase().match(/\d+|\D+/g) ?? [];
        const x = parts(a), y = parts(b);
        for (let i = 0; i < Math.min(x.length, y.length); i++) {
            const c = /^\d/.test(x[i]) && /^\d/.test(y[i]) ? Number(x[i]) - Number(y[i]) : x[i].localeCompare(y[i]);
            if (c !== 0)
                return c < 0 ? -1 : 1;
        }
        return x.length - y.length || (a < b ? -1 : a > b ? 1 : 0);
    }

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
        foldersListed = [];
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
        sheet = folderBack;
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
                sheet = folderBack;
            else
                folderSaid = said;
        });
    }
    function askFiles(): void {
        const talk = root.talk;
        shutKeys();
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
            onStreamFinished: root.foldersListed = text.split("\n").filter(n => n.endsWith("/")).map(n => n.slice(0, -1))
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
            label: Assistant.newTabWords,
            icon: "add",
            add: true
        }
    ] : [])

    // the reply words were selected in last (its Markdown, which has them as
    // `selectedText`), and its row
    property Item chosenEdit: null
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
    function chose(words: Item, row: int): void {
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
    function chosenWords(): string {
        return chosenEdit === null ? "" : chosenEdit.selectedText;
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
        view.bring(row);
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

    // the side question's card is up (/btw, AsidePlate)
    readonly property bool asideOut: root.talk.aside.shown && sheet === ""

    // /btw: the question asked beside the conversation, whatever is under
    // way in it; with none, the last one's card again. Whether the words
    // are done with (the box keeps them otherwise).
    function askAside(question: string): bool {
        sheet = "";
        headOpen = false;
        shutKeys();
        return question.trim() === "" ? root.talk.aside.recall() : root.talk.aside.ask(question);
    }

    function toggleSheet(name: string): void {
        sheet = sheet === name ? "" : name;
        if (name !== "files")
            bankOut = false;
        headOpen = false;
        agentsOut = false;
        if (sheet === "files")
            browse(browseDir || root.talk.directory);
        now = Date.now();
        engage();
    }
    function toggleMenu(name: string): void {
        showMenu(menu === name ? "" : name);
    }
    function showMenu(name: string): void {
        menu = name;
        headOpen = false;
        agentsOut = false;
        if (menu !== "")
            sheet = "";
        if (menu === "model" && talk.tools && talk.engine === "claude")
            Assistant.checkUltracode(talk.model);
        if (menu === "model")
            Assistant.askEngine(talk.engine);
        engage();
    }

    // a model or an effort picked, on its menu or by its command
    function pick(what: string, to: string): void {
        if (what === "model") {
            talk.setModel(to);
            if (talk.tools && talk.engine === "claude")
                Assistant.checkUltracode(talk.model);
        } else {
            talk.effort = to;
            Assistant.save();
        }
    }

    // Another engine for the tab, from the model menu or by /engine: what
    // was said on it goes to the past ones. Not taken (the tab at work, a
    // word that is none): why, on the conversation.
    function pickEngine(to: string): bool {
        const had = talk.engine !== to && talk.log.count > 0;
        const said = talk.setEngine(to);
        if (said !== "set") {
            talk.add("note", said);
            Sounds.play("lockout");
            return false;
        }
        if (had)
            view.stick = true;
        return true;
    }

    // focus mode on or off, kept in shell.json as the setting is
    function toggleFocus(): void {
        const on = !Config.assistant.focus;
        // (at once; the file's change follows and says the same)
        Config.assistant.focus = on;
        const why = ShellJson.put("assistant.focus", on);
        if (why)
            Toasts.show("Focus mode not saved", why, "error", "error", -1);
        engage();
    }

    // The header's more key: its plate down, or back up. One plate at a
    // time: the bank's menu and the agents' go.
    function toggleHead(): void {
        headOpen = !headOpen;
        shutKeys();
        engage();
    }
    // The AGENTS key: the agents' plate up over the conversation, or
    // down again. The conversation is what it stands over: a list in its
    // place goes. On a desk wide enough for the column that has them, the
    // key brings that out, or shows where in it they are: it never puts it
    // away (foldWork, the column's own key, does), for pressed to see the
    // agents it took them off the screen.
    function toggleAgents(): void {
        if (desk && workFits.over) {
            if (!Assistant.deskWork)
                Assistant.foldDesk("work", false);
            menu = "";
            agentsAsked();
            engage();
            return;
        }
        agentsOut = !agentsOut;
        menu = "";
        headOpen = false;
        if (agentsOut)
            sheet = "";
        now = Date.now();
        engage();
    }
    // the AGENTS key was pressed with the column out: it goes to them
    signal agentsAsked
    // the column's own fold key, and the key that stands for it folded
    function foldWork(): void {
        Assistant.foldDesk("work", Assistant.deskWork);
        menu = "";
        engage();
    }
    // an agent's key on that plate: the conversation goes to the call
    // that set it going, and the plate down to show it
    function openAgent(ref: string): bool {
        const l = talk.log;
        for (let i = l.count - 1; i >= 0; i--) {
            const r = l.get(i);
            if (r.role === "tool" && r.ref === ref) {
                shutKeys();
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
        running: root.talk.agentsRunning > 0 && root.shown && (root.agentsOut || root.workflows.length > 0 || (root.workShown && root.inView))
        interval: 1000
        repeat: true
        onTriggered: root.now = Date.now()
    }

    // the workflows at work on this tab, oldest first: a line each in the
    // foot, with how far it has got and about how long it has left
    readonly property var workflows: root.talk.workflowsRunning
    onWorkflowsChanged: now = Date.now()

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

    function openShot(shot: var): void {
        shutKeys();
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
            Assistant.check(talk.engine);
            return;
        }
        const btw = entry.text.match(/^\s*\/btw(?:\s+([\s\S]*))?$/);
        if (btw) {
            if (askAside(btw[1] ?? ""))
                entry.clear();
            return;
        }
        // (/engine, /model and /effort: nothing goes to Claude)
        const ran = slash.run(entry.text);
        if (ran !== "") {
            if (ran === "done")
                entry.clear();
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
    function tapped(words: Item): void {
        if (words.selectedText === "")
            engage();
    }
}
