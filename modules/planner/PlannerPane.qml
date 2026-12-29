// modules/planner/PlannerPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// THE SHIFT CALENDAR, what its window shows (PlannerWindow.qml): the month
// on the left, each day showing what is logged on it, and the picked day's
// entries and the entry form on the right. It opens on the day it was
// asked for (Agenda.show: a day on the dashboard's or the bar clock's
// month, the shift log's CALENDAR key, a reminder clicked), else on today,
// and goes to a day asked for while it is open.
//
// Click a day to pick it, double-click it or press N or Enter for a new
// entry there; click an entry to change it. With the form open, a click on
// another day moves the entry to it. Arrows move the day, PgUp/PgDn or the
// wheel the month, T comes back to today. Escape puts the form away (or
// the subscribed calendars) and does nothing more: it never shuts the
// window. The entries and their reminders are Agenda's. Under the picked
// day's entries are its notes in the shift log, to read: a click on one
// opens the log on that day.
//
// An entry's notes key turns the right side to what is kept with it: notes,
// plain text written to it as they are typed, and files (copies, a row
// each). In the list that key's LED is alight on an entry that has either.
// The form has the key too, and is saved by it first. A subscribed
// calendar's entries have neither.
//
// IMPORT (or I) turns the right side to the subscribed calendars: the ones
// there are, each with a key to drop it and what went wrong if it didn't
// fetch, and a form for another: a name, a feed's URL or an .ics file's
// path, and a colour. CalendarSync keeps them in shell.json.
Item {
    id: root

    // the month on show, and the day picked
    property int year: Agenda.today.getFullYear()
    property int month: Agenda.today.getMonth()
    property string selKey: Agenda.todayKey
    readonly property date sel: Agenda.day(selKey)
    // Monday-first
    readonly property int lead: (new Date(year, month, 1).getDay() + 6) % 7
    // the weeks the month runs over
    readonly property int weeks: Math.ceil((lead + new Date(year, month + 1, 0).getDate()) / 7)
    readonly property var dayEntries: Agenda.on(sel)
    // what the shift log has on the day picked
    readonly property var dayNotes: ShiftLog.entries(selKey)

    // the form: "" away, "new", or the id of the entry being changed
    property string editing: ""
    // the day the entry in the form is on
    property string formKey: ""
    property string repeat: "none"
    // minutes ahead, any of Agenda.leads
    property var remind: [10]
    // what a new entry starts with: what the last one was given
    property var lastRemind: [10]
    property string fault: ""

    // the right side turned to the subscribed calendars
    property bool importing: false
    // the entry whose notes and files the right side is turned to, by id
    property string noting: ""
    readonly property var noted: noting === "" ? null : Agenda.find(noting)
    readonly property var inks: ["#4fd8c4", "#5fa8ff", "#a98bff", "#ffb454", "#ff6b6b", "#7bd88f", "#c8ced6"]
    property int ink: 0

    // (the rig finds the pane by it)
    Component.onCompleted: {
        Agenda.pane = root;
        pick(Agenda.validDay(Agenda.asked) ? Agenda.asked : Agenda.todayKey);
        keys.forceActiveFocus();
    }
    Component.onDestruction: {
        keepNotes();
        if (Agenda.pane === root)
            Agenda.pane = null;
    }

    Connections {
        target: Agenda

        // the entry whose notes are up deleted meanwhile, or its notes
        // changed in the file and not here
        function onEntriesChanged(): void {
            if (root.noting === "")
                return;
            const e = Agenda.find(root.noting);
            if (!e) {
                noteWait.stop();
                root.noting = "";
                keys.forceActiveFocus();
            } else if (!noteWait.running && notesIn.text !== e.notes)
                notesIn.text = e.notes;
        }
        // asked for on a day while it is open
        function onDayAsked(day: string): void {
            root.pick(day);
        }
    }

    // what comes back with the window after a restart (AppWindow.shows):
    // the day (none for today, which it then goes on following past
    // midnight), the subscriptions' side, the entry whose notes are up, and
    // an entry being written (not a feed's address, which can hold a key)
    function leaves(): var {
        const c = {
            day: selKey === Agenda.todayKey ? "" : selKey,
            importing: importing,
            noting: noting
        };
        if (editing !== "")
            c.form = {
                id: editing,
                day: formKey,
                title: titleIn.text,
                time: timeIn.text,
                repeat: repeat,
                remind: remind
            };
        return c;
    }
    function takes(c: var): void {
        if (Agenda.validDay(String(c.day ?? "")))
            pick(c.day);
        if (c.importing === true) {
            beginImport();
            return;
        }
        if (c.noting && Agenda.find(String(c.noting))) {
            openNotes(String(c.noting));
            return;
        }
        const f = c.form;
        // (an entry gone since is not made again)
        if (!f || !(f.id === "new" || Agenda.find(f.id)))
            return;
        begin(f.id === "new" ? "" : f.id);
        if (Agenda.validDay(String(f.day ?? "")))
            formKey = f.day;
        titleIn.start(String(f.title ?? ""));
        timeIn.start(String(f.time ?? ""));
        if (Agenda.repeats.some(r => r.key === f.repeat))
            repeat = f.repeat;
        remind = Agenda.cleanLeads(f.remind);
    }

    // an entry's notes and files, in place of the day's entries
    function openNotes(id: string): void {
        if (!endNotes() || !Agenda.find(id))
            return;
        importing = false;
        editing = "";
        fault = "";
        noting = id;
        notesIn.text = noted.notes;
        notesIn.cursorPosition = notesIn.length;
        notesVim.reset();
        notesIn.forceActiveFocus();
    }
    // What is typed, on the entry: false while calendar.json can't be read
    // (a toast says so), and the notes then stay up.
    function keepNotes(): bool {
        noteWait.stop();
        return !noted || notesIn.text === noted.notes || Agenda.update(noting, {
            notes: notesIn.text
        });
    }
    function endNotes(): bool {
        if (!keepNotes())
            return false;
        if (noting !== "") {
            noting = "";
            keys.forceActiveFocus();
        }
        return true;
    }
    Timer {
        id: noteWait

        interval: 600
        onTriggered: root.keepNotes()
    }

    function beginImport(): void {
        if (!endNotes())
            return;
        editing = "";
        fault = "";
        importing = true;
        ink = CalendarSync.subscriptions.length % inks.length;
        subName.start("");
        subFrom.start("");
        subName.input.forceActiveFocus();
    }
    function endImport(): void {
        importing = false;
        fault = "";
        keys.forceActiveFocus();
    }
    function commitImport(): void {
        const why = CalendarSync.subscribe(subName.text, subFrom.text, inks[ink]);
        if (why) {
            fault = why;
            subFrom.input.forceActiveFocus();
            return;
        }
        fault = "";
        subName.start("");
        subFrom.start("");
        ink = (ink + 1) % inks.length;
        subName.input.forceActiveFocus();
    }

    function pick(k: string): void {
        if (k !== selKey && !endNotes())
            return;
        const d = Agenda.day(k);
        selKey = k;
        year = d.getFullYear();
        month = d.getMonth();
        if (editing !== "")
            formKey = k;
    }

    function stepDay(n: int): void {
        pick(Agenda.key(new Date(sel.getFullYear(), sel.getMonth(), sel.getDate() + n)));
    }

    // the same day a month on (or its last, in a shorter month)
    function stepMonth(n: int): void {
        const days = new Date(year, month + n + 1, 0).getDate();
        pick(Agenda.key(new Date(year, month + n, Math.min(sel.getDate(), days))));
    }

    function begin(id: string): void {
        if (!endNotes())
            return;
        importing = false;
        const e = id ? Agenda.find(id) : null;
        editing = e ? id : "new";
        formKey = e ? e.date : selKey;
        titleIn.start(e?.title ?? "");
        timeIn.start(e ? Agenda.showTime(e.time) : "");
        repeat = e?.repeat ?? "none";
        remind = e ? e.remind : lastRemind;
        fault = "";
        titleIn.input.forceActiveFocus();
    }

    function cancel(): void {
        editing = "";
        fault = "";
        keys.forceActiveFocus();
    }

    // the entry in the form kept: its id, or "" when it was not
    function commit(): string {
        const title = titleIn.text.trim();
        const time = Agenda.parseTime(timeIn.text);
        if (!title) {
            fault = "NEEDS A TITLE";
            titleIn.input.forceActiveFocus();
            return "";
        }
        if (time === null) {
            fault = "A TIME AS 14:30 OR 2:30 PM";
            timeIn.input.forceActiveFocus();
            return "";
        }
        const fields = {
            title: title,
            date: formKey,
            time: time,
            repeat: repeat,
            remind: remind
        };
        const id = editing === "new" ? Agenda.add(fields) : Agenda.update(editing, fields) ? editing : "";
        lastRemind = remind;
        cancel();
        return id;
    }

    function strike(id: string): void {
        Agenda.remove(id);
        if (editing === id)
            cancel();
    }

    function cycleRepeat(): void {
        const i = Agenda.repeats.findIndex(r => r.key === repeat);
        repeat = Agenda.repeats[(i + 1) % Agenda.repeats.length].key;
    }

    // a reminder more, or one less
    function flipRemind(minutes: int): void {
        remind = Agenda.cleanLeads(remind.includes(minutes) ? remind.filter(m => m !== minutes) : [...remind, minutes]);
    }

    function isoWeek(d: date): int {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        const day = t.getUTCDay() || 7;
        t.setUTCDate(t.getUTCDate() + 4 - day);
        const y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
        return Math.ceil(((t - y0) / 86400000 + 1) / 7);
    }

    // "TODAY", "IN 3 DAYS", "5 DAYS AGO"
    function fromToday(d: date): string {
        const n = Math.round((d.getTime() - Agenda.today.getTime()) / 86400000);
        if (n === 0)
            return "TODAY";
        if (n === 1)
            return "TOMORROW";
        if (n === -1)
            return "YESTERDAY";
        return n > 0 ? "IN " + n + " DAYS" : -n + " DAYS AGO";
    }

    // ---- header --------------------------------------------------------
    Item {
        id: header

        x: Tokens.t(20)
        y: Tokens.t(16)
        width: parent.width - Tokens.t(40)
        height: Tokens.t(44)

        Rectangle {
            width: Tokens.t(4)
            height: parent.height
            color: Colours.hazard
        }
        Column {
            x: Tokens.t(14)
            width: parent.width - x
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(3)

            Txt {
                text: "SHIFT CALENDAR"
                color: Colours.bright
                font.pixelSize: Tokens.font.large
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                width: parent.width
                elide: Text.ElideRight
                text: "WEEK " + root.isoWeek(root.sel) + "  //  " + Agenda.entries.length + (Agenda.entries.length === 1 ? " ENTRY" : " ENTRIES")
                label: true
                color: Colours.hazard
                font.pixelSize: Tokens.font.tiny
            }
        }
    }

    // ---- the month and the day --------------------------------------
    Item {
        id: content

        readonly property real sideW: Math.min(Tokens.s(340), Math.round(width * 0.3))
        readonly property real monthW: width - sideW - Tokens.s(16)

        x: Tokens.t(20)
        y: header.y + header.height + Tokens.t(16)
        width: parent.width - Tokens.t(40)
        height: parent.height - y - Tokens.t(20)

        // ---- the month ----------------------------------------
        Item {
            id: monthCol

            width: content.monthW
            height: parent.height

            Key {
                id: prevKey

                width: Tokens.s(38)
                height: Tokens.s(36)
                icon: "chevron_left"
                tip: "The month before (PgUp)"
                onClicked: root.stepMonth(-1)
            }
            Key {
                id: nextKey

                x: prevKey.width + Tokens.s(6)
                width: Tokens.s(38)
                height: Tokens.s(36)
                icon: "chevron_right"
                tip: "The next month (PgDn)"
                onClicked: root.stepMonth(1)
            }
            Txt {
                id: monthName

                x: nextKey.x + nextKey.width + Tokens.s(16)
                height: Tokens.s(34)
                text: Qt.formatDate(new Date(root.year, root.month, 1), "MMMM").toUpperCase()
                color: Colours.bright
                font.pixelSize: Tokens.font.px(20)
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                id: yearName

                x: monthName.x + monthName.width + Tokens.s(12)
                height: Tokens.s(34)
                text: String(root.year)
                color: Colours.hazard
                font.pixelSize: Tokens.font.px(20)
                font.letterSpacing: 2
            }
            Txt {
                anchors.left: yearName.right
                anchors.leftMargin: Tokens.s(18)
                anchors.right: importKey.left
                anchors.rightMargin: Tokens.s(12)
                height: Tokens.s(34)
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
                text: "ARROWS DAY · PGUP PGDN MONTH · T TODAY · N NEW · I IMPORT"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 1.2
            }
            // the subscribed calendars: feeds and .ics files
            Key {
                id: importKey

                anchors.right: todayKey.left
                anchors.rightMargin: Tokens.s(8)
                width: Tokens.s(44)
                height: Tokens.s(36)
                icon: "calendar_add_on"
                tip: root.importing ? "Put the calendars away" : "Calendars from elsewhere (I)"
                latch: true
                lit: root.importing
                lamp: Colours.coolant
                onClicked: root.importing ? root.endImport() : root.beginImport()
            }
            Key {
                id: todayKey

                anchors.right: parent.right
                width: Tokens.s(84)
                height: Tokens.s(36)
                text: "Today"
                lit: root.selKey === Agenda.todayKey
                lamp: Colours.accent
                onClicked: root.pick(Agenda.todayKey)
            }

            Row {
                id: weekdays

                y: Tokens.s(48)
                spacing: grid.gap

                Repeater {
                    model: ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

                    Txt {
                        required property string modelData
                        required property int index

                        width: grid.cellW
                        height: Tokens.s(16)
                        leftPadding: Tokens.s(8)
                        text: modelData
                        label: true
                        color: index >= 5 ? Colours.hazard : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }
            }

            Item {
                id: grid

                readonly property real gap: Tokens.s(4)
                readonly property real cellW: Math.floor((width - gap * 6) / 7)
                readonly property real cellH: Math.floor((height - gap * (root.weeks - 1)) / root.weeks)

                y: Tokens.s(70)
                width: parent.width
                height: parent.height - y

                Repeater {
                    model: root.weeks * 7

                    Item {
                        id: cell

                        required property int index
                        readonly property date date: new Date(root.year, root.month, 1 - root.lead + index)
                        readonly property string k: Agenda.key(date)
                        readonly property bool inMonth: date.getMonth() === root.month
                        readonly property bool isToday: k === Agenda.todayKey
                        readonly property bool picked: k === root.selKey
                        readonly property var list: Agenda.on(date)
                        // lines of entries it has room for
                        readonly property int fit: Math.max(0, Math.floor((height - Tokens.s(27) - 1) / (Tokens.s(15) + 2)))
                        readonly property int showing: list.length <= fit ? list.length : Math.max(0, fit - 1)

                        x: (index % 7) * (grid.cellW + grid.gap)
                        y: Math.floor(index / 7) * (grid.cellH + grid.gap)
                        width: grid.cellW
                        height: grid.cellH

                        CutBox {
                            anchors.fill: parent
                            tr: Tokens.s(8)
                            color: cell.picked ? Colours.lampFill(Colours.hazard) : cell.inMonth ? Colours.plateRaised : "transparent"
                            borderColor: cell.picked ? Colours.hazard : cellMouse.containsMouse ? Colours.alpha(Colours.hazard, 0.55) : cell.isToday ? Colours.accent : cell.inMonth ? Colours.edge : Colours.alpha(Colours.edge, 0.45)
                        }
                        Rectangle {
                            visible: cell.isToday
                            x: 1
                            y: 1
                            width: Tokens.s(3)
                            height: parent.height - 2
                            color: Colours.accent
                        }
                        Txt {
                            x: Tokens.s(9)
                            y: Tokens.s(5)
                            text: cell.date.getDate()
                            color: cell.isToday ? Colours.bright : !cell.inMonth ? Colours.engraving : cell.index % 7 >= 5 ? Colours.subtext0 : Colours.text
                            font.pixelSize: Tokens.font.body
                            font.weight: cell.isToday ? Font.Bold : Font.Medium
                        }
                        Txt {
                            visible: cell.isToday && parent.width > Tokens.s(84)
                            anchors.right: parent.right
                            anchors.rightMargin: Tokens.s(12)
                            y: Tokens.s(7)
                            text: "TODAY"
                            label: true
                            color: Colours.accent
                            font.pixelSize: Tokens.font.tiny
                            font.letterSpacing: 1.2
                        }

                        Column {
                            x: Tokens.s(7)
                            y: Tokens.s(27)
                            width: parent.width - Tokens.s(13)
                            spacing: 2
                            opacity: cell.inMonth ? 1 : 0.5

                            Repeater {
                                model: cell.list.slice(0, cell.showing)

                                Item {
                                    id: chip

                                    required property var modelData

                                    width: parent.width
                                    height: Tokens.s(15)

                                    Rectangle {
                                        y: 2
                                        width: 2
                                        height: Tokens.s(11)
                                        color: Agenda.colourOf(chip.modelData)
                                    }
                                    Txt {
                                        x: Tokens.s(7)
                                        width: parent.width - Tokens.s(7)
                                        height: parent.height
                                        elide: Text.ElideRight
                                        text: (chip.modelData.time ? Agenda.showTime(chip.modelData.time) + " " : "") + chip.modelData.title
                                        color: Colours.text
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                }
                            }
                            Txt {
                                visible: cell.list.length > cell.showing
                                x: Tokens.s(7)
                                width: parent.width - Tokens.s(7)
                                height: Tokens.s(15)
                                elide: Text.ElideRight
                                text: (cell.showing > 0 ? "+" : "") + (cell.list.length - cell.showing) + (cell.showing > 0 ? " MORE" : cell.list.length === 1 ? " ENTRY" : " ENTRIES")
                                label: true
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: 1
                            }
                        }

                        MouseArea {
                            id: cellMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Sounds.play("tick");
                                root.pick(cell.k);
                                if (root.editing === "")
                                    keys.forceActiveFocus();
                            }
                            onDoubleClicked: {
                                root.pick(cell.k);
                                if (root.editing === "")
                                    root.begin("");
                            }
                        }
                    }
                }
            }

            WheelHandler {
                id: monthWheel

                property real owed: 0

                onWheel: e => {
                    const n = Scroll.notches(monthWheel, e, false);
                    if (n !== 0) {
                        Sounds.play("tick");
                        root.stepMonth(-n);
                    }
                }
            }
        }

        // ---- the day, and the form ----------------------------
        Item {
            id: side

            x: content.monthW + Tokens.s(16)
            width: content.sideW
            height: parent.height

            Display {
                id: dayGlass

                width: parent.width
                height: Tokens.s(66)
                padX: Tokens.s(14)
                padY: 0

                Txt {
                    y: Tokens.s(10)
                    width: parent.width
                    elide: Text.ElideRight
                    text: Qt.formatDate(root.sel, "dddd d").toUpperCase()
                    color: Colours.displayText
                    font.pixelSize: Tokens.font.px(19)
                    font.weight: Font.Bold
                    font.letterSpacing: 2
                }
                Txt {
                    y: Tokens.s(38)
                    text: Qt.formatDate(root.sel, "MMMM yyyy").toUpperCase()
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: Tokens.font.tracking
                }
                Txt {
                    anchors.right: parent.right
                    y: Tokens.s(38)
                    text: root.fromToday(root.sel)
                    color: root.selKey === Agenda.todayKey ? Colours.displayAccent : Colours.displayHazard
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: Tokens.font.tracking
                }
            }

            Txt {
                id: listTitle

                y: dayGlass.height + Tokens.s(12)
                text: root.noting !== "" ? "NOTES AND FILES" : root.importing ? (CalendarSync.subscriptions.length === 0 ? "NO SUBSCRIBED CALENDARS" : CalendarSync.subscriptions.length === 1 ? "1 SUBSCRIBED CALENDAR" : CalendarSync.subscriptions.length + " SUBSCRIBED CALENDARS") + (CalendarSync.busy ? "  ·  FETCHING" : "") : (root.dayEntries.length === 0 ? "NO ENTRIES" : root.dayEntries.length === 1 ? "1 ENTRY" : root.dayEntries.length + " ENTRIES") + (root.dayNotes.length === 0 ? "" : "  ·  " + root.dayNotes.length + (root.dayNotes.length === 1 ? " LOG NOTE" : " LOG NOTES"))
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }

            Flickable {
                id: list

                y: listTitle.y + listTitle.height + Tokens.s(8)
                width: parent.width
                height: form.y - y - Tokens.s(12)
                visible: !root.importing && root.noting === ""
                contentHeight: rows.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: rows

                    width: parent.width
                    spacing: Tokens.s(4)

                    Repeater {
                        model: root.dayEntries

                        Item {
                            id: row

                            required property var modelData
                            readonly property bool current: root.editing === modelData.id
                            readonly property bool pointed: Agenda.pointed === modelData.id
                            // the room its keys take of its words
                            readonly property real keyed: modelData.readOnly ? Tokens.s(44) : Tokens.s(80)

                            width: rows.width
                            height: Tokens.s(44)

                            CutBox {
                                anchors.fill: parent
                                tr: Tokens.s(8)
                                // (lit amber a while: the one a reminder was clicked for)
                                color: row.current ? Colours.lampFill(Colours.coolant) : row.pointed ? Colours.lampFill(Colours.hazard) : Colours.plateRaised
                                borderColor: row.current ? Colours.coolant : row.pointed ? Colours.hazard : rowMouse.containsMouse ? Colours.edgeStrong : Colours.edge
                            }
                            Rectangle {
                                x: 1
                                y: 1
                                width: Tokens.s(3)
                                height: parent.height - 2
                                color: Agenda.colourOf(row.modelData)
                            }
                            Txt {
                                x: Tokens.s(14)
                                y: Tokens.s(5)
                                width: parent.width - Tokens.s(14) - row.keyed
                                elide: Text.ElideRight
                                text: row.modelData.title
                                color: Colours.bright
                                font.pixelSize: Tokens.font.body
                            }
                            Txt {
                                x: Tokens.s(14)
                                y: Tokens.s(25)
                                width: parent.width - Tokens.s(14) - row.keyed
                                elide: Text.ElideRight
                                text: (row.modelData.time ? Agenda.showTime(row.modelData.time) + (row.modelData.end && row.modelData.end !== row.modelData.time ? "–" + Agenda.showTime(row.modelData.end) : "") : "ALL DAY") + (row.modelData.readOnly ? "  ·  " + String(row.modelData.source ?? "").toUpperCase() + "  ·  READ-ONLY" : (row.modelData.repeat !== "none" ? "  ·  " + Agenda.repeatName(row.modelData.repeat) : "") + (row.modelData.remind.length > 0 ? "  ·  REMIND " + Agenda.leadsName(row.modelData.remind) : ""))
                                label: true
                                color: Colours.label
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: 1
                            }
                            MouseArea {
                                id: rowMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: row.modelData.readOnly ? Qt.ArrowCursor : Qt.PointingHandCursor
                                // a subscription's event can't be edited
                                onClicked: if (!row.modelData.readOnly) {
                                    Sounds.play("tick");
                                    root.begin(row.modelData.id);
                                }
                            }
                            Key {
                                objectName: "entryNotes"
                                visible: !row.modelData.readOnly
                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.s(44)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.s(30)
                                height: Tokens.s(30)
                                cut: Tokens.s(4)
                                icon: "edit_note"
                                tip: "Its notes and files"
                                iconSize: 16
                                lamp: Colours.coolant
                                // (alight: there are notes or files)
                                led: true
                                ledLit: (row.modelData.notes ?? "").trim() !== "" || (row.modelData.files ?? []).length > 0
                                onClicked: root.openNotes(row.modelData.id)
                            }
                            Key {
                                visible: !row.modelData.readOnly
                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.s(8)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.s(30)
                                height: Tokens.s(30)
                                cut: Tokens.s(4)
                                icon: "delete"
                                tip: "Delete it"
                                iconSize: 16
                                lamp: Colours.accent
                                onClicked: root.strike(row.modelData.id)
                            }
                        }
                    }

                    // ---- the day's page of the shift log, to
                    // read: a click opens the log on it
                    Item {
                        visible: root.dayNotes.length > 0
                        width: rows.width
                        height: logHead.implicitHeight + Tokens.s(10)

                        Txt {
                            id: logHead

                            y: Tokens.s(8)
                            text: "SHIFT LOG"
                            label: true
                            color: Colours.hazard
                            font.pixelSize: Tokens.font.tiny
                        }
                        Rectangle {
                            x: logHead.width + Tokens.s(8)
                            y: logHead.y + logHead.height / 2
                            width: parent.width - x
                            height: 1
                            color: Colours.edge
                        }
                    }
                    Repeater {
                        model: root.dayNotes

                        Item {
                            id: logRow

                            required property var modelData

                            width: rows.width
                            height: Math.max(Tokens.s(30), logText.implicitHeight + Tokens.s(12))

                            Rectangle {
                                anchors.fill: parent
                                color: logMouse.containsMouse ? Colours.plateRaised : "transparent"
                                border.width: 1
                                border.color: logMouse.containsMouse ? Colours.edgeStrong : Colours.edge
                            }
                            Txt {
                                id: logAt

                                x: Tokens.s(10)
                                y: Tokens.s(6)
                                text: logRow.modelData.at
                                color: Colours.hazard
                                font.pixelSize: Tokens.font.small
                            }
                            Txt {
                                id: logText

                                x: logAt.x + logAt.implicitWidth + Tokens.s(10)
                                y: Tokens.s(6)
                                width: parent.width - x - Tokens.s(10)
                                text: logRow.modelData.text
                                wrapMode: Text.Wrap
                                maximumLineCount: 6
                                elide: Text.ElideRight
                                color: Colours.text
                                font.pixelSize: Tokens.font.small
                            }
                            MouseArea {
                                id: logMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Sounds.play("key-down", 0.7);
                                    ShiftLog.show(root.selKey, "log");
                                }
                            }
                        }
                    }
                }

                Coast {
                    target: list
                }
            }

            // an entry's notes and files, in place of the day's entries
            Item {
                id: papers

                objectName: "entryPapers"
                y: list.y
                width: parent.width
                height: parent.height - y
                visible: root.noting !== ""

                Txt {
                    id: papersOf

                    width: parent.width
                    elide: Text.ElideRight
                    text: root.noted?.title ?? ""
                    color: Colours.bright
                    font.pixelSize: Tokens.font.body
                }
                Txt {
                    id: papersEach

                    y: papersOf.height + Tokens.s(2)
                    width: parent.width
                    visible: (root.noted?.repeat ?? "none") !== "none"
                    elide: Text.ElideRight
                    text: Agenda.repeatName(root.noted?.repeat ?? "none") + "  ·  the same each time"
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                    font.letterSpacing: 1
                }
                Rectangle {
                    id: notesBox

                    y: (papersEach.visible ? papersEach.y + papersEach.height : papersOf.height) + Tokens.s(8)
                    width: parent.width
                    height: files.y - y - Tokens.s(8)
                    color: Colours.display
                    border.width: 1
                    border.color: Colours.displayEdge

                    HoverFocus {
                        onEntered: notesIn.forceActiveFocus()
                    }
                    Flickable {
                        id: notesPage

                        anchors.fill: parent
                        anchors.margins: 1
                        clip: true
                        contentHeight: notesIn.height
                        boundsBehavior: Flickable.StopAtBounds

                        TextEdit {
                            id: notesIn

                            Keys.forwardTo: [notesVim]

                            VimField {
                                id: notesVim
                            }

                            objectName: "entryNotesIn"
                            width: notesPage.width
                            height: Math.max(notesPage.height, implicitHeight)
                            padding: Tokens.s(10)
                            wrapMode: TextEdit.Wrap
                            textFormat: TextEdit.PlainText
                            color: Zoom.ink(notesIn, Colours.displayText)
                            renderType: Zoom.renderType(notesIn)
                            selectionColor: Colours.alpha(Colours.displayUranium, 0.4)
                            selectedTextColor: Colours.displayText
                            selectByMouse: true
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.small
                            // (written to the entry a moment after the
                            // typing rests, and as the page is left)
                            onTextChanged: if (root.noted && text !== root.noted.notes)
                                noteWait.restart()
                            // the cursor kept in view
                            onCursorRectangleChanged: {
                                const r = cursorRectangle;
                                if (r.y < notesPage.contentY)
                                    notesPage.contentY = Math.max(0, r.y - padding);
                                else if (r.y + r.height > notesPage.contentY + notesPage.height)
                                    notesPage.contentY = r.y + r.height + padding - notesPage.height;
                            }
                            Keys.onEscapePressed: root.endNotes()
                        }
                        Coast {
                            target: notesPage
                        }
                    }
                    Txt {
                        x: notesIn.padding
                        y: notesIn.padding
                        width: parent.width - x * 2
                        visible: notesIn.text === "" && notesIn.preeditText === ""
                        text: "Notes, kept as you type"
                        elide: Text.ElideRight
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.small
                        font.italic: true
                    }
                    FocusEdge {
                        on: notesIn.activeFocus
                        tone: Colours.displayCoolant
                    }
                }
                // (three and a bit on show at the most, and never more than
                // half the room, which is the notes' too: the rest by the wheel)
                ListView {
                    id: files

                    objectName: "entryFiles"
                    y: papersKeys.y - height - (count > 0 ? Tokens.s(8) : 0)
                    width: parent.width
                    height: Math.min(contentHeight, Tokens.s(104), Math.max(0, papersKeys.y - notesBox.y - Tokens.s(16)) / 2)
                    clip: true
                    spacing: Tokens.s(4)
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.noted?.files ?? []
                    delegate: EnclosureRow {
                        required property string modelData

                        width: files.width
                        store: Agenda.papers
                        file: modelData
                        onTakenOff: Agenda.removeFile(root.noting, file)
                    }

                    Coast {
                        target: files
                    }
                }
                Row {
                    id: papersKeys

                    y: parent.height - height
                    spacing: Tokens.s(8)

                    Key {
                        objectName: "entryAttach"
                        width: (papers.width - Tokens.s(8)) / 2
                        height: Tokens.s(40)
                        text: "Attach"
                        icon: "attach_file"
                        onClicked: Agenda.pickFiles(root.noted)
                    }
                    Key {
                        objectName: "entryNotesDone"
                        width: (papers.width - Tokens.s(8)) / 2
                        height: Tokens.s(40)
                        text: "Done"
                        lit: true
                        lamp: Colours.uranium
                        onClicked: root.endNotes()
                    }
                }
            }

            // the subscribed calendars, in place of the day's entries
            Flickable {
                id: subsList

                y: list.y
                width: parent.width
                height: form.y - y - Tokens.s(12)
                visible: root.importing
                contentHeight: subRows.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: subRows

                    width: parent.width
                    spacing: Tokens.s(4)

                    Repeater {
                        model: CalendarSync.subscriptions

                        Item {
                            id: sub

                            required property var modelData
                            required property int index
                            readonly property string url: String(modelData.url ?? "").trim()
                            readonly property string error: CalendarSync.errors[index] ?? ""

                            width: subRows.width
                            height: Tokens.s(44)

                            CutBox {
                                anchors.fill: parent
                                tr: Tokens.s(8)
                                color: Colours.plateRaised
                                borderColor: sub.error ? Colours.accent : Colours.edge
                            }
                            Rectangle {
                                x: 1
                                y: 1
                                width: Tokens.s(3)
                                height: parent.height - 2
                                color: String(sub.modelData.colour ?? "") || Colours.coolant
                            }
                            Txt {
                                x: Tokens.s(14)
                                y: Tokens.s(5)
                                width: parent.width - Tokens.s(14) - Tokens.s(44)
                                elide: Text.ElideRight
                                text: String(sub.modelData.name ?? "") || "Subscribed"
                                color: Colours.bright
                                font.pixelSize: Tokens.font.body
                            }
                            Txt {
                                x: Tokens.s(14)
                                y: Tokens.s(25)
                                width: parent.width - Tokens.s(14) - Tokens.s(44)
                                elide: Text.ElideMiddle
                                // what went wrong, else where it comes from
                                text: sub.error ? sub.error.toUpperCase() : (/^(https?|webcal):/i.test(sub.url) ? "FEED" : "FILE") + "  ·  " + sub.url.replace(/^(https?|webcal):\/\//i, "")
                                label: true
                                color: sub.error ? Colours.accent : Colours.label
                                font.pixelSize: Tokens.font.tiny
                                font.letterSpacing: 1
                            }
                            Key {
                                anchors.right: parent.right
                                anchors.rightMargin: Tokens.s(8)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Tokens.s(30)
                                height: Tokens.s(30)
                                cut: Tokens.s(4)
                                icon: "delete"
                                tip: "Take this calendar off"
                                iconSize: 16
                                lamp: Colours.accent
                                onClicked: {
                                    const why = CalendarSync.unsubscribe(sub.url);
                                    if (why)
                                        root.fault = why;
                                }
                            }
                        }
                    }
                }

                Coast {
                    target: subsList
                }
            }

            Item {
                id: form

                visible: root.noting === ""
                y: parent.height - height
                width: parent.width
                height: root.importing ? subFields.height : root.editing === "" ? newKey.height : fields.height

                // another calendar: a name, where it comes from, a colour
                Column {
                    id: subFields

                    visible: root.importing
                    width: parent.width
                    spacing: Tokens.s(8)

                    Divider {
                        width: parent.width
                    }
                    Txt {
                        width: parent.width
                        elide: Text.ElideRight
                        text: "SUBSCRIBE  ·  URL OR .ICS FILE"
                        label: true
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.tiny
                    }
                    Entry {
                        id: subName

                        width: parent.width
                        prompt: "NAME ▸"
                        hint: "WORK"
                        next: subFrom.input
                        onAccepted: subFrom.input.forceActiveFocus()
                        onCancelled: root.endImport()
                    }
                    Row {
                        width: parent.width
                        spacing: Tokens.s(8)

                        Entry {
                            id: subFrom

                            width: parent.width - fromKey.width - parent.spacing
                            prompt: "FROM ▸"
                            hint: "HTTPS://… OR ~/FILE.ICS"
                            limit: 2000
                            next: subName.input
                            onAccepted: root.commitImport()
                            onCancelled: root.endImport()
                        }
                        Key {
                            id: fromKey

                            objectName: "plannerBrowse"
                            width: Tokens.s(76)
                            height: subFrom.height
                            text: "File"
                            onClicked: FilePicker.ask({
                                caller: "calendar",
                                owner: subFrom,
                                title: "Subscribe to a calendar file",
                                kinds: ["ics"],
                                kindsName: "Calendars"
                            }, answer => {
                                if (answer.ok)
                                    subFrom.text = FilePicker.tilde(answer.path);
                            })
                        }
                    }
                    Txt {
                        visible: root.fault !== ""
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: root.fault
                        label: true
                        color: Colours.accent
                        font.pixelSize: Tokens.font.tiny
                    }
                    // the colour its entries take
                    Row {
                        spacing: Tokens.s(6)

                        Repeater {
                            model: root.inks

                            Rectangle {
                                id: swatch

                                required property string modelData
                                required property int index

                                width: (subFields.width - Tokens.s(6) * (root.inks.length - 1)) / root.inks.length
                                height: Tokens.s(24)
                                color: modelData
                                opacity: root.ink === index || swatchMouse.containsMouse ? 1 : 0.45
                                border.width: root.ink === index ? 2 : 0
                                border.color: Colours.bright

                                MouseArea {
                                    id: swatchMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tick");
                                        root.ink = swatch.index;
                                    }
                                }
                            }
                        }
                    }
                    Row {
                        spacing: Tokens.s(8)

                        Key {
                            width: (subFields.width - Tokens.s(8)) / 2
                            height: Tokens.s(40)
                            text: "Subscribe"
                            lit: true
                            lamp: Colours.uranium
                            onClicked: root.commitImport()
                        }
                        Key {
                            width: (subFields.width - Tokens.s(8)) / 2
                            height: Tokens.s(40)
                            text: "Done"
                            onClicked: root.endImport()
                        }
                    }
                }

                Key {
                    id: newKey

                    visible: root.editing === "" && !root.importing
                    width: parent.width
                    height: Tokens.s(42)
                    text: "New entry"
                    lamp: Colours.coolant
                    onClicked: root.begin("")
                }

                Column {
                    id: fields

                    visible: root.editing !== "" && !root.importing
                    width: parent.width
                    spacing: Tokens.s(8)

                    Divider {
                        width: parent.width
                    }
                    Txt {
                        width: parent.width
                        elide: Text.ElideRight
                        text: (root.editing === "new" ? "NEW ENTRY" : "ENTRY") + "  ·  " + (root.formKey ? Qt.formatDate(Agenda.day(root.formKey), "ddd d MMM yyyy").toUpperCase() : "")
                        label: true
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.tiny
                    }
                    Entry {
                        id: titleIn

                        width: parent.width
                        prompt: "TITLE ▸"
                        next: timeIn.input
                        onAccepted: root.commit()
                        onCancelled: root.cancel()
                    }
                    Entry {
                        id: timeIn

                        width: parent.width
                        prompt: "AT ▸"
                        hint: "ALL DAY"
                        next: titleIn.input
                        onAccepted: root.commit()
                        onCancelled: root.cancel()
                    }
                    Txt {
                        visible: root.fault !== ""
                        text: root.fault
                        label: true
                        color: Colours.accent
                        font.pixelSize: Tokens.font.tiny
                    }
                    Key {
                        width: parent.width
                        height: Tokens.s(36)
                        text: Agenda.repeatName(root.repeat)
                        led: true
                        lit: root.repeat !== "none"
                        lamp: Colours.ion
                        onClicked: root.cycleRepeat()
                    }
                    // the reminders: a key each, any of them lit
                    Txt {
                        objectName: "remindSaid"
                        width: parent.width
                        elide: Text.ElideRight
                        text: "REMIND  ·  " + Agenda.leadsName(root.remind)
                        label: true
                        color: root.remind.length > 0 ? Colours.hazard : Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Row {
                        id: leadKeys

                        spacing: Tokens.s(6)

                        Repeater {
                            model: Agenda.leads

                            Key {
                                required property var modelData

                                objectName: "remind-" + modelData.minutes
                                width: (fields.width - leadKeys.spacing * (Agenda.leads.length - 1)) / Agenda.leads.length
                                height: Tokens.s(32)
                                text: modelData.name
                                fontSize: Tokens.font.tiny
                                latch: true
                                lit: root.remind.includes(modelData.minutes)
                                lamp: Colours.hazard
                                onClicked: root.flipRemind(modelData.minutes)
                            }
                        }
                    }
                    Row {
                        id: formKeys

                        readonly property int words: root.editing === "new" ? 2 : 3
                        readonly property real share: (fields.width - notesKey.width - spacing * words) / words

                        spacing: Tokens.s(8)

                        Key {
                            width: formKeys.share
                            height: Tokens.s(40)
                            text: "Save"
                            lit: true
                            lamp: Colours.uranium
                            onClicked: root.commit()
                        }
                        Key {
                            width: formKeys.share
                            height: Tokens.s(40)
                            text: "Cancel"
                            onClicked: root.cancel()
                        }
                        Key {
                            visible: root.editing !== "new"
                            width: formKeys.share
                            height: Tokens.s(40)
                            text: "Delete"
                            lamp: Colours.accent
                            onClicked: root.strike(root.editing)
                        }
                        // the entry saved, and on to its notes and files
                        Key {
                            id: notesKey

                            objectName: "formNotes"
                            width: Tokens.s(40)
                            height: Tokens.s(40)
                            icon: "edit_note"
                            tip: "Save it, and on to its notes and files"
                            lamp: Colours.coolant
                            onClicked: {
                                const id = root.commit();
                                if (id !== "")
                                    root.openNotes(id);
                            }
                        }
                    }
                }
            }
        }
    }

    // the calendar's own keys, while no field has them
    Item {
        id: keys

        focus: true
        Keys.onPressed: event => {
            switch (event.key) {
            // (back from the subscribed calendars; else nothing: Escape
            // never shuts the window)
            case Qt.Key_Escape:
                if (!root.importing)
                    return;
                root.endImport();
                break;
            case Qt.Key_Left:
                root.stepDay(-1);
                break;
            case Qt.Key_Right:
                root.stepDay(1);
                break;
            case Qt.Key_Up:
                root.stepDay(-7);
                break;
            case Qt.Key_Down:
                root.stepDay(7);
                break;
            case Qt.Key_PageUp:
                root.stepMonth(-1);
                break;
            case Qt.Key_PageDown:
                root.stepMonth(1);
                break;
            case Qt.Key_T:
            case Qt.Key_Home:
                root.pick(Agenda.todayKey);
                break;
            case Qt.Key_I:
                root.beginImport();
                break;
            case Qt.Key_N:
            case Qt.Key_Return:
            case Qt.Key_Enter:
                root.begin("");
                break;
            default:
                return;
            }
            event.accepted = true;
        }
    }

    // a field on glass: a prompt, what's typed, and a hint while it's empty
    component Entry: Display {
        id: entry

        property string prompt
        property string hint
        property alias text: input.text
        readonly property alias input: input
        // where Tab goes
        property Item next: null
        // the most it takes (a feed's URL runs long)
        property int limit: 160

        signal accepted
        signal cancelled

        // given a text to begin with, maybe with the form still up from
        // another entry: typed in at once, and Vim's u does not bring back
        // what the last one held
        function start(words: string): void {
            input.text = words;
            input.deselect();
            input.cursorPosition = words.length;
            inputVim.reset();
        }

        height: Tokens.s(40)
        padX: Tokens.s(12)
        padY: 0
        field: input

        Txt {
            id: promptText

            anchors.verticalCenter: parent.verticalCenter
            text: entry.prompt
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: 1.5
        }
        Txt {
            visible: input.text.length === 0
            anchors.left: promptText.right
            anchors.leftMargin: Tokens.s(10)
            anchors.verticalCenter: parent.verticalCenter
            text: entry.hint
            color: Colours.alpha(Colours.displayLabel, 0.55)
            font.pixelSize: Tokens.font.small
            font.letterSpacing: 1.5
        }
        TextInput {
            id: input
            TextScroll {}

            Keys.forwardTo: [inputVim]

            VimField {
                id: inputVim
            }

            anchors.left: promptText.right
            anchors.leftMargin: Tokens.s(10)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            color: Colours.displayText
            selectionColor: Colours.alpha(Colours.displayUranium, 0.4)
            selectedTextColor: Colours.displayText
            font.family: Tokens.font.mono
            font.pixelSize: Tokens.font.body
            clip: true
            selectByMouse: true
            maximumLength: entry.limit
            KeyNavigation.tab: entry.next
            KeyNavigation.backtab: entry.next
            cursorDelegate: Rectangle {
                // a character's width: it goes by the text
                width: Tokens.font.px(8)
                color: Colours.displayUranium
                opacity: input.activeFocus && blink.on ? 0.85 : 0

                Timer {
                    id: blink

                    property bool on: true

                    running: input.activeFocus
                    repeat: true
                    interval: 530
                    onTriggered: on = !on
                }
            }
            onAccepted: entry.accepted()
            Keys.onEscapePressed: entry.cancelled()
        }
    }
}
