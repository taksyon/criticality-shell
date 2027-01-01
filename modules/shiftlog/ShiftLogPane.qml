// modules/shiftlog/ShiftLogPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE SHIFT LOG: the operator's logbook and the work orders
// (services/ShiftLog). Under the header, three tabs, one shown at a time
// across the window: WORK ORDERS (the cards, and what hangs a new one),
// LOG and NOTES.
//   - The LOG: a page a day, each note under the time it was
//     made. PREV and NEXT turn the page, TODAY goes back to now, CALENDAR
//     opens the shift calendar on the same day. Type on the line at the
//     top and Enter to write; a note starting with a time ("06:40 …")
//     is stamped with it, which is how a missed note goes in late. Click a
//     note (or its pencil) to change it (emptied, it goes); the cross
//     takes it out. A time typed at the front of a line shows in cyan
//     while it is one the note will be stamped with. Under the notes (or
//     beside them, where there is width for two columns) the day at a
//     glance on a strip of 24 hours (DayGlance), and the system journal
//     live, or a past day's orders and trips (DayFeed). A press on a mark
//     of the strip shows its note, its order's card or the alarm history.
//   - NOTES: one page of free-form text,
//     not dated, down to the window's foot, shown rendered as Markdown; the EDIT key in its title
//     bar makes it the text to type in (written to its file as you type)
//     until it is pressed again, or Escape.
//   - The WORK ORDERS tab: what hangs a new one, and its search at the
//     right of the tabs' row. Under them, on this tab alone, across
//     the window, the to-dos hung as tag-out cards. In
//     a window standing up they are one to a row, the most pressing first
//     and, among equals, the newest; in one lying down they hang in groups
//     by urgency, one group under another, each a heading across the page
//     and its cards in rows under it, its cleared cards last. A
//     card has a
//     title and, under it, a description if it was given one, laid out as
//     Markdown (a long one shut on its first lines, SHOW ALL opening it);
//     its pencil key (or a click on the title) opens it to change the two and its
//     priority: Enter in the title or Ctrl+Enter in the description
//     saves, Escape leaves it as it was. A new one is hung from the title
//     box over the cards (Enter, or the HANG key beside it, lit once
//     there is a title), with the description box under it
//     (Ctrl+Enter there hangs it too; Tab goes between them). CLEAR TAG closes one and stamps
//     when; a cleared card can be hung again, or held to scrap it (its
//     words go to the archive), and its REPORT key opens what was done and how long it hung
//     (from hung to cleared), with a pencil to write that summary. A hanging card has a small SCRAP of its own, held too, for
//     one hung by mistake.
// Over the cards, TAGS and OVERVIEW: the overview has every order as a
// line, in groups by what its title is about (its start before the
// first ":", or the groups set in shiftlog.groups), a click on a group's
// heading folding it shut, a click on a line showing its card.
// From the launcher, `:log fixed the dongle` writes a note on today's
// page and `:wo replace the fan` hangs a card (`:wo --urgent replace the
// fan` an urgent one). `:wo --search fan` lists the open orders that hold
// the words (or an order by its id's start, a cleared one too); Enter on
// one brings this window up with its card in view, lit.
//
// A card carries pictures (screenshots): its picture key puts the
// clipboard's on it, and the darkroom's WORK ORDER key brings a shot here
// in hand, shown over the cards until a card's picture key (amber then),
// or a new order, takes it. A
// click on a picture opens it; its corner mark, held, takes it off. Its
// paper clip puts any file on it, from the file picker: a picture among
// the pictures, another in a row of its own under them (EnclosureRow).
//
// With shiftlog.syncFolder or shiftlog.sync set, the header's SYNC key
// carries the work orders to and from the other machines' files in that
// folder, or that file in a git checkout (ShiftLog.sync), its legend how
// the last sync went and why not under the title.
//
// The header's ARCHIVE key brings a page up over all of it: the words of
// the orders scrapped (ArchiveSheet).
//
// Ctrl+Z takes back the last change made here by hand, on whichever tab it
// was, and shows what it changed; Ctrl+Shift+Z makes it again
// (services/ShiftUndo). What is typed in a box is the box's own to take
// back, while that is what was done last.
//
// It opens on WORK ORDERS, unless it was opened for a day (the LOG) or
// the notes (ShiftLog.show).
//
// The whole of it is one page that scrolls: the header, the tabs and, on
// WORK ORDERS, every card. The log and the notes fill the window to its
// foot, each with a scroll of its own, and the page scrolls there only in
// a window too low for their least heights. The page is a list of the rack's rows (WorkOrderRows, in
// C++), the rest kept where its header is: only the cards near the view
// are made.
//   crit-shell ipc call shiftlog toggle | open | close | today | day <day>
Item {
    id: win

    // Escape with nothing of the pane's own left to back out of. No
    // window acts on it: Escape does not shut a window.
    signal dismissed

    // when something was last typed in a box that waits for a new order, an
    // entry or a search, ms
    property real typedAt: 0
    // Ctrl+Z and Ctrl+Shift+Z, pressed with the keys on `box` (null: on
    // none). A box always has them, with nothing in it to take back too, so
    // each asks here first: false leaves them to it.
    function stepKey(e: var, box: var): bool {
        if (e.key !== Qt.Key_Z || !(e.modifiers & Qt.ControlModifier) || e.modifiers & (Qt.AltModifier | Qt.MetaModifier) || ShiftArchive.up)
            return false;
        const back = !(e.modifiers & Qt.ShiftModifier);
        if (box && (back ? box.canUndo && typedAt > ShiftLog.steps.last : box.canRedo))
            return false;
        e.accepted = true;
        takeStep(back);
        return true;
    }
    function takeStep(back: bool): void {
        const step = ShiftLog.steps.go(back);
        if (!step)
            return;
        if (step.why !== "") {
            Toasts.show(back ? "Not undone" : "Not redone", step.what + " (" + step.why + ")", back ? "undo" : "redo", "warn", -1, "app:shiftlog");
            return;
        }
        Toasts.show(back ? "Undone" : "Redone", step.what, back ? "undo" : "redo", "ok", 2500);
        // what it changed, on show (an order that is not in the log now
        // has nothing to show)
        const leaf = ShiftLog.leaf;
        if (step.kind === "pad")
            ShiftLog.leaf = "notes";
        else if (step.kind === "note") {
            editing = "";
            ShiftLog.page = step.day;
            ShiftLog.leaf = "log";
            Qt.callLater(win.showNote, step.id);
        } else if (ShiftLog.orders.some(o => o.id === step.id)) {
            gently = true;
            ShiftLog.sought = "";
            ShiftLog.sought = step.id;
        }
        // (the box that had the keys went with its tab)
        if (ShiftLog.leaf !== leaf)
            still.forceActiveFocus();
    }
    Keys.onPressed: e => win.stepKey(e, null)

    readonly property date pageDate: ShiftLog.day(ShiftLog.page)
    readonly property bool onToday: ShiftLog.page === ShiftLog.key(Time.now)
    readonly property var notes: ShiftLog.entries(ShiftLog.page)
    // The rack's rows: the orders searched, sorted, in their groups and
    // cut into rows of cards (or of the overview's lines) in C++, so the
    // page is a list that makes only the rows near the view, and a change
    // to one order changes only its row.
    WorkOrderRows {
        id: rows

        orders: ShiftLog.orders
        priorities: ShiftLog.priorities
        words: win.searching ? win.words : ""
        view: win.rackTab
        grouped: win.grouped
        // (the overview's lines two to a row at most)
        columns: win.rackTab === "overview" ? Math.min(win.rackColumns, 2) : win.rackColumns
        groups: Config.shiftlog.groups
        folded: ShiftLog.folded
    }
    // what the rack holds (every card, as sorted, the search's words
    // kept), and the overview's groups [{ name, orders }]: asked, never
    // bound (the checks read them)
    function shown(): var {
        return rows.shown();
    }
    function overviewGroups(): var {
        return rows.overview();
    }
    // the rows made now if a change waits for them (they are made a moment
    // after it): the checks time a change with its rows
    function settle(): void {
        rows.rowOf("");
    }
    // the search has words
    readonly property bool finding: searching && words.trim() !== ""
    // what a card shows while its row is between two orders
    readonly property var blank: ({
            id: "",
            title: "",
            description: "",
            priority: "normal",
            estimate: "",
            spent: "",
            open: true,
            created: 0,
            closed: 0,
            summary: "",
            shots: [],
            files: []
        })
    // a new order from the entry: its title, and the description under it;
    // both are kept when there is no title to hang it by
    function hang(): void {
        const t = order.text;
        if (ShiftLog.offered !== "" ? ShiftLog.addOrderWithOffered(t, win.priority, orderDesc.text) : ShiftLog.addOrder(t, win.priority, orderDesc.text)) {
            Sounds.play("lever-on");
            order.text = "";
            orderDesc.text = "";
            order.forceActiveFocus();
        }
    }
    // the orders' search (the magnifying glass over the entry, its line
    // sliding out to the left of it): the rack holds only the cards,
    // hanging or cleared, whose title or description has every word typed,
    // a word that is an id's start (four characters or more) holding for
    // that order (ShiftLog.search)
    property bool searching: false
    property string words: ""
    function search(on: bool): void {
        searching = on;
        words = "";
        finder.text = "";
        if (on)
            finder.forceActiveFocus();
        else
            order.forceActiveFocus();
    }
    // the note being changed, by id, and what its line holds
    property string editing: ""
    property string draftNote: ""
    function beginNote(n: var): void {
        draftNote = n.at + " " + n.text;
        editing = n.id;
        Sounds.play("tick");
    }
    // a work order's id to the clipboard (the ID on its card)
    function copyId(id: string): void {
        Quickshell.execDetached(["wl-copy", "--", id]);
        Sounds.over("copy");
        Toasts.show("Shift log", "Work order ID " + id + " copied", "content_copy", "ok", 2500);
    }
    // the priority a new work order gets
    property string priority: "normal"
    readonly property bool notesUp: ShiftLog.leaf === "notes"
    readonly property bool ordersUp: ShiftLog.leaf === "orders"
    readonly property bool logUp: !notesUp && !ordersUp
    // the day's notes, orders and trips by the clock, for the strip and
    // the box under it (worked out only while the log is up)
    readonly property var events: logUp ? ShiftLog.eventsOf(ShiftLog.page, Alarms.history) : []
    // the note a mark of the strip was pressed for: in view, lit a while
    property string litNote: ""
    function openEvent(e: var): void {
        Sounds.play("tick");
        if (e.kind === "trip") {
            Windows.summon("alarms", false);
            return;
        }
        if (e.kind !== "entry") {
            editing = "";
            ShiftLog.sought = e.id;
            reveal();
            return;
        }
        showNote(e.id);
    }
    function showNote(id: string): void {
        const i = notes.findIndex(n => n.id === id);
        if (i < 0)
            return;
        // (the page too, in a window too low to show all of it)
        const top = list.mapToItem(page.contentItem, 0, 0).y - Tokens.t(8);
        if (page.contentY > top)
            page.contentY = Math.max(page.originY, top);
        list.positionViewAtIndex(i, ListView.Contain);
        litNote = id;
        noteOut.restart();
    }
    Timer {
        id: noteOut

        interval: 3000
        onTriggered: win.litNote = ""
    }
    // the notes page taking typing (its EDIT key); otherwise it shows
    // them rendered as Markdown
    property bool notesEditing: false
    onNotesEditingChanged: ShiftLog.typeNotes(notesEditing)
    function editNotes(on: bool): void {
        notesEditing = on;
        Sounds.play("tick");
        if (on) {
            padText.forceActiveFocus();
            padText.keepCursor();
        } else {
            still.forceActiveFocus();
        }
    }
    // the work orders' box, from the tabs to the new order's priorities: one
    // height whatever the window's (a long new description makes it
    // higher), the page under it being the cards'. The notes' least, too.
    readonly property real ordersHeight: Tokens.t(248)
    // The cards in groups by urgency, one group under another: in a
    // window lying down. A group is a heading the page's width and its
    // cards in rows under it, as many to a row as have room for a row of
    // a card's keys, the cards of a row one height.
    // (both from the size the page is laid out at: held while the window
    // is resized, see pageHold)
    readonly property bool grouped: pageHold.laidWidth > pageHold.laidHeight
    readonly property real rackGap: Tokens.t(16)
    readonly property int rackColumns: grouped ? Math.max(1, Math.floor((pageHold.laidWidth - Tokens.t(40) + rackGap) / (Tokens.t(350) + rackGap))) : 1
    // The log in two columns, its notes beside the strip and the journal:
    // in a window lying down with room for two cards side by side.
    readonly property bool abreast: rackColumns >= 2
    // the window it is in, whose resize holds the page at its size till
    // it rests (AppWindow.resizing)
    property AppWindow host: null
    // the work order being changed, by id, and what its card's fields
    // hold: kept here, since a card is made again when it scrolls out of
    // the list's reach and back, and its fields are made only while it is
    // opened
    property string changing: ""
    property string draftTitle: ""
    property string draftText: ""
    property string draftPriority: "normal"
    property string draftEstimate: ""
    // the order as it was then. Only what was changed here is saved: a sync
    // may have brought another machine's words to the rest meanwhile
    property var draftFrom: ({})
    function fieldsOf(o: var): var {
        return {
            title: o?.title ?? "",
            description: o?.description ?? "",
            priority: o?.priority ?? "normal",
            estimate: o?.estimate ?? ""
        };
    }

    // the order whose card was opened as it was hung (the pick mode's
    // ORDER): CANCEL there takes the whole order back, not only what was
    // typed
    property string fresh: ""
    function beginFresh(o: var): void {
        beginOrder(o);
        fresh = o.id;
        settling = true;
        settled.restart();
        Qt.callLater(win.keepFresh);
    }
    // That card kept in view while the page under it is still being laid
    // out: it grows as it opens to be written on, a window made for it
    // takes its size a step after it is up (tiled, narrower: the cards are
    // cut into rows again, and the new one is far down a page that stands
    // up), and the tab it is on may have just come up. Each of those moves
    // it after it was first put in view. Only for a moment (and while the
    // window is still being resized), and only until the page is scrolled
    // by hand: after that the page is the hand's.
    property bool settling: false
    function keepFresh(): void {
        if (!settling || fresh === "" || changing !== fresh || !ordersUp || rackTab !== "tags")
            return;
        const row = rows.rowOf(fresh);
        if (row < 0)
            return;
        if (!page.itemAtIndex(row))
            page.positionViewAtIndex(row, ListView.Contain);
        const it = page.itemAtIndex(row);
        if (!it)
            return;
        const top = it.y + it.lead - Tokens.t(8);
        const foot = it.y + it.height + Tokens.t(8);
        // (higher than the window: from its top, where its title is)
        if (top < page.contentY || foot - top > page.height)
            toTop(row);
        else if (foot > page.contentY + page.height)
            page.contentY = Math.max(page.originY, Math.min(foot - page.height, page.originY + page.contentHeight - page.height));
    }
    Timer {
        id: settled

        interval: 1500
        onTriggered: {
            if (pageHold.held)
                restart();
            else
                win.settling = false;
        }
    }
    Connections {
        target: win.settling ? page : null

        function onContentHeightChanged(): void {
            Qt.callLater(win.keepFresh);
        }
        function onHeightChanged(): void {
            Qt.callLater(win.keepFresh);
        }
        function onWidthChanged(): void {
            Qt.callLater(win.keepFresh);
        }
        function onCountChanged(): void {
            Qt.callLater(win.keepFresh);
        }
        // (a finger or the pointer dragging the page: the hand's, as with
        // a wheel, which the page's Coast tells of)
        function onDraggingChanged(): void {
            if (page.dragging)
                win.settling = false;
        }
    }
    function beginOrder(o: var): void {
        fresh = "";
        draftFrom = fieldsOf(o);
        draftTitle = o.title;
        draftText = o.description ?? "";
        draftPriority = o.priority;
        draftEstimate = o.estimate ?? "";
        changing = o.id;
        Sounds.play("tick");
    }
    function endOrder(save: bool): void {
        const id = changing;
        changing = "";
        settling = false;
        const unmeant = !save && id !== "" && id === fresh;
        fresh = "";
        if (unmeant && ShiftLog.dropOrder(id)) {
            Sounds.play("key-up");
            Toasts.show("Shift log", "Work order not hung", "close", "ok", 2500);
        }
        const next = {
            title: draftTitle,
            description: draftText,
            priority: draftPriority,
            estimate: draftEstimate
        };
        for (const k of Object.keys(next))
            if (next[k] === draftFrom[k])
                delete next[k];
        if (save && id !== "" && ShiftLog.amend(id, next))
            Sounds.play("key-up");
        // the keys back to the new order's title, if it is in view: with
        // the page scrolled past it, what was typed next would go into a
        // box nobody sees (and Enter would hang it)
        const top = order.mapToItem(page.contentItem, 0, 0).y;
        if (win.ordersUp && top + order.height > page.contentY && top < page.contentY + page.height)
            order.forceActiveFocus();
        else
            still.forceActiveFocus();
    }
    // the cards whose long description is open to its end, by the order's
    // id (kept here, as `changing` is)
    property var unfolded: ({})
    function unfold(id: string, on: bool): void {
        const next = Object.assign({}, unfolded);
        if (on)
            next[id] = true;
        else
            delete next[id];
        unfolded = next;
        Sounds.play("tick");
        // (shut from its end, far down: the card is still what is on show)
        if (!on)
            Qt.callLater(win.keepCard, id);
    }
    function keepCard(id: string): void {
        const row = rows.rowOf(id);
        const it = page.itemAtIndex(row);
        if (row >= 0 && (!it || it.y + it.lead < page.contentY))
            toTop(row);
    }
    // a row of cards put just under the window's top, or as far down as the
    // page goes
    function toTop(row: int): void {
        page.positionViewAtIndex(row, ListView.Beginning);
        const it = page.itemAtIndex(row);
        if (it)
            page.contentY = Math.max(page.originY, Math.min(it.y + it.lead - Tokens.t(8), page.originY + page.contentHeight - page.height));
    }
    // the rack's tab: "tags", the cards, or "overview", every order a line
    // in groups by what its title is about (ShiftLog.groupsOf)
    property string rackTab: "tags"
    // (the cards go with their tab: a time to clear being written is kept)
    onRackTabChanged: if (timing !== "")
        endSpent(true, true)
    // A cleared card's report, opened by its REPORT key (one at a time):
    // what was done, how long it hung and how long the work took.
    // `summing`: the card whose summary is being written, `timing` the one
    // whose time to clear is, kept here as `changing` is.
    property string reading: ""
    property string summing: ""
    property string draftSummary: ""
    property string timing: ""
    property string draftSpent: ""
    // what they said when they were opened (as draftFrom)
    property string summaryFrom: ""
    property string spentFrom: ""
    function readReport(id: string): void {
        if (summing !== "")
            endSummary(false);
        if (timing !== "")
            endSpent(true, true);
        reading = reading === id ? "" : id;
        Sounds.play("tick");
    }
    function beginSummary(o: var): void {
        reading = o.id;
        draftSummary = summaryFrom = o.summary ?? "";
        summing = o.id;
        Sounds.play("tick");
    }
    function endSummary(save: bool): void {
        const id = summing;
        summing = "";
        if (save && id !== "" && draftSummary !== summaryFrom && ShiftLog.setSummary(id, draftSummary))
            Sounds.play("key-up");
        still.forceActiveFocus();
    }
    function beginSpent(o: var): void {
        draftSpent = spentFrom = o.spent ?? "";
        timing = o.id;
        Sounds.play("tick");
    }
    // (`left`: for something else in the window, which keeps the keyboard)
    function endSpent(save: bool, left: bool): void {
        const id = timing;
        timing = "";
        if (save && id !== "" && draftSpent !== spentFrom && ShiftLog.setSpent(id, draftSpent))
            Sounds.play("key-up");
        if (!left)
            still.forceActiveFocus();
    }
    // what comes back with the window after a restart (AppWindow.shows):
    // the rack's tab, the search, the report open, the order being changed
    // or summed up with what its fields hold, or its time being written, the
    // log's entry being changed, what is typed and not hung or logged yet,
    // the notes being written, and how far down the page is
    function leaves(): var {
        const c = {
            rack: rackTab,
            finding: searching ? words : null,
            writing: notesEditing,
            reading: reading,
            title: order.text,
            text: orderDesc.text,
            priority: priority,
            entry: entry.text,
            archive: ShiftArchive.up,
            down: downAt.at
        };
        if (changing !== "")
            c.order = {
                id: changing,
                title: draftTitle,
                text: draftText,
                priority: draftPriority,
                estimate: draftEstimate,
                from: draftFrom
            };
        if (summing !== "")
            c.sum = {
                id: summing,
                text: draftSummary,
                from: summaryFrom
            };
        if (timing !== "")
            c.spent = {
                id: timing,
                text: draftSpent,
                from: spentFrom
            };
        if (editing !== "")
            c.note = {
                id: editing,
                text: draftNote
            };
        return c;
    }
    function takes(c: var): void {
        if (["tags", "overview"].includes(c.rack))
            rackTab = c.rack;
        notesEditing = c.writing === true;
        if (typeof c.finding === "string") {
            searching = true;
            finder.text = c.finding;
        }
        reading = String(c.reading ?? "");
        order.text = String(c.title ?? "");
        orderDesc.text = String(c.text ?? "");
        entry.text = String(c.entry ?? "");
        if (ShiftLog.priorities.some(p => p.key === c.priority))
            priority = c.priority;
        const o = c.order;
        // (one cleared or scrapped since is not opened again)
        if (o && ShiftLog.orders.some(x => x.id === o.id && x.open)) {
            draftTitle = String(o.title ?? "");
            draftText = String(o.text ?? "");
            draftPriority = String(o.priority ?? "normal");
            draftEstimate = String(o.estimate ?? "");
            draftFrom = o.from ?? fieldsOf(ShiftLog.orders.find(x => x.id === o.id));
            changing = o.id;
        }
        const s = c.sum;
        if (s && ShiftLog.orders.some(x => x.id === s.id && !x.open)) {
            draftSummary = String(s.text ?? "");
            summaryFrom = String(s.from ?? ShiftLog.orders.find(x => x.id === s.id).summary ?? "");
            summing = reading = s.id;
        }
        const t = c.spent;
        if (t && ShiftLog.orders.some(x => x.id === t.id && !x.open)) {
            draftSpent = String(t.text ?? "");
            spentFrom = String(t.from ?? ShiftLog.orders.find(x => x.id === t.id).spent ?? "");
            timing = reading = t.id;
        }
        // (the page is back before the window is: ShiftLog.resume)
        const n = c.note;
        if (n && ShiftLog.entries(ShiftLog.page).some(x => x.id === n.id)) {
            draftNote = String(n.text ?? "");
            editing = n.id;
        }
        ShiftArchive.up = c.archive === true;
        downAt.go(Number(c.down));
    }
    ScrollBack {
        id: downAt

        target: page
    }
    // the shot bar (a shot in hand) into view: it is part of the page
    function showShotBar(): void {
        const top = shotBar.mapToItem(page.contentItem, 0, 0).y - Tokens.t(8);
        if (page.contentY > top)
            page.contentY = Math.max(page.originY, top);
    }
    // (one in view already is lit where it is, not moved to the top)
    property bool gently: false
    function inView(row: int): bool {
        const it = page.itemAtIndex(row);
        return !!it && it.y + it.lead >= page.contentY && it.y + it.height <= page.contentY + page.height;
    }
    // the card the launcher's search asked for, or that Ctrl+Z changed: in
    // view, lit a while
    function reveal(): void {
        if (ShiftLog.sought === "")
            return;
        ShiftArchive.up = false;
        // (the cards are on the WORK ORDERS tab; the keys on none of its
        // boxes, which the card may push out of view)
        if (!ordersUp) {
            ShiftLog.leaf = "orders";
            still.forceActiveFocus();
            Qt.callLater(win.reveal);
            return;
        }
        // (the cards are on the TAGS tab)
        if (rackTab !== "tags") {
            rackTab = "tags";
            Qt.callLater(win.reveal);
            return;
        }
        // (a search here that hides it is put away first)
        const row = rows.rowOf(ShiftLog.sought);
        if (row < 0 && searching) {
            search(false);
            Qt.callLater(win.reveal);
            return;
        }
        if (row >= 0 && !(gently && inView(row)))
            toTop(row);
        gently = false;
        soughtAway.restart();
    }
    Connections {
        target: ShiftLog

        // another tab is another page: from its top. A time to clear being
        // written is kept now: its card goes with the tab, before its line
        // could say it was left.
        function onLeafChanged(): void {
            if (win.timing !== "")
                win.endSpent(true, true);
            page.contentY = page.originY;
        }
        function onSoughtChanged(): void {
            Qt.callLater(win.reveal);
        }
        // a shot arrives in hand (the darkroom's WORK ORDER): its bar,
        // and DISCARD, in view
        function onOfferedChanged(): void {
            if (ShiftLog.offered === "")
                return;
            ShiftLog.leaf = "orders";
            Qt.callLater(win.showShotBar);
        }
        // a picture that did not get onto its card, with the page
        // scrolled past the line that says why: said in a toast, the card
        // left where it is
        function onShotErrorChanged(): void {
            if (ShiftLog.shotError !== "" && (!win.ordersUp || page.contentY > shotBar.mapToItem(page.contentItem, 0, shotBar.height).y))
                Toasts.show("Shift log", "No picture attached: " + ShiftLog.shotError, "image_not_supported", "error", 4000, "app:shiftlog");
        }
    }
    Timer {
        id: soughtAway

        interval: 3000
        onTriggered: ShiftLog.sought = ""
    }

    function prioColour(p: string): color {
        return p === "urgent" ? Colours.accent : p === "high" ? Colours.hazard : p === "low" ? Colours.label : Colours.coolant;
    }
    function prioName(p: string): string {
        return ShiftLog.priorities.find(x => x.key === p)?.name ?? "ROUTINE";
    }
    // the signal words at the head of a hanging tag, as real tags have
    // them: only an urgent one says danger
    function signal(p: string): string {
        return p === "urgent" ? "DANGER · DO NOT OPERATE" : p === "high" ? "CAUTION · DO NOT OPERATE" : "REPAIR";
    }
    function when(ms: real): string {
        return ms > 0 ? Qt.formatDateTime(new Date(ms), "dd MMM HH:mm").toUpperCase() : "—";
    }
    function turn(days: int): void {
        editing = "";
        ShiftLog.page = ShiftLog.shift(ShiftLog.page, days);
        Sounds.play("tab");
    }
    // a note, with a time of its own at the front if it has one
    function write(text: string): void {
        const m = /^([01]\d|2[0-3])[:.]([0-5]\d)\s+(.+)$/.exec(text.trim());
        if (m ? ShiftLog.add(m[3], ShiftLog.page, m[1] + ":" + m[2]) : ShiftLog.add(text, ShiftLog.page, ""))
            Sounds.play("key-down");
    }

    Component.onCompleted: {
        if (ordersUp)
            order.forceActiveFocus();
        else if (notesUp && notesEditing)
            padText.forceActiveFocus();
        else if (notesUp)
            still.forceActiveFocus();
        else
            entry.forceActiveFocus();
        ShiftLog.pane = win;
        Qt.callLater(reveal);
    }
    Component.onDestruction: {
        ShiftLog.typeNotes(false);
        ShiftLog.flushNotes();
        // (shutting the window leaves the line too)
        if (timing !== "" && draftSpent !== spentFrom)
            ShiftLog.setSpent(timing, draftSpent);
        if (ShiftLog.pane === win) {
            ShiftLog.pane = null;
            ShiftArchive.up = false;
            // (its light goes with the window: left on, it would turn the
            // next one from the log to its card)
            ShiftLog.sought = "";
        }
    }

    // The page: everything on it scrolls as one. A list: what is over the
    // cards (the header, the tabs and their boxes, TAGS and OVERVIEW) is
    // the sheet, kept where the list's header is, and the rows of cards (or
    // of the overview's lines) under it are made only near the view and
    // used again as it scrolls (what is written in them is put on the
    // sheet, so places are taken from `page`).
    ListView {
        id: page

        Coast {
            target: page

            // A wheel or the fingers on the page while a new card is kept
            // in view (win.keepFresh): the page is the hand's from then,
            // or it would be taken back to the card under it. (Not a
            // WheelHandler here: with one, no click reached the page.)
            mouseWheel: w => {
                win.settling = false;
                return false;
            }
            onOwnsChanged: if (owns === 1)
                win.settling = false
        }

        objectName: "shiftPage"
        // (held at its width while the window is resized: the cards are
        // cut into rows and wrapped again only once it rests)
        width: pageHold.laidWidth
        height: parent.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: SetScrollBar {}
        Keys.onEscapePressed: win.dismissed()
        // (the keys are the fields' and the page's own: no current row)
        keyNavigationEnabled: false
        currentIndex: -1
        reuseItems: true
        // (a window's height over and under the view, made as it scrolls)
        cacheBuffer: Math.max(0, Math.round(height))
        // (the cards are the WORK ORDERS tab's alone)
        model: win.ordersUp ? rows : null

        header: Item {
            width: page.width
            height: sheet.height
        }
        footer: Item {
            width: page.width
            height: !win.ordersUp ? 0 : Tokens.t(20) + (rows.count === 0 ? Tokens.t(60) : 0)
            visible: win.ordersUp

            // (lying down on the tags the groups say it themselves)
            Txt {
                x: rack.x + (rack.width - width) / 2
                y: Tokens.t(24)
                visible: rows.found === 0 && (!win.grouped || win.rackTab === "overview")
                text: win.finding ? "NONE FOUND" : "NO WORK ORDERS"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.small
            }
        }
        delegate: RackRow {}

        Item {
            id: sheet

            // (in the list's content, to scroll with it: a list does not
            // take the items written in it there itself)
            parent: page.contentItem
            y: page.headerItem?.y ?? 0
            width: page.width
            height: win.ordersUp ? rack.y + rack.height : left.y + left.height + left.below

            // ---- header ------------------------------------------------------
            Item {
                id: header

                objectName: "shiftHeader"
                x: Tokens.t(20)
                y: Tokens.t(16)
                width: page.width - Tokens.t(40)
                // the keys sit beside the title when they fit, under it when
                // the window is narrow or the text large; the height follows
                readonly property bool stacked: titles.x + Math.max(titleTxt.implicitWidth, subTxt.implicitWidth) + Tokens.t(16) + nav.line > width
                // (stacked, the titles are at the top: not read from titles.y,
                // which follows this height while they are beside the keys,
                // and made a binding loop as the two changed over)
                height: stacked ? titles.implicitHeight + Tokens.t(8) + nav.implicitHeight : Math.max(Tokens.t(44), titles.implicitHeight, nav.implicitHeight)

                Rectangle {
                    width: Tokens.t(4)
                    height: parent.height
                    color: Colours.hazard
                }
                Column {
                    id: titles

                    x: Tokens.t(14)
                    y: header.stacked ? 0 : (header.height - implicitHeight) / 2
                    width: header.stacked ? parent.width - x : nav.x - Tokens.t(16) - x
                    spacing: Tokens.t(3)

                    Txt {
                        id: titleTxt

                        text: "SHIFT LOG"
                        color: Colours.bright
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        id: subTxt

                        width: parent.width
                        elide: Text.ElideRight
                        text: [Qt.formatDate(win.pageDate, "dddd d MMMM yyyy").toUpperCase(), win.notes.length + (win.notes.length === 1 ? " ENTRY" : " ENTRIES"), ShiftLog.openCount + " OPEN ORDERS"].join("  ·  ")
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    // why the last sync did not go, until the next one
                    Txt {
                        objectName: "shiftSyncWhy"
                        visible: ShiftLog.syncWith !== "" && (ShiftLog.syncState === "refused" || ShiftLog.syncState === "failed")
                        width: parent.width
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        text: "SYNC: " + ShiftLog.syncSaid
                        color: Colours.accent
                        font.pixelSize: Tokens.font.tiny
                    }
                }
                // (under the title, as many lines as they need)
                Flow {
                    id: nav

                    // the keys' width all on one line
                    readonly property real line: visibleChildren.reduce((w, k) => w + k.implicitWidth + spacing, -spacing)

                    width: header.stacked ? parent.width - x : line
                    x: header.stacked ? titles.x : parent.width - width
                    y: header.stacked ? titles.y + titles.implicitHeight + Tokens.t(8) : (header.height - height) / 2
                    spacing: Tokens.t(8)

                    SetButton {
                        glyph: "chevron_left"
                        text: "PREV"
                        onClicked: win.turn(-1)
                    }
                    SetButton {
                        glyph: "today"
                        text: "TODAY"
                        enabled: !win.onToday
                        onClicked: {
                            win.editing = "";
                            ShiftLog.page = ShiftLog.key(Time.now);
                            Sounds.play("tab");
                        }
                    }
                    SetButton {
                        glyph: "chevron_right"
                        text: "NEXT"
                        onClicked: win.turn(1)
                    }
                    SetButton {
                        glyph: "calendar_month"
                        text: "CALENDAR"
                        visible: Config.calendar.enabled
                        tone: Colours.hazard
                        onClicked: Agenda.show(ShiftLog.page)
                    }
                    // the orders scrapped, as a page to read over the log
                    SetButton {
                        objectName: "shiftArchive"
                        glyph: "inventory_2"
                        text: "ARCHIVE"
                        tip: "Read the work orders scrapped from the log"
                        onClicked: ShiftArchive.show()
                    }
                    // the orders carried to and from the shared folder, or
                    // shiftlog.sync's file; the key's legend is how the last
                    // sync went
                    SetButton {
                        objectName: "shiftSync"
                        visible: ShiftLog.syncWith !== ""
                        enabled: !ShiftLog.syncing
                        glyph: ShiftLog.syncState === "refused" || ShiftLog.syncState === "failed" ? "sync_problem" : "sync"
                        text: ({
                                syncing: "SYNCING",
                                synced: "SYNCED",
                                current: "UP TO DATE",
                                refused: "NOT SYNCED",
                                failed: "NOT SYNCED"
                            })[ShiftLog.syncState] ?? "SYNC"
                        tone: ShiftLog.syncState === "refused" || ShiftLog.syncState === "failed" ? Colours.accent : ShiftLog.syncState === "syncing" ? Colours.hazard : Colours.coolant
                        tip: ShiftLog.syncAt > 0 && !ShiftLog.syncing ? `${ShiftLog.syncLine()} (${Qt.formatDateTime(new Date(ShiftLog.syncAt), "hh:mm")}): sync again with ${ShiftLog.syncWith}` : ShiftLog.syncFolder !== "" ? "Merge the work orders with the other machines' in " + ShiftLog.syncFolder : "Merge the work orders with " + ShiftLog.syncFile + ", then commit and push it"
                        onClicked: ShiftLog.sync()
                    }
                }
            }

            // ---- the tabs, and the log and the notes -------------------------
            Item {
                id: left

                objectName: "logSide"
                x: Tokens.t(20)
                y: header.y + header.height + Tokens.t(16)
                width: page.width - Tokens.t(40)
                // Under the tabs' row; between the parts of the log; the
                // margin at the window's foot.
                readonly property real start: leaves.height + Tokens.t(6)
                readonly property real gap: Tokens.t(10)
                readonly property real below: Tokens.t(16)
                // the least the log takes: some four notes, the strip and as
                // many lines of the journal
                readonly property real least: !win.logUp ? win.ordersHeight : win.abreast ? start + Math.max(entry.height + Tokens.t(6) + Tokens.t(140), glance.height + gap + Tokens.t(116)) : start + entry.height + Tokens.t(6) + Tokens.t(140) + gap + glance.height + gap + Tokens.t(116)
                // a column of the log
                readonly property real column: win.abreast ? Math.floor((width - Tokens.t(16)) / 2) : width
                // (on the work orders, as high as the new order's boxes, if a
                // long description makes them higher; else to the window's
                // foot)
                height: win.ordersUp ? Math.max(win.ordersHeight, right.height) : Math.max(least, Math.floor(page.height - y - below))

                // the three tabs, one shown at a time
                Row {
                    id: leaves

                    spacing: Tokens.t(6)

                    Repeater {
                        model: [
                            {
                                key: "orders",
                                name: "WORK ORDERS"
                            },
                            {
                                key: "log",
                                name: "LOG"
                            },
                            {
                                key: "notes",
                                name: "NOTES"
                            }
                        ]

                        SetButton {
                            required property var modelData
                            objectName: "leaf-" + modelData.key
                            text: modelData.name
                            tone: Colours.hazard
                            glyph: ShiftLog.leaf === modelData.key ? "radio_button_checked" : "radio_button_unchecked"
                            onClicked: {
                                if (ShiftLog.leaf === modelData.key)
                                    return;
                                win.editing = "";
                                // (the search lives on the work orders' tab:
                                // left behind, it would narrow the cards with
                                // nothing to say so)
                                if (win.searching) {
                                    win.searching = false;
                                    win.words = "";
                                    finder.text = "";
                                }
                                ShiftLog.leaf = modelData.key;
                                Sounds.play("tab");
                                if (modelData.key === "orders")
                                    order.forceActiveFocus();
                                else if (modelData.key === "notes" && win.notesEditing)
                                    padText.forceActiveFocus();
                                else if (modelData.key === "notes")
                                    still.forceActiveFocus();
                                else
                                    entry.forceActiveFocus();
                            }
                        }
                    }
                }

                // the notes, or the day's page
                Rectangle {
                    id: box

                    objectName: "logBox"
                    y: left.start + (win.logUp ? entry.height + Tokens.t(6) : 0)
                    width: win.logUp ? left.column : parent.width
                    // (the day's page has the larger share of what the strip
                    // leaves, standing up)
                    height: win.notesUp || win.abreast ? parent.height - y : Math.floor((parent.height - y - glance.height - 2 * left.gap) * 0.58)
                    visible: !win.ordersUp
                    color: Colours.display
                    border.color: padText.activeFocus && win.notesUp ? Colours.coolant : Colours.displayEdge
                    border.width: 1

                    // ---- the notes page: free-form, not dated. Its title bar
                    // holds EDIT, which turns the rendered page into the text
                    // to type in until it is pressed again (DONE)
                    Item {
                        id: padBar

                        objectName: "notesBar"
                        visible: win.notesUp
                        x: 1
                        y: 1
                        width: parent.width - 2
                        height: Tokens.t(34)

                        Rectangle {
                            anchors.fill: parent
                            color: Colours.alpha(Colours.hazard, 0.08)
                        }
                        Rectangle {
                            width: Tokens.t(3)
                            height: parent.height
                            color: Colours.hazard
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: Colours.displayEdge
                        }
                        Txt {
                            x: Tokens.t(12)
                            anchors.verticalCenter: parent.verticalCenter
                            width: padEdit.x - x - Tokens.t(8)
                            elide: Text.ElideRight
                            text: win.notesEditing ? "NOTES · EDITING" : "NOTES · MARKDOWN"
                            label: true
                            color: win.notesEditing ? Colours.displayCoolant : Colours.displayHazard
                            font.pixelSize: Tokens.font.tiny
                            font.letterSpacing: Tokens.font.tracking
                        }
                        SetButton {
                            id: padEdit

                            objectName: "notesEdit"
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.t(4)
                            anchors.verticalCenter: parent.verticalCenter
                            enabled: !ShiftLog.notesRefused
                            text: win.notesEditing ? "DONE" : "EDIT"
                            glyph: win.notesEditing ? "check" : "edit"
                            tone: win.notesEditing ? Colours.coolant : Colours.hazard
                            onClicked: win.editNotes(!win.notesEditing)
                        }
                    }
                    Flickable {
                        id: pad

                        Coast {
                            target: pad
                        }

                        objectName: "notesPage"
                        visible: win.notesUp
                        anchors.fill: parent
                        anchors.margins: 1
                        anchors.topMargin: padBar.height + 1
                        clip: true
                        contentHeight: win.notesEditing ? padText.height : padView.height + Tokens.t(24)
                        boundsBehavior: Flickable.StopAtBounds
                        T.ScrollBar.vertical: T.ScrollBar {
                            width: Tokens.t(6)
                            contentItem: Rectangle {
                                color: Colours.edgeStrong
                            }
                        }

                        // read: the notes rendered
                        Markdown {
                            id: padView

                            objectName: "notesView"
                            visible: !win.notesEditing
                            x: Tokens.t(12)
                            y: Tokens.t(12)
                            width: pad.width - Tokens.t(28)
                            form: true
                            // (laid out only while it is read: not under the
                            // work orders, nor at each key typed into the page)
                            text: win.notesUp && !win.notesEditing ? ShiftLog.notes : ""
                            ink: Colours.displayText
                            px: Tokens.font.body
                            scroller: pad
                            keeps: true
                            onTicked: (box, on) => ShiftLog.tickNotes(MarkdownTasks.toggled(ShiftLog.notes, box, on))
                        }
                        TextEdit {
                            id: padText

                            Keys.forwardTo: [padTextVim]

                            VimField {
                                id: padTextVim
                                px: n => Tokens.t(n)
                            }

                            objectName: "notesPad"
                            visible: win.notesEditing
                            width: pad.width
                            height: Math.max(pad.height, implicitHeight)
                            padding: Tokens.t(12)
                            rightPadding: Tokens.t(16)
                            wrapMode: TextEdit.Wrap
                            textFormat: TextEdit.PlainText
                            color: Colours.displayText
                            selectionColor: Colours.coolant
                            selectedTextColor: Colours.crust
                            selectByMouse: true
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                            // (the file can't be read: changes are refused)
                            readOnly: ShiftLog.notesRefused

                            Component.onCompleted: text = ShiftLog.notes
                            onTextChanged: ShiftLog.setNotes(text)
                            Keys.onEscapePressed: win.editNotes(false)
                            // Tab puts spaces in, as many as the editor's
                            // indent (editor.tabWidth), never a tab and never
                            // the keys to another part; Shift+Tab takes an
                            // indent off. A tab pasted in, or in the file
                            // already, is left as it is.
                            Keys.onPressed: e => {
                                if ((e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                                    indent(e.key === Qt.Key_Backtab || (e.modifiers & Qt.ShiftModifier) !== 0);
                                    e.accepted = true;
                                }
                            }
                            // With nothing picked, or a part of one line:
                            // spaces to the next stop, in its place. With more
                            // lines picked, every one of them (not one the
                            // pick only reaches the start of) a stop further
                            // in. `back`: those lines, or the cursor's, a stop
                            // out, by up to that many spaces or one tab.
                            function indent(back: bool): void {
                                if (readOnly)
                                    return;
                                const w = Math.max(1, Math.min(16, Config.editor.tabWidth));
                                const t = text, a = selectionStart, b = selectionEnd;
                                const first = t.lastIndexOf("\n", a - 1) + 1;
                                const nl = t.indexOf("\n", a);
                                if (!back && (a === b || nl < 0 || nl >= b)) {
                                    if (a !== b)
                                        remove(a, b);
                                    insert(a, " ".repeat(w - (a - first) % w));
                                    return;
                                }
                                const last = b > a && t[b - 1] === "\n" ? b - 1 : b;
                                let end = t.indexOf("\n", last);
                                if (end < 0)
                                    end = t.length;
                                const off = new RegExp("^(?:\t| {1," + w + "})");
                                let head = 0, all = 0;
                                const lines = t.slice(first, end).split("\n").map((l, i) => {
                                    const to = back ? l.replace(off, "") : l === "" ? l : " ".repeat(w) + l;
                                    if (i === 0)
                                        head = to.length - l.length;
                                    all += to.length - l.length;
                                    return to;
                                });
                                if (all === 0)
                                    return;
                                remove(first, end);
                                insert(first, lines.join("\n"));
                                const start = Math.max(first, a + head);
                                if (a === b)
                                    cursorPosition = start;
                                else
                                    select(start, Math.max(start, b + all));
                            }
                            // The cursor kept on the page as it moves, while
                            // this is the page: rendered, the page is not this
                            // text's height, and a cursor moved by the window's
                            // width changing left it scrolled past its end,
                            // blank.
                            function keepCursor(): void {
                                const r = cursorRectangle;
                                if (r.y < pad.contentY)
                                    pad.contentY = Math.max(0, r.y - padding);
                                else if (r.y + r.height > pad.contentY + pad.height)
                                    pad.contentY = r.y + r.height + padding - pad.height;
                            }
                            onCursorRectangleChanged: if (win.notesEditing)
                                keepCursor()

                            Connections {
                                target: ShiftLog

                                // (changed in the file by something else)
                                function onNotesChanged(): void {
                                    if (padText.text !== ShiftLog.notes)
                                        padText.text = ShiftLog.notes;
                                }
                            }
                        }
                    }
                    Txt {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: padBar.height / 2
                        visible: win.notesUp && padText.text === ""
                        text: win.notesEditing ? "A PAGE FOR ANYTHING · TYPE HERE" : "A PAGE FOR ANYTHING · EDIT TO WRITE"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.small
                    }

                    ListView {
                        id: list

                        Coast {
                            target: list
                        }

                        visible: !win.notesUp
                        anchors.fill: parent
                        anchors.margins: 1
                        clip: true
                        model: win.notes
                        boundsBehavior: Flickable.StopAtBounds
                        T.ScrollBar.vertical: T.ScrollBar {
                            width: Tokens.t(6)
                            contentItem: Rectangle {
                                color: Colours.edgeStrong
                            }
                        }

                        delegate: Item {
                            id: note

                            objectName: "note-" + modelData.id
                            required property var modelData
                            required property int index
                            readonly property bool changing: win.editing === modelData.id

                            width: ListView.view.width
                            height: Math.max(Tokens.t(34), body.implicitHeight + Tokens.t(16))

                            Rectangle {
                                anchors.fill: parent
                                color: note.changing ? Colours.surface0 : win.litNote === note.modelData.id ? Colours.alpha(Colours.displayHazard, 0.22) : hit.containsMouse ? Colours.surface1 : "transparent"
                            }
                            // the ruled line of the page
                            Rectangle {
                                y: parent.height - 1
                                width: parent.width
                                height: 1
                                color: Colours.alpha(Colours.displayEdge, 0.6)
                            }
                            Txt {
                                id: at

                                x: Tokens.t(12)
                                y: Tokens.t(9)
                                text: note.modelData.at
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                                // (on the glass: lit, not printed)
                                color: Colours.displayHazard
                            }
                            Txt {
                                id: body

                                visible: !note.changing
                                x: Tokens.t(70)
                                y: Tokens.t(8)
                                width: parent.width - x - Tokens.t(72)
                                text: note.modelData.text
                                wrapMode: Text.Wrap
                                color: Colours.displayText
                                font.pixelSize: Tokens.font.body
                            }
                            MouseArea {
                                id: hit

                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !note.changing
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.beginNote(note.modelData)
                            }
                            SetField {
                                id: change

                                visible: note.changing
                                x: Tokens.t(66)
                                y: Tokens.t(4)
                                width: parent.width - x - Tokens.t(72)
                                scratch: true

                                TimeMark {}

                                onVisibleChanged: if (visible) {
                                    text = win.draftNote;
                                    forceActiveFocus();
                                    // (come back half changed, it is gone on
                                    // with, not typed over)
                                    if (text === note.modelData.at + " " + note.modelData.text)
                                        selectAll();
                                    else
                                        cursorPosition = length;
                                }
                                onTextChanged: if (visible)
                                    win.draftNote = text
                                Keys.onEscapePressed: {
                                    win.editing = "";
                                    entry.forceActiveFocus();
                                }
                                onAccepted: {
                                    const m = /^([01]\d|2[0-3])[:.]([0-5]\d)\s*(.*)$/.exec(text.trim());
                                    ShiftLog.edit(ShiftLog.page, note.modelData.id, m ? m[3] : text, m ? m[1] + ":" + m[2] : "");
                                    win.editing = "";
                                    Sounds.play("key-up");
                                    entry.forceActiveFocus();
                                }
                            }
                            // change it (a click on the note does the same)
                            Icon {
                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.t(42)
                                y: Tokens.t(8)
                                text: "edit"
                                size: 18
                                visible: !note.changing && (hit.containsMouse || strike.containsMouse || pencil.containsMouse)
                                color: pencil.containsMouse ? Colours.coolant : Colours.label

                                MouseArea {
                                    id: pencil

                                    anchors.fill: parent
                                    anchors.margins: -Tokens.t(4)
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.beginNote(note.modelData)
                                }
                            }
                            // strike it out
                            Cross {
                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.t(14)
                                y: Tokens.t(8)
                                size: 18
                                visible: hit.containsMouse || strike.containsMouse || pencil.containsMouse || note.changing
                                hot: strike.containsMouse

                                MouseArea {
                                    id: strike

                                    anchors.fill: parent
                                    anchors.margins: -Tokens.t(4)
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        win.editing = "";
                                        ShiftLog.remove(ShiftLog.page, note.modelData.id);
                                        Sounds.play("dismiss");
                                    }
                                }
                            }
                        }
                    }

                    Txt {
                        anchors.centerIn: parent
                        visible: win.notes.length === 0 && !win.notesUp
                        text: win.onToday ? "NOTHING LOGGED THIS SHIFT" : "NOTHING LOGGED THIS DAY"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.small
                    }
                }

                SetField {
                    id: entry

                    objectName: "logEntry"
                    y: left.start
                    visible: win.logUp
                    width: left.column
                    implicitHeight: Tokens.t(32)
                    scratch: true

                    TimeMark {}

                    onTextEdited: win.typedAt = Date.now()
                    Keys.onPressed: e => win.stepKey(e, entry)
                    hint: win.onToday ? "Log an entry, Enter to write it (06:40 … to stamp it earlier)" : "An entry for this day: 06:40 … stamps it with a time"
                    onAccepted: {
                        win.write(text);
                        text = "";
                        list.positionViewAtEnd();
                    }
                }

                // ---- the day at a glance and, under it, the journal: under
                // the day's page, or beside it in a wide window
                DayGlance {
                    id: glance

                    objectName: "dayGlance"
                    visible: win.logUp
                    x: left.width - width
                    y: win.abreast ? left.start : box.y + box.height + left.gap
                    width: left.column
                    height: implicitHeight
                    events: win.events
                    now: win.onToday ? Time.now.getHours() * 60 + Time.now.getMinutes() : -1
                    past: ShiftLog.page < ShiftLog.key(Time.now)
                    onPicked: e => win.openEvent(e)
                }
                DayFeed {
                    objectName: "dayFeed"
                    visible: win.logUp
                    x: glance.x
                    y: glance.y + glance.height + left.gap
                    width: left.column
                    height: left.height - y
                    up: win.logUp
                    live: win.onToday
                    events: win.events
                    host: win.host
                    onPicked: e => win.openEvent(e)
                }
            }

            // ---- the work orders' tab: over the log's place, its heading in
            // the tabs' row --------------------------------------------------
            Item {
                id: right

                x: left.x
                y: left.y
                width: left.width
                visible: win.ordersUp
                // (to the priorities, or to the shot bar under them when it
                // holds something)
                height: shotBar.height > 0 ? shotBar.y + shotBar.height : prios.y + prios.height

                // the heading's row, beside the tabs: how many were found
                // (while a search has words), the search key at its right end
                // and, from under the key leftwards, the search line
                Item {
                    id: woHead

                    // how far out the search line is, 0 to 1
                    property real out: win.searching ? 1 : 0
                    // the line's whole length: from the tally to the key (room
                    // for a tally of three figures, not the one there: the line
                    // must not move as the count is typed up)
                    readonly property real reach: Math.max(0, width - Math.max(woName.advanceWidth, woTitle.width) - searchKey.width - Tokens.t(6) - Tokens.t(10))

                    // (beside the tabs, which name it)
                    x: leaves.width + Tokens.t(12)
                    width: parent.width - x
                    height: searchKey.height

                    Behavior on out {
                        enabled: win.visible

                        Anim {}
                    }

                    TextMetrics {
                        id: woName

                        font: woTitle.font
                        text: "000 FOUND"
                    }
                    Txt {
                        id: woTitle

                        objectName: "orderTally"
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.finding ? rows.found + " FOUND" : ""
                        label: true
                        color: win.finding ? Colours.coolant : Colours.label
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: Tokens.font.tracking
                    }
                    Item {
                        objectName: "orderFindSlot"
                        anchors.right: searchKey.left
                        anchors.rightMargin: Tokens.t(6)
                        // (the servo's curve runs a little past its ends)
                        width: Math.round(woHead.reach * Math.min(1, Math.max(0, woHead.out)))
                        height: parent.height
                        // (not `> 0`: the curve's last settling would show a
                        // sliver of it again as it is put away)
                        visible: win.searching || woHead.out > 0.01
                        clip: true

                        SetField {
                            id: finder

                            objectName: "orderFind"
                            width: woHead.reach
                            scratch: true
                            hint: "Search: words, or an ID"
                            onTextChanged: win.words = text
                            onTextEdited: win.typedAt = Date.now()
                            Keys.onPressed: event => {
                                if (win.stepKey(event, finder))
                                    return;
                                if (event.key === Qt.Key_Escape) {
                                    win.search(false);
                                    event.accepted = true;
                                }
                            }
                        }
                    }
                    SetButton {
                        id: searchKey

                        objectName: "orderSearch"
                        anchors.right: parent.right
                        width: Tokens.t(34)
                        glyph: win.searching ? "search_off" : "search"
                        tone: Colours.coolant
                        tip: win.searching ? "Put the search away" : "Search the work orders"
                        onClicked: {
                            win.search(!win.searching);
                            Sounds.play("tick");
                        }
                    }
                }
                SetField {
                    id: order

                    objectName: "orderEntry"
                    y: Math.max(woHead.height, leaves.height) + Tokens.t(6)
                    width: parent.width - hangKey.width - Tokens.t(6)
                    scratch: true
                    hint: ShiftLog.offered !== "" ? "Hang a new order with the shot: its title, Enter" : "Hang a work order: its title, Enter"
                    onAccepted: win.hang()
                    onTextEdited: win.typedAt = Date.now()
                    Keys.onTabPressed: orderDesc.forceActiveFocus()
                    Keys.onPressed: e => win.stepKey(e, order)
                }
                // The key that hangs what is written, beside the title: dim
                // until there is a title to hang it by, then lit in the colour
                // of the priority picked. A click leaves the writing where it
                // is (hang() gives the title the cursor again).
                T.Button {
                    id: hangKey

                    readonly property color tone: win.prioColour(win.priority)

                    objectName: "orderHang"
                    anchors.right: parent.right
                    y: order.y
                    text: "HANG"
                    enabled: order.text.trim() !== ""
                    implicitHeight: Tokens.t(26)
                    implicitWidth: hangFace.implicitWidth + Tokens.t(10) * 2
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    opacity: enabled ? 1 : 0.4
                    onPressed: Sounds.play("key-down")
                    onClicked: win.hang()

                    background: CutBox {
                        tl: Tokens.t(5)
                        br: Tokens.t(5)
                        color: !hangKey.enabled ? Colours.base : Colours.alpha(hangKey.tone, hangKey.down ? 0.45 : hangKey.hovered ? 0.38 : 0.3)
                        borderColor: hangKey.enabled ? hangKey.tone : Colours.edge

                        FocusRing {
                            on: hangKey.visualFocus
                        }
                    }
                    contentItem: Item {
                        Row {
                            id: hangFace

                            anchors.centerIn: parent
                            spacing: Tokens.t(6)

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "label"
                                size: Tokens.ti(15)
                                color: hangKey.enabled ? Colours.bright : Colours.label
                            }
                            Txt {
                                anchors.verticalCenter: parent.verticalCenter
                                text: hangKey.text
                                label: true
                                color: hangKey.enabled ? Colours.bright : Colours.label
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: 1.2
                            }
                        }
                    }

                    SetTip {
                        want: hangKey.hovered && hangKey.enabled && !hangKey.down
                        text: "Hang the order (Enter in its title)"
                    }
                }
                // the new order's description, if it needs one
                Rectangle {
                    id: orderDescBox

                    y: order.y + order.height + Tokens.t(6)
                    width: parent.width
                    // (it takes what the tabs' height leaves over the
                    // priorities)
                    height: Math.max(Tokens.t(48), orderDesc.implicitHeight, win.ordersHeight - y - Tokens.t(6) - prios.height - (shotBar.height > 0 ? shotBar.height + Tokens.t(8) : 0))
                    color: Colours.display
                    border.width: 1
                    border.color: orderDesc.activeFocus ? Colours.coolant : Colours.displayEdge

                    TextEdit {
                        id: orderDesc

                        Keys.forwardTo: [orderDescVim]

                        VimField {
                            id: orderDescVim
                            px: n => Tokens.t(n)
                        }

                        objectName: "orderDescription"
                        anchors.fill: parent
                        padding: Tokens.t(8)
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        color: Colours.displayText
                        selectionColor: Colours.coolant
                        selectedTextColor: Colours.crust
                        selectByMouse: true
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.small
                        onTextChanged: if (activeFocus)
                            win.typedAt = Date.now()
                        Keys.onTabPressed: order.forceActiveFocus()
                        Keys.onPressed: event => {
                            if (win.stepKey(event, orderDesc))
                                return;
                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                                win.hang();
                                event.accepted = true;
                            }
                        }
                    }
                    Txt {
                        x: orderDesc.padding
                        y: orderDesc.padding
                        width: parent.width - x * 2
                        visible: orderDesc.text === "" && orderDesc.preeditText === ""
                        text: "A description, if it needs one (Ctrl+Enter hangs it)"
                        elide: Text.ElideRight
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.small
                        font.italic: true
                    }
                }
                // the new order's priority (wraps only in a column far
                // narrower than the window lets it be)
                Flow {
                    id: prios

                    y: orderDescBox.y + orderDescBox.height + Tokens.t(6)
                    width: parent.width
                    spacing: Tokens.t(6)

                    Repeater {
                        model: ShiftLog.priorities

                        PrioKey {
                            required property var modelData

                            objectName: "prio-" + modelData.key
                            key: modelData.key
                            picked: win.priority === modelData.key
                            onClicked: {
                                win.priority = modelData.key;
                                Sounds.play("tick");
                            }
                        }
                    }
                }

                // a picture in hand (the darkroom's WORK ORDER), and why the last
                // one didn't get onto its card
                Column {
                    id: shotBar

                    y: prios.y + prios.height + Tokens.t(8)
                    width: parent.width
                    spacing: Tokens.t(6)

                    Item {
                        visible: ShiftLog.offered !== ""
                        width: parent.width
                        height: Math.max(Tokens.t(60), handSays.implicitHeight + Tokens.t(16))

                        CutBox {
                            anchors.fill: parent
                            tl: Tokens.t(8)
                            br: Tokens.t(8)
                            color: Colours.base
                            borderColor: Colours.hazard
                        }
                        Image {
                            id: handPic

                            x: Tokens.t(8)
                            y: Tokens.t(8)
                            width: Tokens.t(72)
                            height: parent.height - Tokens.t(16)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            sourceSize.width: 288
                            sourceSize.height: 192
                            source: ShiftLog.offered !== "" ? ShiftLog.pictures.url(ShiftLog.pictures.path(ShiftLog.offered)) : ""
                        }
                        Txt {
                            id: handSays

                            x: handPic.x + handPic.width + Tokens.t(10)
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - discard.width - Tokens.t(20)
                            wrapMode: Text.Wrap
                            text: "SHOT IN HAND · ATTACH IT WITH A CARD'S AMBER KEY, OR HANG A NEW ORDER WITH IT"
                            label: true
                            color: Colours.hazard
                            font.pixelSize: Tokens.font.tiny
                        }
                        SetButton {
                            id: discard

                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.t(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "DISCARD"
                            glyph: "delete"
                            tone: Colours.accent
                            onClicked: {
                                ShiftLog.dropOffered();
                                Sounds.play("lever-off");
                            }
                        }
                    }
                    Txt {
                        visible: ShiftLog.shotError !== ""
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "NO PICTURE ATTACHED · " + ShiftLog.shotError.toUpperCase()
                        label: true
                        color: Colours.accent
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            // ---- the rack's tabs, under the new order's boxes: the cards are the
            // rows under the sheet
            Item {
                id: rack

                objectName: "orderRack"
                visible: win.ordersUp
                x: left.x
                y: left.y + left.height + Tokens.t(16)
                width: page.width - Tokens.t(40)
                // a card's width: the cards of a row share the rack's
                readonly property real cardWidth: Math.floor((width - win.rackGap * (win.rackColumns - 1)) / win.rackColumns)

                height: rackTabs.height + Tokens.t(12)

                // TAGS | OVERVIEW
                Row {
                    id: rackTabs

                    spacing: Tokens.t(6)

                    Repeater {
                        model: [
                            {
                                key: "tags",
                                name: "TAGS"
                            },
                            {
                                key: "overview",
                                name: "OVERVIEW"
                            }
                        ]

                        SetButton {
                            required property var modelData
                            objectName: "rackTab-" + modelData.key
                            text: modelData.name
                            tone: Colours.coolant
                            glyph: win.rackTab === modelData.key ? "radio_button_checked" : "radio_button_unchecked"
                            onClicked: {
                                if (win.rackTab === modelData.key)
                                    return;
                                win.rackTab = modelData.key;
                                Sounds.play("tab");
                            }
                        }
                    }
                }
            }
        }
    }

    // the page held while the window is resized, and the page as it was
    // fading into it laid out again
    ReflowHold {
        id: pageHold

        objectName: "pageHold"
        width: page.width
        height: page.height
        host: win.host
        target: page
        ground: Colours.base
        liveWidth: win.width
        liveHeight: win.height
    }

    // Where the keys go when no field has them (Escape still reaches
    // the pane): not the page, a list, which as a focus scope would give
    // them back to the field that had them last.
    Item {
        id: still

        focus: true
        Keys.onEscapePressed: win.dismissed()
    }

    // the archive, over the log
    Loader {
        anchors.fill: parent
        z: 10
        active: ShiftArchive.up
        // (the field that had the keys went with it)
        onActiveChanged: if (!active)
            still.forceActiveFocus()

        sourceComponent: ArchiveSheet {
            onClosed: {
                Sounds.play("tab");
                ShiftArchive.up = false;
            }
        }
    }

    // A row of the rack (WorkOrderRows): a group's heading (an urgency's
    // lying down, a title's start on the OVERVIEW), or a row of its cards
    // (one to a row standing up; as many as have room lying down, one
    // height, the tallest card's) or of the overview's lines. Made again
    // for another row as the list scrolls: what it shows follows the row.
    component RackRow: Item {
        id: row

        required property int index
        required property bool head
        required property string group
        required property string name
        required property int size
        required property int hanging
        required property bool shut
        required property bool first
        required property var orders

        readonly property bool lines: win.rackTab === "overview"
        // the room over it: between groups, under a heading, between rows
        readonly property real lead: index === 0 ? 0 : lines ? (head ? Tokens.t(14) : Tokens.t(4)) : !win.grouped ? Tokens.t(8) : head ? Tokens.t(20) : first ? Tokens.t(8) : win.rackGap
        // the tallest card's own height (asked again as cards are made)
        property int made: 0
        readonly property real tallest: {
            let most = made * 0;
            for (let k = 0; k < cardsMade.count; k++)
                most = Math.max(most, cardsMade.itemAt(k)?.own ?? 0);
            return most;
        }

        // Kept for another row while out of the list's reach: hidden then,
        // as the list only stops drawing it, and a hidden one is passed over
        // by the clicks and by whatever looks for a card by its name.
        property bool pooled: false

        width: ListView.view?.width ?? 0
        height: lead + lane.height
        visible: !pooled
        ListView.onPooled: pooled = true
        ListView.onReused: {
            pooled = false;
            for (let k = 0; k < cardsMade.count; k++)
                cardsMade.itemAt(k)?.layOut();
        }

        Item {
            id: lane

            objectName: !row.head ? "" : row.lines ? "overview-" + row.name : "group-" + row.group
            x: rack.x
            y: row.lead
            width: rack.width
            height: row.head ? (row.lines ? ovHead.height : groupHead.height) : row.lines ? Tokens.t(26) : row.tallest

            GroupHead {
                id: groupHead

                visible: row.head && !row.lines
                width: parent.width
                name: row.name
                tone: win.prioColour(row.group)
                size: row.size
                tally: win.finding ? row.size : row.hanging
            }
            // > PANELS ------------------------------ [02/05]
            Item {
                id: ovHead

                objectName: "overviewHead"
                visible: row.head && row.lines
                width: parent.width
                height: Tokens.t(26)

                Rectangle {
                    anchors.fill: parent
                    color: ogMouse.containsMouse ? Colours.surface0 : "transparent"
                }
                Rectangle {
                    width: Tokens.t(3)
                    height: parent.height
                    color: Colours.coolant
                }
                Icon {
                    id: ogChevron

                    x: Tokens.t(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.shut ? "chevron_right" : "expand_more"
                    size: Tokens.ti(16)
                    color: Colours.coolant
                }
                Txt {
                    id: ogName

                    anchors.left: ogChevron.right
                    anchors.leftMargin: Tokens.t(6)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, ogTally.x - x - Tokens.t(40))
                    elide: Text.ElideRight
                    text: row.name
                    label: true
                    color: Colours.bright
                    font.pixelSize: Tokens.font.small
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Rectangle {
                    anchors.left: ogName.right
                    anchors.leftMargin: Tokens.t(12)
                    anchors.right: ogTally.left
                    anchors.rightMargin: Tokens.t(12)
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: Colours.alpha(Colours.coolant, 0.4)
                }
                // open / all
                Txt {
                    id: ogTally

                    objectName: "overviewTally"
                    anchors.right: parent.right
                    anchors.rightMargin: Tokens.t(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.hanging + " OPEN · " + row.size
                    label: true
                    color: Colours.coolant
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.tiny
                }
                MouseArea {
                    id: ogMouse

                    anchors.fill: parent
                    enabled: ovHead.visible
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        ShiftLog.fold(row.name);
                        Sounds.play("tick");
                    }
                }
            }
            Repeater {
                id: cardsMade

                // (by count: the row's cards stay as its orders change,
                // and take the new ones)
                model: !row.head && !row.lines ? row.orders.length : 0
                onItemAdded: row.made++
                onItemRemoved: row.made++

                Card {
                    required property int index

                    job: row.orders[index] ?? win.blank
                    x: index * (rack.cardWidth + win.rackGap)
                    width: rack.cardWidth
                    height: row.tallest
                }
            }
            Repeater {
                model: !row.head && row.lines ? row.orders.length : 0

                OverviewLine {
                    required property int index

                    readonly property int across: Math.min(win.rackColumns, 2)

                    job: row.orders[index] ?? win.blank
                    width: across > 1 ? Math.floor((lane.width - Tokens.t(4) * (across - 1)) / across) : lane.width
                    x: index * (width + Tokens.t(4))
                }
            }
        }
    }

    // An order's line on the OVERVIEW: its priority's colour in a band, the
    // title without what it is about (the group says that), its state
    // and, on a line with room for it, its id as its card has it (in a
    // narrow window the title has the room: two titles cut short read the
    // same). A click shows its card on the TAGS tab, lit.
    component OverviewLine: Item {
        id: ol

        property var job: win.blank
        readonly property color tone: job.open ? win.prioColour(job.priority) : Colours.label
        readonly property string rest: {
            const a = ShiftLog.about(job.title);
            return a !== "" ? job.title.slice(job.title.indexOf(":") + 1).trim() : job.title;
        }

        objectName: "overviewLine-" + job.id
        height: Tokens.t(26)
        opacity: job.open ? 1 : 0.6

        CutBox {
            anchors.fill: parent
            br: Tokens.t(6)
            color: olMouse.containsMouse ? Colours.surface0 : Colours.base
            borderColor: olMouse.containsMouse ? ol.tone : Colours.edge
        }
        Rectangle {
            x: 1
            y: 1
            width: Tokens.t(5)
            height: parent.height - 2
            color: Colours.alpha(ol.tone, ol.job.open ? 0.85 : 0.3)
        }
        Txt {
            objectName: "overviewTitle"
            x: Tokens.t(14)
            anchors.verticalCenter: parent.verticalCenter
            width: olState.x - x - Tokens.t(10)
            elide: Text.ElideRight
            text: ol.rest
            color: ol.job.open ? Colours.bright : Colours.text
            font.pixelSize: Tokens.font.small
            font.strikeout: !ol.job.open
        }
        Txt {
            id: olState

            objectName: "overviewState"
            anchors.right: olId.visible ? olId.left : parent.right
            anchors.rightMargin: Tokens.t(10)
            anchors.verticalCenter: parent.verticalCenter
            text: ol.job.open ? win.prioName(ol.job.priority) : "CLEARED"
            label: true
            color: ol.tone
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.tiny
        }
        // (not a label: an id is typed as it is written, in small letters)
        Txt {
            id: olId

            objectName: "overviewId"
            visible: ol.width >= Tokens.t(440)
            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(10)
            anchors.verticalCenter: parent.verticalCenter
            text: ol.job.id
            color: Colours.engraving
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.tiny
        }
        MouseArea {
            id: olMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Sounds.play("tab");
                // (its card still lit from a click just before: the id
                // does not change, so nothing would bring the card back)
                if (ShiftLog.sought === ol.job.id)
                    win.reveal();
                else
                    ShiftLog.sought = ol.job.id;
            }
        }
    }

    // A group's heading on the rack lying down: a mark and the urgency's
    // name in its colour, a rule to the page's far side, and in a chip how
    // many hang there (how many were found, while a search has words).
    // With none it is dim, and says so under the rule.
    component GroupHead: Item {
        id: gh

        property string name
        property color tone
        // the orders in the group, and how many to say (those found, or
        // those hanging)
        property int size: 0
        property int tally: 0

        objectName: "groupHead"
        height: Tokens.t(22) + (size === 0 ? Tokens.t(20) : 0)

        Item {
            width: parent.width
            height: Tokens.t(22)
            opacity: gh.tally === 0 ? 0.55 : 1

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(4)
                height: Tokens.t(12)
                color: gh.tone
            }
            Txt {
                id: ghName

                x: Tokens.t(10)
                anchors.verticalCenter: parent.verticalCenter
                text: gh.name
                label: true
                color: gh.tone
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: Tokens.font.tracking
            }
            Rectangle {
                x: ghName.x + ghName.width + Tokens.t(8)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, ghChip.x - Tokens.t(6) - x)
                height: 1
                color: Colours.alpha(gh.tone, 0.45)
            }
            CutBox {
                id: ghChip

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: ghTally.implicitWidth + Tokens.t(7) * 2
                height: Tokens.t(18)
                tl: Tokens.t(4)
                br: Tokens.t(4)
                color: Colours.alpha(gh.tone, 0.16)
                borderColor: gh.tone

                Txt {
                    id: ghTally

                    objectName: "groupTally"
                    anchors.centerIn: parent
                    text: (gh.tally < 10 ? "0" : "") + gh.tally
                    color: gh.tone
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }
        Txt {
            x: Tokens.t(10)
            y: Tokens.t(24)
            visible: gh.size === 0
            text: win.finding ? "NONE FOUND" : "NONE HANGING"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    // The time at the front of what a field holds ("06:40 …"), in cyan
    // over the field's own letters while it is a time the note will be
    // stamped with. Goes inside the field.
    component TimeMark: Text {
        id: mark

        objectName: "timeMark"
        readonly property Item field: parent
        // (not named `hit`: there are items of that id in this file, and now
        // and then it was one of those that was found)
        readonly property var stamp: /^(\s*)((?:[01]\d|2[0-3])[:.][0-5]\d)(?=\s|$)/.exec(field.text)
        readonly property int from: stamp ? stamp[1].length : 0
        readonly property int to: stamp ? from + stamp[2].length : 0
        // where the field has its first letter of it now (it scrolls
        // with the cursor)
        readonly property rect spot: {
            field.cursorRectangle;
            field.width;
            field.text;
            return field.positionToRectangle(from);
        }

        // (not over a selection: that has colours of its own)
        visible: stamp !== null && field.preeditText === "" && !(field.selectionStart < to && field.selectionEnd > from)
        // (the field gives the place inside its padding)
        x: spot.x + field.leftPadding
        y: spot.y + field.topPadding
        text: stamp ? stamp[2] : ""
        textFormat: Text.PlainText
        font: field.font
        renderType: field.renderType
        color: Colours.displayCoolant
    }

    // A small key that is held, not clicked (HoldButton's way, at a
    // card key's size).
    component MiniHold: Item {
        id: mini

        property string label
        property string icon
        property color accent: Colours.accent
        property int holdMs: 700
        property real progress: 0
        signal activated

        implicitHeight: Tokens.t(26)
        implicitWidth: Math.max(Tokens.t(64), miniFace.implicitWidth + Tokens.t(8) * 2)

        function press(): void {
            Sounds.charge();
            miniDrain.stop();
            miniFill.restart();
        }
        function release(): void {
            if (progress >= 1)
                return;
            if (miniFill.running)
                Sounds.letGo(progress);
            miniFill.stop();
            miniDrain.start();
        }

        NumberAnimation {
            id: miniFill

            target: mini
            property: "progress"
            to: 1
            duration: mini.holdMs * (1 - mini.progress)
            onFinished: if (mini.progress >= 1) {
                Sounds.stop("hold-charge");
                Sounds.play("hold-fire");
                miniDrain.start();
                mini.activated();
            }
        }
        NumberAnimation {
            id: miniDrain

            target: mini
            property: "progress"
            to: 0
            duration: 260
            easing.type: Easing.OutCubic
        }
        CutBox {
            anchors.fill: parent
            tl: Tokens.t(5)
            br: Tokens.t(5)
            color: Colours.base
            borderColor: miniMouse.containsMouse || mini.progress > 0 ? mini.accent : Colours.edge
        }
        Rectangle {
            x: 2
            y: 2
            width: (parent.width - 4) * mini.progress
            height: parent.height - 4
            color: Colours.alpha(mini.accent, 0.3)
        }
        Row {
            id: miniFace

            anchors.centerIn: parent
            spacing: Tokens.t(4)

            Icon {
                visible: mini.icon !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: mini.icon
                size: Tokens.ti(13)
                color: mini.accent
            }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: mini.label
                label: true
                color: mini.progress > 0 ? Colours.bright : Colours.text
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 1.2
            }
        }
        MouseArea {
            id: miniMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: mini.press()
            onReleased: mini.release()
            onCanceled: mini.release()
        }
    }

    // A priority to pick: its name on a key in its colour, the one picked
    // lit (no radio mark, so that the four fit on one line, in a card too).
    // A click picks without taking the focus (Tab still reaches the key):
    // whoever was writing the title or the description goes on writing.
    component PrioKey: T.Button {
        id: pk

        property string key
        property bool picked
        readonly property color tone: win.prioColour(key)

        text: win.prioName(key)
        implicitHeight: Tokens.t(26)
        implicitWidth: Math.max(Tokens.t(40), pkName.implicitWidth + Tokens.t(8) * 2)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus

        background: CutBox {
            tl: Tokens.t(5)
            br: Tokens.t(5)
            color: pk.picked ? Colours.alpha(pk.tone, pk.down ? 0.45 : 0.3) : pk.down ? Colours.surface1 : pk.hovered ? Colours.surface0 : Colours.base
            borderColor: pk.picked || pk.down || pk.visualFocus ? pk.tone : pk.hovered ? Colours.edgeStrong : Colours.edge

            FocusRing {
                on: pk.visualFocus
            }
        }
        contentItem: Item {
            Txt {
                id: pkName

                anchors.centerIn: parent
                text: pk.text
                label: true
                color: pk.picked ? Colours.bright : pk.tone
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 1.2
            }
        }
    }

    // A tag-out card: a tag with a punched eyelet at the left, a band in
    // its priority's colour, the title across the tag, its keys in a row
    // under that, and at the foot when it was hung (and cleared) and its
    // id. A cleared card goes grey and has its band struck through.
    component Card: Item {
        id: card

        objectName: "card-" + job.id
        // the order it shows (one of the file's objects)
        property var job: win.blank
        readonly property bool changing: win.changing === job.id
        // the one the launcher's search asked for
        readonly property bool lit: ShiftLog.sought === job.id
        readonly property color tone: job.open ? win.prioColour(changing ? win.draftPriority : job.priority) : Colours.label

        // the height its own writing asks for (on the rack it is its
        // row's: the tallest card's of those beside it)
        readonly property real own: Math.max(Tokens.t(76), body.implicitHeight + Tokens.t(20))

        // That height, now and not at the next frame (what a Column or a Flow
        // holds is placed only as the frame is drawn): a row used again was
        // put in its place at the height of the one it was before, and as
        // that came right every card under it moved. The inner ones first.
        function layOut(): void {
            for (const its of [cardSays, cardShots, cardFiles, cardBody, actions, estimate, idTag, foot, body])
                its.forceLayout();
        }
        Component.onCompleted: layOut()

        height: own
        opacity: job.open ? 1 : 0.6

        CutBox {
            id: face

            anchors.fill: parent
            tl: Tokens.t(10)
            br: Tokens.t(10)
            color: card.lit ? Colours.surface1 : Colours.base
            borderColor: card.lit ? Colours.bright : card.job.open ? card.tone : Colours.edge
        }
        // the band and the eyelet the tag hangs from (cut at the corner as
        // the tag is: a plain rectangle showed past the cut)
        CutBox {
            objectName: "cardBand"
            x: 1
            y: 1
            width: Tokens.t(30)
            height: parent.height - 2
            tl: face.tl - 1
            borderWidth: 0
            color: Colours.alpha(card.tone, card.job.open ? 0.85 : 0.3)

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.t(10)
                width: Tokens.t(12)
                height: width
                radius: width / 2
                color: Colours.crust
                border.color: Colours.edgeStrong
                border.width: 1
            }
            HazardStripes {
                visible: card.job.open && card.job.priority === "urgent"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Tokens.t(18)
            }
        }
        // what it says (or its fields, opened), the keys, the ID line
        Column {
            id: body

            x: Tokens.t(42)
            y: Tokens.t(10)
            width: parent.width - x - Tokens.t(14)
            spacing: Tokens.t(8)

            Column {
                id: cardBody

                visible: !card.changing
                width: parent.width
                spacing: Tokens.t(4)

                Txt {
                    objectName: "cardStatus"
                    width: parent.width
                    elide: Text.ElideRight
                    text: (card.job.open ? win.signal(card.job.priority) : "CLEARED") + " · " + win.prioName(card.job.priority)
                    label: true
                    color: card.tone
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: Tokens.font.tracking
                }
                Txt {
                    objectName: "cardHeading"
                    width: parent.width
                    text: card.job.title
                    wrapMode: Text.Wrap
                    color: card.job.open ? Colours.bright : Colours.text
                    font.pixelSize: Tokens.font.body
                    font.strikeout: !card.job.open

                    // a click on a hanging card's title opens it to change
                    MouseArea {
                        anchors.fill: parent
                        enabled: card.job.open
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: win.beginOrder(card.job)
                    }
                }
                // its description, Markdown laid out to be read: a long one
                // shut on its first lines until its key opens it
                Item {
                    id: says

                    readonly property string words: card.job.description ?? ""
                    readonly property string head: ShiftLog.start(words)
                    readonly property bool whole: win.unfolded[card.job.id] === true
                    // (ten lines of the plain words)
                    readonly property real most: Math.round(Tokens.font.small * 1.35) * 10
                    readonly property bool long: whole || head !== words || cardSays.height > most

                    objectName: "cardSaysBox"
                    visible: words !== ""
                    width: parent.width
                    height: whole ? cardSays.height : Math.min(cardSays.height, most)
                    clip: !whole

                    // (Line n of it is the description's line n, so a box of a
                    // list of tasks pressed here is that box there.)
                    Markdown {
                        id: cardSays

                        objectName: "cardSays"
                        width: parent.width
                        form: true
                        // (only what there is room for: what is cut off
                        // would be laid out all the same)
                        text: ShiftArchive.lines(says.whole ? says.words : says.head, true)
                        // (a shade under the title's: what is read second)
                        ink: Colours.label
                        px: Tokens.font.small
                        scroller: page
                        keeps: true
                        onTicked: (box, on) => ShiftLog.amend(card.job.id, {
                            description: MarkdownTasks.toggled(says.words, box, on)
                        })
                    }
                    // (fading out where it is cut)
                    Rectangle {
                        visible: says.long && !says.whole
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Tokens.t(36)
                        gradient: Gradient {
                            GradientStop {
                                position: 0
                                color: Colours.alpha(face.color, 0)
                            }
                            GradientStop {
                                position: 1
                                color: face.color
                            }
                        }
                    }
                }
                SetButton {
                    objectName: "cardUnfold"
                    visible: says.words !== "" && says.long
                    text: says.whole ? "SHOW LESS" : "SHOW ALL"
                    glyph: says.whole ? "unfold_less" : "unfold_more"
                    tone: Colours.label
                    onClicked: win.unfold(card.job.id, !says.whole)
                }
                // its pictures: a click opens one, the corner mark held
                // takes it off (held, so a slip doesn't lose it)
                Flow {
                    id: cardShots

                    visible: (card.job.shots ?? []).length > 0
                    width: parent.width
                    topPadding: Tokens.t(2)
                    spacing: Tokens.t(6)

                    Repeater {
                        model: card.job.shots ?? []

                        OrderShot {
                            required property string modelData

                            name: modelData
                            removable: true
                            onRemoved: {
                                ShiftLog.removeShot(card.job.id, modelData);
                                Sounds.play("lever-off");
                            }
                        }
                    }
                }
                // its other files, a row each
                Column {
                    id: cardFiles

                    objectName: "cardFiles"
                    visible: (card.job.files ?? []).length > 0
                    width: parent.width
                    topPadding: Tokens.t(2)
                    spacing: Tokens.t(4)

                    Repeater {
                        model: card.job.files ?? []

                        EnclosureRow {
                            required property string modelData

                            width: cardFiles.width
                            form: true
                            store: ShiftLog.papers
                            file: modelData
                            onTakenOff: ShiftLog.removeFile(card.job.id, file)
                        }
                    }
                }
            }
            // ---- the card opened (made only then): its title, description,
            // time to complete and priority, and under them SAVE and CANCEL
            Loader {
                objectName: "cardEditor"
                active: card.changing
                visible: active
                width: parent.width

                sourceComponent: Column {
                    spacing: Tokens.t(8)

                    // (the drafts are the pane's: the card may have been made
                    // again while it was being changed. Opened anew, its title
                    // is picked, to type over.)
                    Component.onCompleted: {
                        titleIn.text = win.draftTitle;
                        descIn.text = win.draftText;
                        estimateIn.text = win.draftEstimate;
                        titleIn.forceActiveFocus();
                        if (win.draftTitle === card.job.title)
                            titleIn.selectAll();
                    }

                    Column {
                        id: editBody

                        width: parent.width
                        spacing: Tokens.t(6)

                        SetField {
                            id: titleIn

                            objectName: "cardTitle"
                            width: parent.width
                            scratch: true
                            hint: "Its title"
                            onTextEdited: win.draftTitle = text
                            onAccepted: win.endOrder(true)
                            Keys.onEscapePressed: win.endOrder(false)
                            Keys.onTabPressed: descIn.forceActiveFocus()
                        }
                        Rectangle {
                            objectName: "cardDescriptionBox"
                            width: parent.width
                            height: Math.max(Tokens.t(64), descIn.implicitHeight)
                            color: Colours.display
                            border.width: 1
                            border.color: descIn.activeFocus ? Colours.coolant : Colours.displayEdge

                            TextEdit {
                                id: descIn

                                Keys.forwardTo: [descInVim]

                                VimField {
                                    id: descInVim
                                    px: n => Tokens.t(n)
                                }

                                objectName: "cardDescription"
                                anchors.fill: parent
                                padding: Tokens.t(8)
                                wrapMode: TextEdit.Wrap
                                textFormat: TextEdit.PlainText
                                color: Colours.displayText
                                selectionColor: Colours.coolant
                                selectedTextColor: Colours.crust
                                selectByMouse: true
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                                onTextChanged: if (card.changing)
                                    win.draftText = text
                                Keys.onEscapePressed: win.endOrder(false)
                                Keys.onTabPressed: estimateIn.forceActiveFocus()
                                Keys.onPressed: event => {
                                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                                        win.endOrder(true);
                                        event.accepted = true;
                                    }
                                }
                            }
                            Txt {
                                x: descIn.padding
                                y: descIn.padding
                                width: parent.width - x * 2
                                visible: descIn.text === "" && descIn.preeditText === ""
                                text: "A description, if it needs one (Ctrl+Enter saves)"
                                elide: Text.ElideRight
                                color: Colours.displayLabel
                                font.pixelSize: Tokens.font.small
                                font.italic: true
                            }
                        }
                        // how long it should take: free text, kept short
                        SetField {
                            id: estimateIn

                            objectName: "cardEstimateField"
                            width: parent.width
                            scratch: true
                            hint: "Time to complete (2 h, 30 min, half a day)"
                            maximumLength: ShiftLog.estimateLength
                            onTextEdited: win.draftEstimate = text
                            onAccepted: win.endOrder(true)
                            Keys.onEscapePressed: win.endOrder(false)
                            Keys.onTabPressed: titleIn.forceActiveFocus()
                        }
                        // (wraps only in a card far narrower than the window lets
                        // one be)
                        Flow {
                            width: parent.width
                            spacing: Tokens.t(6)

                            Repeater {
                                model: ShiftLog.priorities

                                PrioKey {
                                    required property var modelData

                                    objectName: "cardPrio-" + modelData.key
                                    key: modelData.key
                                    picked: win.draftPriority === modelData.key
                                    onClicked: {
                                        win.draftPriority = modelData.key;
                                        Sounds.play("tick");
                                    }
                                }
                            }
                        }
                    }
                    // ---- its keys, in a row: SAVE and CANCEL while it is open
                    Row {
                        objectName: "cardEditKeys"
                        spacing: Tokens.t(6)

                        SetButton {
                            objectName: "cardSave"
                            text: "SAVE"
                            glyph: "check"
                            tone: Colours.coolant
                            onClicked: win.endOrder(true)
                        }
                        SetButton {
                            objectName: "cardCancel"
                            text: "CANCEL"
                            glyph: "close"
                            tone: Colours.label
                            onClicked: win.endOrder(false)
                        }
                    }
                }
            }
            // (out of sight, not just faded, while it is open: keys left
            // there took the hover off SAVE and CANCEL)
            Flow {
                id: actions

                objectName: "cardKeys"
                visible: !card.changing
                width: parent.width
                // (close: the five of them on one line in the narrowest card)
                spacing: Tokens.t(4)

                SetButton {
                    id: tagKey

                    objectName: "cardTag"
                    text: card.job.open ? "CLEAR TAG" : "HANG TAG"
                    glyph: card.job.open ? "task_alt" : "label"
                    tone: card.job.open ? Colours.coolant : Colours.hazard
                    onClicked: {
                        ShiftLog.setOpen(card.job.id, !card.job.open);
                        Sounds.play(card.job.open ? "lever-off" : "lever-on");
                    }
                }
                // the shot in hand onto this card, or else the clipboard's
                // picture (a key with no word, to keep the row on one line)
                SetButton {
                    id: shotKey

                    objectName: "cardShot"
                    visible: card.job.open
                    width: Tokens.t(30)
                    glyph: ShiftLog.offered !== "" ? "add_photo_alternate" : "content_paste"
                    tone: ShiftLog.offered !== "" ? Colours.hazard : Colours.label
                    tip: ShiftLog.offered !== "" ? "ATTACH SHOT: the shot in hand onto this card" : "PASTE SHOT: the clipboard's picture onto this card"
                    Accessible.name: ShiftLog.offered !== "" ? "ATTACH SHOT" : "PASTE SHOT"
                    onClicked: {
                        if (ShiftLog.offered === "")
                            ShiftLog.pasteShot(card.job.id);
                        else if (ShiftLog.takeOffered(card.job.id))
                            Sounds.play("lever-on");
                    }
                }
                // any file onto it
                SetButton {
                    objectName: "cardAttach"
                    visible: card.job.open
                    width: Tokens.t(30)
                    glyph: "attach_file"
                    tone: Colours.label
                    tip: "ATTACH FILES: copies of the files you pick, kept with this card"
                    Accessible.name: "ATTACH FILES"
                    onClicked: ShiftLog.pickFiles(card.job)
                }
                // a hanging card: the pencil opens it to change, and a
                // small SCRAP, held, takes away one hung by mistake
                SetButton {
                    id: editKey

                    objectName: "cardEdit"
                    visible: card.job.open
                    width: Tokens.t(30)
                    glyph: "edit"
                    tip: "Change the title, description, time to complete and priority"
                    onClicked: win.beginOrder(card.job)
                }
                MiniHold {
                    objectName: "cardScrap"
                    visible: card.job.open
                    label: "SCRAP"
                    icon: "delete"
                    onActivated: {
                        if (win.changing === card.job.id)
                            win.changing = "";
                        ShiftLog.removeOrder(card.job.id);
                    }
                }
                // The order's timer (after SCRAP, so that in the
                // narrowest card it is the one that goes to a line of its
                // own): a press starts it, stopping the one that runs on
                // another card, and while it runs the key is the counter;
                // a press then stops it, and its minutes go on the time to
                // clear. The counter is worked out from the stamp, and
                // steps only while the window is up.
                SetButton {
                    id: timerKey

                    readonly property bool running: card.job.timing > 0
                    // (now, as of the last step)
                    property real now: Date.now()

                    objectName: "cardTimer"
                    visible: card.job.open
                    // (in steps: digits of other widths do not move the
                    // keys after it at every second)
                    width: running ? Math.ceil(implicitWidth / Tokens.t(8)) * Tokens.t(8) : Tokens.t(30)
                    glyph: running ? "stop_circle" : "timer"
                    text: running ? ShiftLog.counter(ShiftLog.timedFor(card.job, now)) : ""
                    tone: running ? Colours.hazard : Colours.label
                    tip: running ? "STOP TIMER: its time goes on this card's time to clear" : "START TIMER: time the work on this order (the one running on another card stops)"
                    Accessible.name: running ? "STOP TIMER" : "START TIMER"
                    onRunningChanged: now = Date.now()
                    onClicked: {
                        if (running ? ShiftLog.stopTimer(card.job.id) : ShiftLog.startTimer(card.job.id))
                            Sounds.play(running ? "lever-on" : "lever-off");
                    }

                    Timer {
                        running: timerKey.running && timerKey.visible && ShiftLog.windowOpen
                        interval: 1000
                        repeat: true
                        triggeredOnStart: true
                        onTriggered: timerKey.now = Date.now()
                    }
                }
                // The order to the assistant: a new Claude Code tab in its
                // window with the order written out and its pictures
                // attached, for you to send (ShiftLog.hand).
                SetButton {
                    objectName: "cardAssistant"
                    visible: card.job.open && Config.assistant.enabled
                    width: Tokens.t(30)
                    glyph: "forum"
                    tone: Colours.peach
                    tip: "HAND TO ASSISTANT: a new Claude Code tab with this order and its pictures laid out to send (Enter there sends it)"
                    Accessible.name: "HAND TO ASSISTANT"
                    onClicked: {
                        const no = ShiftLog.hand(card.job.id);
                        if (no !== "")
                            Toasts.show("Shift log", "Not handed to the assistant: " + no, "forum", "warn", 5000, "app:shiftlog");
                    }
                }
                // a cleared one's report: what was done, the time it hung
                // and the time the work took (lit when a summary is written;
                // a key with no word, to keep the row on one line in the
                // narrowest card)
                SetButton {
                    objectName: "cardReport"
                    visible: !card.job.open
                    width: Tokens.t(30)
                    Accessible.name: "REPORT"
                    glyph: win.reading === card.job.id ? "expand_less" : "assignment_turned_in"
                    tone: (card.job.summary ?? "") !== "" ? Colours.coolant : Colours.label
                    tip: "REPORT: what was done, how long it hung and how long the work took"
                    onClicked: win.readReport(card.job.id)
                }
                // scrapping a cleared one is held, so a slip doesn't lose it
                HoldButton {
                    objectName: "cardScrap"
                    visible: !card.job.open
                    width: Tokens.t(110)
                    height: Tokens.t(26)
                    label: "SCRAP"
                    icon: "delete"
                    accent: Colours.accent
                    holdMs: 700
                    onActivated: ShiftLog.removeOrder(card.job.id)
                }
            }
            // ---- the report, under the keys: a readout on the glass, the
            // time from hung to cleared, the summary, which its pencil
            // opens to write, and the time to clear at the foot
            Loader {
                active: !card.job.open && win.reading === card.job.id
                visible: active
                width: parent.width

                sourceComponent: Display {
                    id: report

                    objectName: "cardReportBox"
                    width: parent.width
                    padX: Tokens.t(10)
                    padY: Tokens.t(8)
                    cut: Tokens.t(6)

                    readonly property bool writing: win.summing === card.job.id

                    Column {
                        width: report.width - report.padX * 2
                        spacing: Tokens.t(6)

                        // COMPLETION REPORT .... HUNG FOR 3 D 4 H  [pencil]
                        Item {
                            id: reportHead

                            // The time is what is read here: in a card too
                            // narrow for both, the heading gives way (REPORT)
                            // and the time is whole.
                            readonly property bool tight: reportFull.implicitWidth + reportAll.implicitWidth + reportPen.width + Tokens.t(32) > width

                            width: parent.width
                            height: Math.max(reportName.implicitHeight, reportPen.height)

                            Rectangle {
                                width: Tokens.t(3)
                                height: parent.height
                                color: Colours.displayCoolant
                            }
                            // (the long heading and the time spread out,
                            // only to measure them)
                            Txt {
                                id: reportAll

                                visible: false
                                text: reportHung.text
                                label: true
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: Tokens.font.tracking
                            }
                            Txt {
                                id: reportFull

                                visible: false
                                text: "COMPLETION REPORT"
                                label: true
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: Tokens.font.tracking
                            }
                            Txt {
                                id: reportName

                                objectName: "cardReportName"
                                x: Tokens.t(8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: reportHead.tight ? "REPORT" : "COMPLETION REPORT"
                                label: true
                                color: Colours.displayCoolant
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: Tokens.font.tracking
                            }
                            Txt {
                                id: reportHung

                                objectName: "cardHungFor"
                                anchors.right: reportPen.left
                                anchors.rightMargin: Tokens.t(8)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, reportPen.x - reportName.x - reportName.width - Tokens.t(24))
                                elide: Text.ElideRight
                                text: "HUNG FOR " + (ShiftLog.hungFor(card.job) || "-")
                                label: true
                                color: Colours.displayHazard
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.tiny
                                // (closer set in the narrowest card: whole)
                                font.letterSpacing: reportHead.tight ? 0 : Tokens.font.tracking
                            }
                            SetButton {
                                id: reportPen

                                objectName: "cardSummaryEdit"
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !report.writing
                                width: Tokens.t(30)
                                glyph: "edit"
                                tip: "Write what was done"
                                onClicked: win.beginSummary(card.job)
                            }
                        }
                        Txt {
                            objectName: "cardSummary"
                            visible: !report.writing
                            width: parent.width
                            text: (card.job.summary ?? "") !== "" ? card.job.summary : "NO SUMMARY WRITTEN"
                            wrapMode: Text.Wrap
                            color: (card.job.summary ?? "") !== "" ? Colours.displayText : Colours.displayLabel
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.small
                        }
                        // writing it: Ctrl+Enter or SAVE keeps it, Escape
                        // leaves it as it was
                        Rectangle {
                            visible: report.writing
                            width: parent.width
                            height: Math.max(Tokens.t(64), summaryIn.implicitHeight)
                            color: Colours.crust
                            border.width: 1
                            border.color: summaryIn.activeFocus ? Colours.displayCoolant : Colours.displayEdge

                            TextEdit {
                                id: summaryIn

                                objectName: "cardSummaryIn"

                                Keys.forwardTo: [summaryVim]

                                VimField {
                                    id: summaryVim

                                    px: n => Tokens.t(n)
                                }

                                anchors.fill: parent
                                padding: Tokens.t(8)
                                wrapMode: TextEdit.Wrap
                                textFormat: TextEdit.PlainText
                                color: Colours.displayText
                                selectionColor: Colours.displayCoolant
                                selectedTextColor: Colours.crust
                                selectByMouse: true
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                                // (made again with its card while it is
                                // written in: the cursor back at the end, not
                                // before what was typed)
                                Component.onCompleted: if (report.writing) {
                                    text = win.draftSummary;
                                    forceActiveFocus();
                                    cursorPosition = length;
                                }
                                onTextChanged: if (report.writing)
                                    win.draftSummary = text
                                Keys.onEscapePressed: win.endSummary(false)
                                Keys.onPressed: event => {
                                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                                        win.endSummary(true);
                                        event.accepted = true;
                                    }
                                }

                                Connections {
                                    target: report

                                    function onWritingChanged(): void {
                                        if (!report.writing)
                                            return;
                                        summaryIn.text = win.draftSummary;
                                        summaryIn.forceActiveFocus();
                                        summaryIn.cursorPosition = summaryIn.length;
                                    }
                                }
                            }
                            Txt {
                                x: summaryIn.padding
                                y: summaryIn.padding
                                width: parent.width - x * 2
                                visible: summaryIn.text === "" && summaryIn.preeditText === ""
                                text: "What was fixed or built (Ctrl+Enter saves)"
                                elide: Text.ElideRight
                                color: Colours.displayLabel
                                font.pixelSize: Tokens.font.small
                                font.italic: true
                            }
                        }
                        Row {
                            visible: report.writing
                            spacing: Tokens.t(6)

                            SetButton {
                                objectName: "cardSummarySave"
                                text: "SAVE"
                                glyph: "check"
                                tone: Colours.coolant
                                onClicked: win.endSummary(true)
                            }
                            SetButton {
                                objectName: "cardSummaryCancel"
                                text: "CANCEL"
                                glyph: "close"
                                tone: Colours.label
                                onClicked: win.endSummary(false)
                            }
                        }
                        ClearTime {
                            objectName: "cardClearTime"
                            width: parent.width
                            value: card.job.spent ?? ""
                            writing: win.timing === card.job.id
                            draft: win.draftSpent
                            onBegin: win.beginSpent(card.job)
                            onEdited: text => win.draftSpent = text
                            onEnd: (save, left) => win.endSpent(save, left)
                        }
                    }
                }
            }
            // ---- when it was hung (and cleared), how long it should take,
            // and its id: a click copies that, to paste where the order is
            // to be named (crit-shell ipc call shiftlog clear <id>, a
            // message to Claude)
            Flow {
                id: foot

                width: parent.width
                spacing: Tokens.t(12)

                Txt {
                    text: "HUNG " + win.when(card.job.created)
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    visible: !card.job.open
                    text: "CLEARED " + win.when(card.job.closed)
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                // how long it should take, if it says (a click opens the
                // card to change it; opened, its field has it)
                Row {
                    id: estimate

                    objectName: "cardEstimate"
                    visible: (card.job.estimate ?? "") !== "" && !card.changing
                    spacing: Tokens.t(4)

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "timer"
                        size: Tokens.ti(12)
                        color: card.tone
                    }
                    Txt {
                        text: "TO COMPLETE " + (card.job.estimate ?? "").toUpperCase()
                        label: true
                        color: card.tone
                        font.pixelSize: Tokens.font.tiny

                        MouseArea {
                            anchors.fill: parent
                            enabled: card.job.open
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: win.beginOrder(card.job)
                        }
                    }
                }
                // the time the work has taken so far, on a hanging card
                // (its timer's, or written with `shiftlog spent`; a
                // cleared card has it on its report)
                Txt {
                    objectName: "cardSpent"
                    visible: card.job.open && (card.job.spent ?? "") !== "" && !card.changing
                    text: "SO FAR " + (card.job.spent ?? "").toUpperCase()
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Item {
                    objectName: "cardId"
                    width: idTag.implicitWidth
                    height: idTag.implicitHeight

                    Row {
                        id: idTag

                        spacing: Tokens.t(4)

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "content_copy"
                            size: Tokens.ti(12)
                            color: idMouse.containsMouse ? Colours.coolant : Colours.engraving
                        }
                        Txt {
                            text: "ID " + card.job.id
                            font.family: Tokens.font.mono
                            color: idMouse.containsMouse ? Colours.coolant : Colours.engraving
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    MouseArea {
                        id: idMouse

                        anchors.fill: parent
                        anchors.margins: -Tokens.t(4)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.copyId(card.job.id)
                    }
                }
            }
        }
    }
}
