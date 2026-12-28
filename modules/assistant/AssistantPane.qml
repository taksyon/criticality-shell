// modules/assistant/AssistantPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.components
import qs.modules.files
import qs.modules.settings

// The assistant's pane: Claude (services/Assistant.qml, through the Claude
// Code CLI and its sign-in), as the plate out of the frame shows it
// (AssistantPlate.qml) and the window of its own does (AssistantWindow.qml).
// This lays its parts out, each a file beside it (TalkHeader, PaneTabs,
// Conversation, PaneSheets, PaneFoot, and what comes up over them; in a
// wide window, the desk's: SideColumn or SideRail, DeskBar, WorkColumn);
// what they share, the tab on show, what is open and what the keys do, is its
// base type's (PaneState), and each is handed it as `pane`.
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
//                 named in the folder's own colour on every tab in it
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
// attachments (words as words). Either side of the tabs are square keys:
// the editor's on the left, the past conversations and a new one on the
// right. The header has, on the plate, the lock left of its name, and on
// the right a more key, whose small plate of keys (`headOpen`, Ctrl+O) has the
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
// (`low`), so most of the height is still for the conversation: the row of
// keys is a menu there, behind one key by the box (LowMenu, Ctrl+M).
//
// THE DESK (`desk`, a window wide enough: AssistantWindow). The narrow
// layout is a phone's; made wide, its keys stretch and its lists are
// behind keys. The desk has them out: the tabs, the past conversations by
// day and the plan's use in a column at the left (Ctrl+B folds it to a
// rail), the conversation and the box in one column in the middle, its keys
// in it at their own width, and at the right what is under way. The parts
// both have (the conversation, the box, the lists) are the same items,
// placed by each layout: going from one to the other keeps what is typed,
// what is selected and the place read.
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
// a reply from any part of it to any other (Markdown), your own messages
// in themselves (a TextEdit that can't be typed in), the
// rest (times, a tool's row, the panel's notes, what leave is asked for,
// the status line, queued messages, an agent's line, a workflow's) through
// `Pick`. Not the legends: the header, the keys, the lists you pick from.
// A file or a picture dragged onto the pane is attached to the next
// message, and an attachment's name is changed by a click on it. The pane
// opens on the tab last on show (Assistant.lastTab). The faces and sizes
// of messages, code, commands and summaries are the config's
// (assistant.messageFont, ...).
PaneState {
    id: root

    entry: foot.entry
    view: listBox.view
    lightboxView: lightboxView

    onShownChanged: {
        // Its rows are let go as it hides and made anew as it shows: what
        // pointed into them goes, and the view goes where its tab was last
        // read, here or in the other place (at the end if it was there, as
        // a reply grows meanwhile).
        if (!shown) {
            chosenEdit = null;
            chosenRow = -1;
            choosing = false;
            chooseWait.stop();
        } else {
            listBox.view.back();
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
            listBox.view.back();
            Assistant.present(root, true);
            takeOver();
            Assistant.onTab(tab);
        }
    }

    // what is typed, handed to the other place as the assistant goes there
    // (takeDraft: and gone from here)
    function draft(): string {
        return foot.entry.text;
    }
    function takeDraft(): string {
        const t = foot.entry.text;
        foot.entry.clear();
        return t;
    }
    // and what is typed on the tabs not on show, by tab
    function otherDrafts(): var {
        const out = {};
        for (const k of Object.keys(drafts))
            if (k !== tab && drafts[k] !== "")
                out[k] = drafts[k];
        return out;
    }
    function takeOtherDrafts(): var {
        const out = otherDrafts();
        drafts = {};
        return out;
    }
    function after(said: string, more: string): string {
        return said + (said !== "" && !/\s$/.test(said) ? " " : "") + more;
    }
    // the place the conversation is read at is this pane's own, for the
    // other place to be handed (another pane may have moved since)
    function noteReading(): void {
        listBox.view.note();
    }
    // handed over from the other place: its tab, what was typed there, on
    // it and on the others, which goes after what is typed here, and where
    // it was being read
    function takeOver(): void {
        const h = Assistant.handover;
        if (!h || h.to !== place || !shown)
            return;
        Assistant.handover = null;
        if (Assistant.tabFor(h.tab) !== "")
            tab = Assistant.tabFor(h.tab);
        const put = text => {
            foot.entry.insert(foot.entry.length, after(foot.entry.text, text).slice(foot.entry.length));
            foot.entry.cursorPosition = foot.entry.length;
        };
        if (h.text !== "")
            put(h.text);
        for (const k of Object.keys(h.others ?? {}))
            if (k === tab)
                put(h.others[k]);
            else if (Assistant.openTabs.includes(k))
                drafts[k] = after(drafts[k] ?? "", h.others[k]);
        listBox.view.goTo(h.reading ?? null);
    }

    onTabChanged: {
        sheet = "";
        shutKeys();
        headOpen = false;
        lightbox = null;
        confirming = "";
        // (`talk` may not have followed `tab` yet)
        if (Assistant.channel(tab).tools)
            codeTab = tab;
        // (once the pane is made)
        if (draftTab !== "")
            listBox.view.back();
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
        if (namingTab !== "" && !open.includes(namingTab)) {
            namingTab = "";
            if (side.focus)
                focusEntry();
        }
    }
    readonly property var openTabs: Assistant.openTabs
    onOpenTabsChanged: Qt.callLater(stayOnOpenTab)
    Connections {
        target: Assistant

        function onLoadedChanged(): void {
            root.stayOnOpenTab();
        }
    }
    // What is typed is each tab's own: going to the other tab puts this
    // one's words by and brings back what was left there. `draftTab` is
    // the tab the box's words belong to ("" until the pane is made).
    property var drafts: ({})
    property string draftTab: ""

    function turnDraft(): void {
        if (draftTab === "" || draftTab === tab)
            return;
        drafts[draftTab] = foot.entry.text;
        draftTab = tab;
        foot.entry.text = drafts[tab] ?? "";
        foot.entry.cursorPosition = foot.entry.length;
    }
    // What comes back with the window after a restart of the shell
    // (AppWindow.shows): the words typed on each tab, back in its box and
    // not sent. Not what is attached to them, which is held in memory only.
    readonly property int mostDraft: 256 * 1024
    function leaves(): var {
        const all = {};
        if (draftTab === "")
            return {};
        const here = foot.entry.text;
        for (const k of Object.keys(drafts))
            if (k !== draftTab && drafts[k])
                all[k] = drafts[k];
        if (here !== "")
            all[draftTab] = here;
        return Object.values(all).reduce((n, t) => n + t.length, 0) > mostDraft ? {
            long: true
        } : {
            drafts: all
        };
    }
    // (a tab closed since loses its own: stayOnOpenTab)
    function takes(c: var): void {
        const all = c.drafts ?? {};
        for (const k of Object.keys(all)) {
            const words = String(all[k] ?? "");
            if (k !== draftTab) {
                drafts[k] = words;
                continue;
            }
            // (typed since, or handed over from the plate: after these)
            const since = foot.entry.text;
            foot.entry.text = since === "" ? words : words + (/\s$/.test(words) ? "" : " ") + since;
            foot.entry.cursorPosition = foot.entry.length;
        }
        if (c.long === true)
            Toasts.show("Draft not kept", `What was typed to Claude and not sent was over ${mostDraft / 1024} KiB, more than is kept over a restart of the shell.`, "edit_off", "warn", -1);
    }
    // this tab's reply is on show: it is no longer new (cleared after
    // this binding has settled, not inside it)
    readonly property bool sees: root.inView && root.listed === "" && root.talk.unseen
    onSeesChanged: if (sees)
        Qt.callLater(root.seen)

    function seen(): void {
        if (root.sees)
            root.talk.unseen = false;
    }
    // the tab whose conversation is on show, for the notifications (none
    // for a tab in view)
    readonly property string looking: inView && listed === "" ? tab : ""
    onLookingChanged: Assistant.look(root, looking)
    Component.onDestruction: {
        Assistant.look(root, "");
        Assistant.present(root, false);
    }

    Connections {
        target: Assistant
        enabled: root.shown

        // (to the one last given the keyboard, of the plate and the window)
        function onPasteText(): void {
            if (Assistant.isFront(root))
                foot.entry.paste();
        }
        function onPointTo(key: string, row: int): void {
            if (key === root.tab)
                Qt.callLater(root.bringIn, row);
        }
        function onDictated(text: string): void {
            if (!Assistant.isFront(root))
                return;
            const gap = foot.entry.cursorPosition > 0 && !/\s$/.test(foot.entry.text.slice(0, foot.entry.cursorPosition)) ? " " : "";
            foot.entry.insert(foot.entry.cursorPosition, gap + text);
            root.engage();
        }
        function onHandoverChanged(): void {
            root.takeOver();
        }
    }

    // the keys to the box, without a word to anyone (a plate put back out
    // as it was)
    function focusEntry(): void {
        foot.entry.forceActiveFocus();
    }

    // ---- the desk's columns (PaneState `desk`) ----
    readonly property real seam: Tokens.s(18)
    readonly property real sideWidth: !desk ? 0 : sideOpen ? Tokens.s(250) : Tokens.s(44)
    readonly property real workWidth: workRoom ? Tokens.s(286) : 0
    // the middle, the conversation's
    readonly property real midX: desk ? sideWidth + seam : 0
    readonly property real midWidth: width - midX - (workWidth > 0 ? workWidth + seam : 0)
    // The box to type in is as wide as the words over it (TalkView's
    // column, reckoned from the live width: the words' own is held while
    // the window is resized)
    readonly property real gutter: Tokens.s(Math.max(0, Config.assistant.margin))
    readonly property real wordsRoom: midWidth - gutter - Math.max(gutter, Tokens.s(8))
    readonly property real wordsWidth: Math.max(Tokens.s(120), Math.min(wordsRoom, Config.assistant.measure > 0 ? Tokens.s(Config.assistant.measure) : wordsRoom))

    Loader {
        id: side

        active: root.desk
        width: root.sideWidth
        height: parent.height
        sourceComponent: root.sideOpen ? sideColumn : sideRail
        // The keyboard was in the column that went (its search line, a
        // tab's name), and is with nobody now: to the box. (Asked by
        // `focus`, which the loader keeps as what had it goes.)
        onItemChanged: {
            if (root.namingTab !== "" && root.namingText === Assistant.channel(root.namingTab).name)
                root.namingTab = "";
            if (focus)
                root.focusEntry();
        }
    }
    Component {
        id: sideColumn

        SideColumn {
            pane: root
        }
    }
    Component {
        id: sideRail

        SideRail {
            pane: root
        }
    }
    Loader {
        active: root.workShown
        x: root.width - width
        width: root.workWidth
        height: parent.height
        sourceComponent: WorkColumn {
            pane: root
        }
    }
    Loader {
        id: deskBar

        active: root.desk
        x: root.midX
        width: root.midWidth
        height: Tokens.s(28)
        sourceComponent: DeskBar {
            pane: root
        }
    }

    // ---- the header and the tabs, where there is no desk ----
    TalkHeader {
        id: header

        pane: root
        tabs: tabs
        visible: !root.desk
    }
    PaneTabs {
        id: tabs

        pane: root
        header: header
        visible: !root.desk
    }

    // what has been said
    Conversation {
        id: listBox

        pane: root
        x: root.midX
        y: (root.desk ? deskBar.height : tabs.y + tabs.height) + (root.low ? Tokens.s(8) : Tokens.s(12))
        width: root.midWidth
        height: Math.max(0, foot.y - y - (root.low ? Tokens.s(6) : Tokens.s(10)))
    }

    // the lists that stand in for it
    PaneSheets {
        pane: root
        x: listBox.x
        y: listBox.y
        width: listBox.width
        height: listBox.height
    }

    // leave asked, the status line and what is being typed
    PaneFoot {
        id: foot

        pane: root
        bankMenu: bankMenu
        headMenu: headMenu
        lowMenu: lowMenu
        x: root.desk ? root.midX + root.gutter + Math.round((root.wordsRoom - root.wordsWidth) / 2) : 0
        width: root.desk ? root.wordsWidth : root.width
    }

    // what was asked beside the conversation, over its foot (/btw)
    AsidePlate {
        pane: root
        box: listBox
        foot: foot
    }

    // over it all
    DropZone {
        pane: root
        box: listBox
    }
    BankMenu {
        id: bankMenu

        pane: root
        bank: foot.bank
    }
    // the same for a low pane, with the keys themselves
    LowMenu {
        id: lowMenu

        pane: root
        key: foot.menuKey
        composer: foot.composer
        ceiling: listBox.y
    }
    HeadMenu {
        id: headMenu

        pane: root
        header: root.desk ? deskBar : header
    }
    AgentPlate {
        pane: root
        key: foot.bank.agentKey
        box: listBox
    }
    // on a link in what is said, and the list its Open with… brings up
    // (made while it is up: it is every application there is)
    onLinkAsked: (link, words, at) => {
        const p = words.mapToItem(root, at.x, at.y);
        linkMenu.show(link, p.x, p.y);
    }
    LinkMenu {
        id: linkMenu

        pane: root
        onOpenWith: (what, dir) => {
            openWith.active = true;
            openWith.item.show(what, dir);
        }
        // (a menu gives the keys back to nobody)
        onClosed: if (root.shown && !openWith.active)
            root.engage()
    }
    function openWithDone(): void {
        openWith.active = false;
        if (shown)
            engage();
    }
    Loader {
        id: openWith

        anchors.fill: parent
        z: 20
        active: false
        sourceComponent: OpenWith {
            objectName: "linkOpenWith"
            onClosed: Qt.callLater(root.openWithDone)
        }

        // (it goes with the conversation it was asked in)
        Connections {
            target: root

            function onShownChanged(): void {
                openWith.item?.close();
            }
            function onTabChanged(): void {
                openWith.item?.close();
            }
        }
    }
    Lightbox {
        id: lightboxView

        pane: root
    }
}
