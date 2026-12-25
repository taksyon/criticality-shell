// modules/shiftlog/ShiftLogPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE SHIFT LOG: the operator's logbook and the work orders
// (services/ShiftLog). Under the header, three tabs, one shown at a time
// across the window: WORK ORDERS (what hangs a new one), LOG and NOTES.
//   - The LOG: a page a day, each note under the time it was
//     made. PREV and NEXT turn the page, TODAY goes back to now, CALENDAR
//     opens the shift calendar on the same day. Type on the line at the
//     foot and Enter to write; a note starting with a time ("06:40 …")
//     is stamped with it, which is how a missed note goes in late. Click a
//     note (or its pencil) to change it (emptied, it goes); the cross
//     takes it out. A time typed at the front of a line shows in cyan
//     while it is one the note will be stamped with.
//   - NOTES: one page of free-form text,
//     not dated, shown rendered as Markdown; the EDIT key in its title
//     bar makes it the text to type in (written to its file as you type)
//     until it is pressed again, or Escape.
//   - The WORK ORDERS tab: what hangs a new one, and its search at the
//     right of the tabs' row. Under the tabs, whichever is shown, across
//     the window, the to-dos hung as tag-out cards. In
//     a window standing up they are one to a row, the most pressing first
//     and, among equals, the newest; in one lying down they hang in groups
//     by urgency, one group under another, each a heading across the page
//     and its cards in rows under it, its cleared cards last. A
//     card has a
//     title and, under it, a description if it was given one; its pencil
//     key (or a click on the title) opens it to change the two and its
//     priority: Enter in the title or Ctrl+Enter in the description
//     saves, Escape leaves it as it was. A new one is hung from the title
//     box over the cards (Enter, or the HANG key beside it, lit once
//     there is a title), with the description box under it
//     (Ctrl+Enter there hangs it too; Tab goes between them). CLEAR TAG closes one and stamps
//     when; a cleared card can be hung again, or held to scrap it for
//     good, and its REPORT key opens what was done and how long it took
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
// click on a picture opens it; its corner mark, held, takes it off.
//
// With shiftlog.sync set, the header's SYNC key carries the work orders
// to and from that file in a git checkout (ShiftLog.sync), its legend
// how the last sync went and why not under the title.
//
// The whole of it is one page that scrolls: the header, the tabs (a box
// of one height, the log with a scroll of its own for a long day) and
// every card.
//   crit-shell ipc call shiftlog toggle | open | close | today | day <day>
Item {
    id: win

    // Escape with nothing of the pane's own left to back out of. No
    // window acts on it: Escape does not shut a window.
    signal dismissed

    readonly property date pageDate: ShiftLog.day(ShiftLog.page)
    readonly property bool onToday: ShiftLog.page === ShiftLog.key(Time.now)
    readonly property var notes: ShiftLog.entries(ShiftLog.page)
    readonly property var cards: {
        ShiftLog.orders;
        return ShiftLog.search(searching ? words : "", true);
    }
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
    // the note being changed, by id
    property string editing: ""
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
    // the notes page taking typing (its EDIT key); otherwise it shows
    // them rendered as Markdown
    property bool notesEditing: false
    function editNotes(on: bool): void {
        notesEditing = on;
        Sounds.play("tick");
        if (on) {
            padText.forceActiveFocus();
            padText.keepCursor();
        } else {
            page.forceActiveFocus();
        }
    }
    // the tabs' box, from the tabs to the log's entry line: one height
    // whatever the window's (a long new description makes the work
    // orders' higher), the page under it being the cards'
    readonly property real logHeight: Tokens.t(248)
    // The cards in groups by urgency, one group under another: in a
    // window lying down. A group is a heading the page's width and its
    // cards in rows under it, as many to a row as have room for a row of
    // a card's keys, the cards of a row one height.
    readonly property bool grouped: width > height
    readonly property real rackGap: Tokens.t(16)
    readonly property int rackColumns: grouped ? Math.max(1, Math.floor((width - Tokens.t(40) + rackGap) / (Tokens.t(350) + rackGap))) : 1
    // the rack's groups { key, name, cards }, the most pressing first
    // (standing up: one group with no name, every card, one to a row)
    readonly property var racks: grouped ? ShiftLog.priorities.slice().reverse().map(p => ({
                key: p.key,
                name: p.name,
                cards: cards.filter(o => o.priority === p.key)
            })) : [
        {
            key: "",
            name: "",
            cards: cards
        }
    ]
    // a card's item, by its order's id (null: not on the rack)
    function cardItem(id: string): Item {
        const name = "card-" + id;
        // (the rack's list, a group, its rows, a card)
        const walk = (it, depth) => {
            if (it.objectName === name)
                return it;
            if (depth < 3)
                for (const k of it.children) {
                    const found = walk(k, depth + 1);
                    if (found)
                        return found;
                }
            return null;
        };
        return walk(rackList, 0);
    }
    // the work order being changed, by id, and what its card's fields
    // hold: kept here, since every card is made again when any order
    // changes (the file, a picture arriving)
    property string changing: ""
    property string draftTitle: ""
    property string draftText: ""
    property string draftPriority: "normal"
    property string draftEstimate: ""

    function beginOrder(o: var): void {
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
        if (save && id !== "" && ShiftLog.amend(id, {
            title: draftTitle,
            description: draftText,
            priority: draftPriority,
            estimate: draftEstimate
        }))
            Sounds.play("key-up");
        // the keys back to the new order's title, if it is in view: with
        // the page scrolled past it, what was typed next would go into a
        // box nobody sees (and Enter would hang it)
        const top = right.y + order.y;
        if (win.ordersUp && top + order.height > page.contentY && top < page.contentY + page.height)
            order.forceActiveFocus();
        else
            page.forceActiveFocus();
    }
    // the rack's tab: "tags", the cards, or "overview", every order a line
    // in groups by what its title is about (ShiftLog.groupsOf)
    property string rackTab: "tags"
    readonly property var overview: rackTab === "overview" ? ShiftLog.groupsOf(cards) : []
    // A cleared card's report, opened by its REPORT key (one at a time):
    // what was done and how long it took. `summing`: the card whose
    // summary is being written, kept here as `changing` is.
    property string reading: ""
    property string summing: ""
    property string draftSummary: ""
    function readReport(id: string): void {
        if (summing !== "")
            endSummary(false);
        reading = reading === id ? "" : id;
        Sounds.play("tick");
    }
    function beginSummary(o: var): void {
        reading = o.id;
        draftSummary = o.summary ?? "";
        summing = o.id;
        Sounds.play("tick");
    }
    function endSummary(save: bool): void {
        const id = summing;
        summing = "";
        if (save && id !== "" && ShiftLog.setSummary(id, draftSummary))
            Sounds.play("key-up");
        page.forceActiveFocus();
    }
    // the shot bar (a shot in hand) into view: it is part of the page
    function showShotBar(): void {
        const top = right.y + shotBar.y - Tokens.t(8);
        if (page.contentY > top)
            page.contentY = Math.max(0, top);
    }
    // the card the launcher's search asked for: in view, lit a while
    function reveal(): void {
        if (ShiftLog.sought === "")
            return;
        // (the cards are on the TAGS tab)
        if (rackTab !== "tags") {
            rackTab = "tags";
            Qt.callLater(win.reveal);
            return;
        }
        // (a search here that hides it is put away first)
        if (searching && !cards.some(o => o.id === ShiftLog.sought)) {
            search(false);
            Qt.callLater(win.reveal);
            return;
        }
        const it = cardItem(ShiftLog.sought);
        if (it)
            page.contentY = Math.max(0, Math.min(it.mapToItem(page.contentItem, 0, 0).y - Tokens.t(8), page.contentHeight - page.height));
        soughtAway.restart();
    }
    Connections {
        target: ShiftLog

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
            if (ShiftLog.shotError !== "" && (!win.ordersUp || page.contentY > right.y + shotBar.y + shotBar.height))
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
            page.forceActiveFocus();
        else
            entry.forceActiveFocus();
        ShiftLog.pane = win;
        Qt.callLater(reveal);
    }
    Component.onDestruction: {
        ShiftLog.flushNotes();
        if (ShiftLog.pane === win)
            ShiftLog.pane = null;
    }

    // the page: everything on it scrolls as one (what is written in it is
    // put on the sheet inside, so places are taken from `page`)
    Flickable {
        id: page

        Coast {
            target: page
        }

        objectName: "shiftPage"
        anchors.fill: parent
        focus: true
        clip: true
        contentHeight: rack.y + rack.height + Tokens.t(20)
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: SetScrollBar {}
        Keys.onEscapePressed: win.dismissed()

        // ---- header ------------------------------------------------------
        Item {
            id: header

            objectName: "shiftHeader"
            x: Tokens.t(20)
            y: Tokens.t(16)
            width: page.width - Tokens.t(40)
            // the keys sit beside the title when they fit, under it when
            // the window is narrow or the text large; the height follows
            readonly property bool stacked: titles.x + Math.max(titleTxt.implicitWidth, subTxt.implicitWidth) + Tokens.t(16) + nav.implicitWidth > width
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
                    visible: ShiftLog.syncFile !== "" && (ShiftLog.syncState === "refused" || ShiftLog.syncState === "failed")
                    width: parent.width
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: "SYNC: " + ShiftLog.syncSaid
                    color: Colours.accent
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                id: nav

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
                // the orders carried to and from shiftlog.sync's file; the
                // key's legend is how the last sync went
                SetButton {
                    objectName: "shiftSync"
                    visible: ShiftLog.syncFile !== ""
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
                    tip: ShiftLog.syncAt > 0 && !ShiftLog.syncing ? `${ShiftLog.syncLine()} (${Qt.formatDateTime(new Date(ShiftLog.syncAt), "hh:mm")}): sync again with ${ShiftLog.syncFile}` : "Merge the work orders with " + ShiftLog.syncFile + ", then commit and push it"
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
            // (on the work orders, as high as the new order's boxes, if a
            // long description makes them higher)
            height: win.ordersUp ? Math.max(win.logHeight, right.height) : win.logHeight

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
                                page.forceActiveFocus();
                            else
                                entry.forceActiveFocus();
                        }
                    }
                }
            }

            Rectangle {
                y: leaves.height + Tokens.t(6)
                width: parent.width
                height: parent.height - y - (win.notesUp ? 0 : entry.height + Tokens.t(8))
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
                        text: ShiftLog.notes
                        ink: Colours.displayText
                        px: Tokens.font.body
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
                            color: note.changing ? Colours.surface0 : hit.containsMouse ? Colours.surface1 : "transparent"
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
                            onClicked: {
                                win.editing = note.modelData.id;
                                Sounds.play("tick");
                            }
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
                                text = note.modelData.at + " " + note.modelData.text;
                                forceActiveFocus();
                                selectAll();
                            }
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
                                onClicked: {
                                    win.editing = note.modelData.id;
                                    Sounds.play("tick");
                                }
                            }
                        }
                        // strike it out
                        Icon {
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.t(14)
                            y: Tokens.t(8)
                            text: "close"
                            size: 18
                            visible: hit.containsMouse || strike.containsMouse || pencil.containsMouse || note.changing
                            color: strike.containsMouse ? Colours.accent : Colours.label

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
                anchors.bottom: parent.bottom
                visible: !win.notesUp && !win.ordersUp
                width: parent.width
                implicitHeight: Tokens.t(32)
                scratch: true

                TimeMark {}

                hint: win.onToday ? "Log an entry, Enter to write it (06:40 … to stamp it earlier)" : "An entry for this day: 06:40 … stamps it with a time"
                onAccepted: {
                    win.write(text);
                    text = "";
                    list.positionViewAtEnd();
                }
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
                    text: win.searching && win.words.trim() !== "" ? win.cards.length + " FOUND" : ""
                    label: true
                    color: win.searching && win.words.trim() !== "" ? Colours.coolant : Colours.label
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
                        Keys.onPressed: event => {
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
                Keys.onTabPressed: orderDesc.forceActiveFocus()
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
                height: Math.max(Tokens.t(48), orderDesc.implicitHeight, win.logHeight - y - Tokens.t(6) - prios.height - (shotBar.height > 0 ? shotBar.height + Tokens.t(8) : 0))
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
                    Keys.onTabPressed: order.forceActiveFocus()
                    Keys.onPressed: event => {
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
                        source: ShiftLog.offered !== "" ? "file://" + encodeURI(ShiftLog.shotPath(ShiftLog.offered)) : ""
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

        // ---- the rack: the cards, under the log and the new order's boxes,
        // across the page
        Item {
            id: rack

            objectName: "orderRack"
            x: left.x
            y: left.y + left.height + Tokens.t(16)
            width: page.width - Tokens.t(40)
            // a card's width: the cards of a row share the rack's
            readonly property real cardWidth: Math.floor((width - win.rackGap * (win.rackColumns - 1)) / win.rackColumns)

            height: rackTabs.height + Tokens.t(12) + Math.max(win.rackTab === "tags" ? rackList.height : overviewList.height, Tokens.t(60))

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

            // ---- the overview: a group a title prefix, folded by a click
            // on its heading; a click on a line shows its card
            Column {
                id: overviewList

                objectName: "overviewList"
                visible: win.rackTab === "overview"
                y: rackTabs.height + Tokens.t(12)
                width: rack.width
                spacing: Tokens.t(14)

                Repeater {
                    model: win.overview

                    Column {
                        id: og

                        required property var modelData
                        readonly property bool shut: ShiftLog.folded[modelData.name] === true

                        objectName: "overview-" + modelData.name
                        width: overviewList.width
                        spacing: Tokens.t(4)

                        // > PANELS ------------------------------ [02/05]
                        Item {
                            objectName: "overviewHead"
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
                                text: og.shut ? "chevron_right" : "expand_more"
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
                                text: og.modelData.name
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
                                text: og.modelData.orders.filter(o => o.open).length + " OPEN · " + og.modelData.orders.length
                                label: true
                                color: Colours.coolant
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.tiny
                            }
                            MouseArea {
                                id: ogMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    ShiftLog.fold(og.modelData.name);
                                    Sounds.play("tick");
                                }
                            }
                        }
                        Flow {
                            visible: !og.shut
                            width: parent.width
                            spacing: Tokens.t(4)

                            Repeater {
                                model: og.shut ? [] : og.modelData.orders

                                OverviewLine {
                                    width: win.rackColumns > 1 ? Math.floor((overviewList.width - Tokens.t(4) * (Math.min(win.rackColumns, 2) - 1)) / Math.min(win.rackColumns, 2)) : overviewList.width
                                }
                            }
                        }
                    }
                }
            }

            Column {
                id: rackList

                visible: win.rackTab === "tags"
                y: rackTabs.height + Tokens.t(12)
                width: rack.width
                spacing: Tokens.t(20)

                Repeater {
                    model: win.racks

                    Column {
                        id: group

                        required property var modelData

                        objectName: "group-" + modelData.key
                        width: rack.width
                        spacing: Tokens.t(8)

                        GroupHead {
                            visible: group.modelData.key !== ""
                            width: parent.width
                            name: group.modelData.name
                            tone: win.prioColour(group.modelData.key)
                            cards: group.modelData.cards
                        }
                        Flow {
                            id: groupRows

                            // the height of the row a card is in: its
                            // tallest card's own
                            function rowHeight(i: int): real {
                                const from = i - i % win.rackColumns;
                                // (asked again as the cards are made)
                                let most = made * 0;
                                for (let k = from; k < from + win.rackColumns && k < groupCards.count; k++)
                                    most = Math.max(most, groupCards.itemAt(k)?.own ?? 0);
                                return most;
                            }

                            // how many times a card was made or went
                            property int made: 0

                            visible: group.modelData.cards.length > 0
                            width: parent.width
                            // (standing up the cards are as close as
                            // they were: there is nothing beside them)
                            spacing: win.grouped ? win.rackGap : Tokens.t(8)

                            Repeater {
                                id: groupCards

                                model: group.modelData.cards
                                onItemAdded: groupRows.made++
                                onItemRemoved: groupRows.made++

                                Card {
                                    required property int index

                                    width: rack.cardWidth
                                    // (one to a row: its own, and nothing asked of the others)
                                    height: win.rackColumns > 1 ? Math.max(own, groupRows.rowHeight(index)) : own
                                }
                            }
                        }
                    }
                }
            }
            // (standing up: the groups say it themselves)
            Txt {
                x: (rack.width - width) / 2
                y: rackTabs.height + Tokens.t(36)
                visible: win.cards.length === 0 && (!win.grouped || win.rackTab === "overview")
                text: win.searching && win.words.trim() !== "" ? "NONE FOUND" : "NO WORK ORDERS"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.small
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

        required property var modelData
        readonly property color tone: modelData.open ? win.prioColour(modelData.priority) : Colours.label
        readonly property string rest: {
            const a = ShiftLog.about(modelData.title);
            return a !== "" ? modelData.title.slice(modelData.title.indexOf(":") + 1).trim() : modelData.title;
        }

        objectName: "overviewLine-" + modelData.id
        height: Tokens.t(26)
        opacity: modelData.open ? 1 : 0.6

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
            color: Colours.alpha(ol.tone, ol.modelData.open ? 0.85 : 0.3)
        }
        Txt {
            objectName: "overviewTitle"
            x: Tokens.t(14)
            anchors.verticalCenter: parent.verticalCenter
            width: olState.x - x - Tokens.t(10)
            elide: Text.ElideRight
            text: ol.rest
            color: ol.modelData.open ? Colours.bright : Colours.text
            font.pixelSize: Tokens.font.small
            font.strikeout: !ol.modelData.open
        }
        Txt {
            id: olState

            objectName: "overviewState"
            anchors.right: olId.visible ? olId.left : parent.right
            anchors.rightMargin: Tokens.t(10)
            anchors.verticalCenter: parent.verticalCenter
            text: ol.modelData.open ? win.prioName(ol.modelData.priority) : "CLEARED"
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
            text: ol.modelData.id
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
                if (ShiftLog.sought === ol.modelData.id)
                    win.reveal();
                else
                    ShiftLog.sought = ol.modelData.id;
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
        property var cards: []
        readonly property bool finding: win.searching && win.words.trim() !== ""
        readonly property int tally: finding ? cards.length : cards.filter(o => o.open).length

        objectName: "groupHead"
        height: Tokens.t(22) + (cards.length === 0 ? Tokens.t(20) : 0)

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
            visible: gh.cards.length === 0
            text: gh.finding ? "NONE FOUND" : "NONE HANGING"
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
        readonly property var hit: /^(\s*)((?:[01]\d|2[0-3])[:.][0-5]\d)(?=\s|$)/.exec(field.text)
        readonly property int from: hit ? hit[1].length : 0
        readonly property int to: hit ? from + hit[2].length : 0
        // where the field has its first letter of it now (it scrolls
        // with the cursor)
        readonly property rect spot: {
            field.cursorRectangle;
            field.width;
            field.text;
            return field.positionToRectangle(from);
        }

        // (not over a selection: that has colours of its own)
        visible: hit !== null && field.preeditText === "" && !(field.selectionStart < to && field.selectionEnd > from)
        // (the field gives the place inside its padding)
        x: spot.x + field.leftPadding
        y: spot.y + field.topPadding
        text: hit ? hit[2] : ""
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
            Sounds.play("hold-charge");
            miniDrain.stop();
            miniFill.restart();
        }
        function release(): void {
            if (progress >= 1)
                return;
            Sounds.stop("hold-charge");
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

        objectName: "card-" + modelData.id
        required property var modelData
        readonly property bool changing: win.changing === modelData.id
        // the one the launcher's search asked for
        readonly property bool lit: ShiftLog.sought === modelData.id
        readonly property color tone: modelData.open ? win.prioColour(changing ? win.draftPriority : modelData.priority) : Colours.label

        // the height its own writing asks for (on the rack it is its
        // row's: the tallest card's of those beside it)
        readonly property real own: Math.max(Tokens.t(76), body.implicitHeight + Tokens.t(20))

        width: parent?.width ?? 0
        height: own
        opacity: modelData.open ? 1 : 0.6

        // (made again while it was being changed: the keys back in it)
        Component.onCompleted: if (changing)
            titleIn.forceActiveFocus()
        onChangingChanged: if (changing) {
            titleIn.text = win.draftTitle;
            descIn.text = win.draftText;
            estimateIn.text = win.draftEstimate;
            titleIn.forceActiveFocus();
            titleIn.selectAll();
        }

        CutBox {
            anchors.fill: parent
            tl: Tokens.t(10)
            br: Tokens.t(10)
            color: card.lit ? Colours.surface1 : Colours.base
            borderColor: card.lit ? Colours.bright : card.modelData.open ? card.tone : Colours.edge
        }
        // the band and the eyelet the tag hangs from
        Rectangle {
            x: 1
            y: 1
            width: Tokens.t(30)
            height: parent.height - 2
            color: Colours.alpha(card.tone, card.modelData.open ? 0.85 : 0.3)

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
                visible: card.modelData.open && card.modelData.priority === "urgent"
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
                    text: (card.modelData.open ? "DANGER · DO NOT OPERATE · " : "CLEARED · ") + win.prioName(card.modelData.priority)
                    label: true
                    color: card.tone
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: Tokens.font.tracking
                }
                Txt {
                    objectName: "cardHeading"
                    width: parent.width
                    text: card.modelData.title
                    wrapMode: Text.Wrap
                    color: card.modelData.open ? Colours.bright : Colours.text
                    font.pixelSize: Tokens.font.body
                    font.strikeout: !card.modelData.open

                    // a click on a hanging card's title opens it to change
                    MouseArea {
                        anchors.fill: parent
                        enabled: card.modelData.open
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: win.beginOrder(card.modelData)
                    }
                }
                Txt {
                    objectName: "cardSays"
                    visible: (card.modelData.description ?? "") !== ""
                    width: parent.width
                    text: card.modelData.description ?? ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 10
                    elide: Text.ElideRight
                    // (a shade under the title's: what is read second)
                    color: Colours.label
                    font.pixelSize: Tokens.font.small
                }
                // its pictures: a click opens one, the corner mark held
                // takes it off (held, so a slip doesn't lose it)
                Flow {
                    visible: (card.modelData.shots ?? []).length > 0
                    width: parent.width
                    topPadding: Tokens.t(2)
                    spacing: Tokens.t(6)

                    Repeater {
                        model: card.modelData.shots ?? []

                        Item {
                            id: shot

                            required property string modelData

                            width: Tokens.t(84)
                            height: Tokens.t(56)

                            Rectangle {
                                anchors.fill: parent
                                color: Colours.crust
                                border.width: 1
                                border.color: opener.containsMouse ? Colours.edgeStrong : Colours.edge
                            }
                            Image {
                                id: thumb

                                anchors.fill: parent
                                anchors.margins: 1
                                clip: true
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                sourceSize.width: 336
                                sourceSize.height: 224
                                source: "file://" + encodeURI(ShiftLog.shotPath(shot.modelData))
                            }
                            // (a picture taken on another machine: only its
                            // name was synced here)
                            Txt {
                                visible: thumb.status === Image.Error
                                anchors.centerIn: parent
                                text: "MISSING"
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                            MouseArea {
                                id: opener

                                anchors.fill: parent
                                enabled: thumb.status !== Image.Error
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("key-down", 0.7);
                                    Quickshell.execDetached(["xdg-open", ShiftLog.shotPath(shot.modelData)]);
                                }
                            }
                            Rectangle {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                width: Tokens.t(20)
                                height: Tokens.t(20)
                                color: Colours.crust
                                border.width: 1
                                border.color: remover.pressed ? Colours.accent : Colours.edge

                                Icon {
                                    anchors.centerIn: parent
                                    text: "close"
                                    size: 13
                                    color: remover.pressed ? Colours.accent : Colours.label
                                }
                                MouseArea {
                                    id: remover

                                    anchors.fill: parent
                                    pressAndHoldInterval: 600
                                    onPressAndHold: {
                                        ShiftLog.removeShot(card.modelData.id, shot.modelData);
                                        Sounds.play("lever-off");
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // ---- the card opened: its title, description, time to
            // complete and priority
            Column {
                id: editBody

                visible: card.changing
                width: parent.width
                spacing: Tokens.t(6)

                SetField {
                    id: titleIn

                    objectName: "cardTitle"
                    width: parent.width
                    scratch: true
                    hint: "Its title"
                    Component.onCompleted: text = card.changing ? win.draftTitle : ""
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
                        Component.onCompleted: text = card.changing ? win.draftText : ""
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
                    Component.onCompleted: text = card.changing ? win.draftEstimate : ""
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
                visible: card.changing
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
            // (out of sight, not just faded, while it is open: keys left
            // there took the hover off SAVE and CANCEL)
            Flow {
                id: actions

                objectName: "cardKeys"
                visible: !card.changing
                width: parent.width
                spacing: Tokens.t(6)

                SetButton {
                    id: tagKey

                    objectName: "cardTag"
                    text: card.modelData.open ? "CLEAR TAG" : "HANG TAG"
                    glyph: card.modelData.open ? "task_alt" : "label"
                    tone: card.modelData.open ? Colours.coolant : Colours.hazard
                    onClicked: {
                        ShiftLog.setOpen(card.modelData.id, !card.modelData.open);
                        Sounds.play(card.modelData.open ? "lever-off" : "lever-on");
                    }
                }
                // the shot in hand onto this card, or else the clipboard's
                // picture (a key with no word, to keep the row on one line)
                SetButton {
                    id: shotKey

                    objectName: "cardShot"
                    visible: card.modelData.open
                    width: Tokens.t(30)
                    glyph: ShiftLog.offered !== "" ? "add_photo_alternate" : "content_paste"
                    tone: ShiftLog.offered !== "" ? Colours.hazard : Colours.label
                    tip: ShiftLog.offered !== "" ? "ATTACH SHOT: the shot in hand onto this card" : "PASTE SHOT: the clipboard's picture onto this card"
                    Accessible.name: ShiftLog.offered !== "" ? "ATTACH SHOT" : "PASTE SHOT"
                    onClicked: {
                        if (ShiftLog.offered === "")
                            ShiftLog.pasteShot(card.modelData.id);
                        else if (ShiftLog.takeOffered(card.modelData.id))
                            Sounds.play("lever-on");
                    }
                }
                // a hanging card: the pencil opens it to change, and a
                // small SCRAP, held, takes away one hung by mistake
                SetButton {
                    id: editKey

                    objectName: "cardEdit"
                    visible: card.modelData.open
                    width: Tokens.t(30)
                    glyph: "edit"
                    tip: "Change the title, description, time to complete and priority"
                    onClicked: win.beginOrder(card.modelData)
                }
                MiniHold {
                    objectName: "cardScrap"
                    visible: card.modelData.open
                    label: "SCRAP"
                    icon: "delete"
                    onActivated: {
                        if (win.changing === card.modelData.id)
                            win.changing = "";
                        ShiftLog.removeOrder(card.modelData.id);
                    }
                }
                // a cleared one's report: what was done and the time it
                // took (lit when a summary is written; a key with no word,
                // to keep the row on one line in the narrowest card)
                SetButton {
                    objectName: "cardReport"
                    visible: !card.modelData.open
                    width: Tokens.t(30)
                    Accessible.name: "REPORT"
                    glyph: win.reading === card.modelData.id ? "expand_less" : "assignment_turned_in"
                    tone: (card.modelData.summary ?? "") !== "" ? Colours.coolant : Colours.label
                    tip: "REPORT: what was done, and how long it took"
                    onClicked: win.readReport(card.modelData.id)
                }
                // scrapping a cleared one is held, so a slip doesn't lose it
                HoldButton {
                    objectName: "cardScrap"
                    visible: !card.modelData.open
                    width: Tokens.t(110)
                    height: Tokens.t(26)
                    label: "SCRAP"
                    icon: "delete"
                    accent: Colours.accent
                    holdMs: 700
                    onActivated: ShiftLog.removeOrder(card.modelData.id)
                }
            }
            // ---- the report, under the keys: a readout on the glass, the
            // time from hung to cleared and the summary, which its pencil
            // opens to write
            Display {
                id: report

                objectName: "cardReportBox"
                visible: !card.modelData.open && win.reading === card.modelData.id
                width: parent.width
                height: visible ? implicitHeight : 0
                padX: Tokens.t(10)
                padY: Tokens.t(8)
                cut: Tokens.t(6)

                readonly property bool writing: win.summing === card.modelData.id

                Column {
                    width: report.width - report.padX * 2
                    spacing: Tokens.t(6)

                    // COMPLETION REPORT ........ TOOK 3 D 4 H  [pencil]
                    Item {
                        id: reportHead

                        // The time is what is read here: in a card too
                        // narrow for both, the heading gives way (REPORT)
                        // and the time is whole.
                        readonly property bool tight: reportFull.implicitWidth + reportTook.implicitWidth + reportPen.width + Tokens.t(32) > width

                        width: parent.width
                        height: Math.max(reportName.implicitHeight, reportPen.height)

                        Rectangle {
                            width: Tokens.t(3)
                            height: parent.height
                            color: Colours.displayCoolant
                        }
                        // (the long heading, only to measure it)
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
                            id: reportTook

                            objectName: "cardTook"
                            anchors.right: reportPen.left
                            anchors.rightMargin: Tokens.t(8)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, reportPen.x - reportName.x - reportName.width - Tokens.t(24))
                            elide: Text.ElideRight
                            text: "TOOK " + (ShiftLog.took(card.modelData) || "-")
                            label: true
                            color: Colours.displayHazard
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.tiny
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
                            onClicked: win.beginSummary(card.modelData)
                        }
                    }
                    Txt {
                        objectName: "cardSummary"
                        visible: !report.writing
                        width: parent.width
                        text: (card.modelData.summary ?? "") !== "" ? card.modelData.summary : "NO SUMMARY WRITTEN"
                        wrapMode: Text.Wrap
                        color: (card.modelData.summary ?? "") !== "" ? Colours.displayText : Colours.displayLabel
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
                }
            }
            // ---- when it was hung (and cleared), how long it should take,
            // and its id: a click copies that, to paste where the order is
            // to be named (crit-shell ipc call shiftlog clear <id>, a
            // message to Claude)
            Flow {
                width: parent.width
                spacing: Tokens.t(12)

                Txt {
                    text: "HUNG " + win.when(card.modelData.created)
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    visible: !card.modelData.open
                    text: "CLEARED " + win.when(card.modelData.closed)
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                // how long it should take, if it says (a click opens the
                // card to change it; opened, its field has it)
                Row {
                    objectName: "cardEstimate"
                    visible: (card.modelData.estimate ?? "") !== "" && !card.changing
                    spacing: Tokens.t(4)

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "timer"
                        size: Tokens.ti(12)
                        color: card.tone
                    }
                    Txt {
                        text: "TO COMPLETE " + (card.modelData.estimate ?? "").toUpperCase()
                        label: true
                        color: card.tone
                        font.pixelSize: Tokens.font.tiny

                        MouseArea {
                            anchors.fill: parent
                            enabled: card.modelData.open
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: win.beginOrder(card.modelData)
                        }
                    }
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
                            text: "ID " + card.modelData.id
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
                        onClicked: win.copyId(card.modelData.id)
                    }
                }
            }
        }
    }
}
