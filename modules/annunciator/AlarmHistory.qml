// modules/annunciator/AlarmHistory.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// ALARM HISTORY: the annunciator's record, and the logs behind it, in a
// window of its own. Three books, a tab apiece:
//   ALARMS     every turn of the board's windows (Alarms.history): each
//              trip with what it said and its whole report, ACK, the
//              cause clearing, a return, RESET
//   JOURNAL    the system journal's errors (or worse, or warnings too), a
//              boot at a time
//   SHELL LOG  the shell's own log: its warnings and errors, or all of it
// The entries run newest first down the left, a day at a time; the one
// picked is read whole on the right (an alarm with the rest of its
// episode, trip to RESET), where it can be copied. Type to filter.
//
//   criticality-shell ipc call alarm-history toggle | open | close
AppWindow {
    id: win

    app: "alarms"
    shows: win
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))

    // 0 the alarms, 1 the journal, 2 the shell's log
    property int book: 0
    property string query: ""
    // the entry read on the right: the row itself (rows are rebuilt as
    // the record grows, so it is found again by its `id`)
    property string pickedId: ""
    readonly property var picked: rows.find(r => r.id === pickedId) ?? null

    onBookChanged: {
        pickedId = "";
        if (book === 1 && !journal.loaded)
            journal.read();
        if (book === 2)
            shellLog.read();
    }

    // What comes back with the window after a restart (AppWindow.shows):
    // the book, its filters and the entry read
    function leaves(): var {
        return {
            book: book,
            query: query,
            picked: pickedId,
            window: tileKey,
            trips: tripsOnly,
            boot: journal.boot,
            priority: journal.priority,
            worst: shellLog.worst
        };
    }
    function takes(c: var): void {
        tileKey = String(c.window ?? "");
        tripsOnly = c.trips === true;
        // (both set before the journal is read, once, as its book opens)
        journal.held = true;
        journal.boot = Number(c.boot) || 0;
        if ([2, 3, 4].includes(c.priority))
            journal.priority = c.priority;
        journal.held = false;
        if (["E", "W", ""].includes(c.worst))
            shellLog.worst = c.worst;
        search.text = String(c.query ?? "");
        if ([0, 1, 2].includes(c.book))
            tabs.currentIndex = c.book;
        pickedId = String(c.picked ?? "");
    }

    readonly property var levels: ["EMERG", "ALERT", "CRIT", "ERR", "WARN", "NOTICE", "INFO", "DEBUG"]

    function day(ms: real): string {
        return Qt.formatDate(new Date(ms), "dddd d MMMM yyyy").toUpperCase();
    }
    function clock(ms: real): string {
        return Qt.formatTime(new Date(ms), "HH:mm:ss");
    }
    function stamp(ms: real): string {
        return Qt.formatDateTime(new Date(ms), "yyyy-MM-dd HH:mm:ss");
    }
    // "+4 min 10 s" from one moment to the next
    function after(ms: real): string {
        const s = Math.max(0, Math.round(ms / 1000));
        if (s < 60)
            return "+" + s + " s";
        if (s < 3600)
            return "+" + Math.floor(s / 60) + " min" + (s % 60 ? " " + s % 60 + " s" : "");
        if (s < 86400)
            return "+" + Math.floor(s / 3600) + " h" + (Math.floor(s / 60) % 60 ? " " + Math.floor(s / 60) % 60 + " min" : "");
        return "+" + Math.floor(s / 86400) + " d " + Math.floor(s / 3600) % 24 + " h";
    }
    function matches(r: var): bool {
        const words = query.toLowerCase().split(/\s+/).filter(w => w.length > 0);
        if (words.length === 0)
            return true;
        const hay = (r.tag + " " + r.source + " " + r.text + " " + (r.more ?? "")).toLowerCase();
        return words.every(w => hay.includes(w));
    }

    // ---- the alarms ----------------------------------------------------

    property string tileKey: ""
    property bool tripsOnly: false

    function alarmTag(e: var): string {
        return e.ev === "trip" ? (e.first ? "FIRST OUT" : "TRIP") : e.ev.toUpperCase();
    }
    function alarmTone(e: var): string {
        return ({
                trip: e.warn ? "hazard" : "accent",
                ack: "label",
                clear: "uranium",
                back: "hazard",
                reset: "coolant"
            })[e.ev] ?? "label";
    }
    readonly property var alarmRows: {
        const h = Alarms.history;
        const out = [];
        for (let i = h.length - 1; i >= 0; i--) {
            const e = h[i];
            if (tileKey && e.key !== tileKey)
                continue;
            if (tripsOnly && e.ev !== "trip")
                continue;
            const r = {
                id: e.at + ":" + e.key + ":" + e.ev,
                index: i,
                at: e.at,
                day: day(e.at),
                tag: alarmTag(e),
                tone: alarmTone(e),
                source: e.legend,
                text: e.detail || e.what,
                more: (e.report ?? []).join(" ")
            };
            if (matches(r))
                out.push(r);
        }
        return out;
    }
    // the turns of one window from the trip at or before `index` to the
    // RESET after it
    function episode(index: int): var {
        const h = Alarms.history;
        const key = h[index]?.key;
        if (!key)
            return [];
        // back to its trip (or as far as the record goes, short of the
        // RESET before it)
        let from = index;
        for (let i = index; i >= 0; i--) {
            if (h[i].key !== key)
                continue;
            if (i !== index && h[i].ev === "reset")
                break;
            from = i;
            if (h[i].ev === "trip")
                break;
        }
        const out = [];
        for (let i = from; i < h.length; i++) {
            if (h[i].key !== key)
                continue;
            if (i > from && h[i].ev === "trip")
                break;
            out.push(Object.assign({
                index: i
            }, h[i]));
            if (h[i].ev === "reset")
                break;
        }
        return out;
    }
    // trips by window, most first
    readonly property var tally: {
        const by = {};
        for (const e of Alarms.history) {
            if (e.ev !== "trip")
                continue;
            const t = by[e.key] ?? (by[e.key] = {
                    legend: e.legend,
                    warn: e.warn,
                    n: 0,
                    last: 0
                });
            t.n++;
            t.last = Math.max(t.last, e.at);
        }
        return Object.keys(by).map(k => by[k]).sort((a, b) => b.n - a.n || b.last - a.last);
    }

    // ---- the journal ---------------------------------------------------

    QtObject {
        id: journal

        // a boot by its offset (0 this one, -1 the one before), and the
        // worst priority read: 3 errors and worse
        property int boot: 0
        property int priority: 3
        // its filters are being set: not read at each
        property bool held: false
        property var boots: []
        property var entries: []
        property bool loaded: false
        property string failed: ""
        // read only so many: a noisy boot can hold tens of thousands
        readonly property int limit: 3000

        function read(): void {
            if (held)
                return;
            loaded = true;
            failed = "";
            if (!bootsProc.running)
                bootsProc.running = true;
            if (journalProc.running)
                return;
            journalProc.command = ["journalctl", "-b", String(boot), "-p", String(priority), "-o", "json", "-q", "--no-pager", "-n", String(limit), "--output-fields=MESSAGE,PRIORITY,SYSLOG_IDENTIFIER,_COMM,_SYSTEMD_UNIT,_SYSTEMD_USER_UNIT,_PID,_TRANSPORT"];
            journalProc.running = true;
        }

        onBootChanged: read()
        onPriorityChanged: read()
    }

    Process {
        id: journalProc

        stdout: StdioCollector {
            id: journalText
        }
        onExited: code => {
            if (code !== 0) {
                journal.failed = code === 127 ? "journalctl isn't installed" : "journalctl gave nothing back (" + code + ")";
                journal.entries = [];
                return;
            }
            const out = [];
            for (const line of journalText.text.split("\n")) {
                if (!line)
                    continue;
                try {
                    const j = JSON.parse(line);
                    let msg = j.MESSAGE ?? "";
                    // a message that isn't text comes as its bytes
                    if (Array.isArray(msg))
                        msg = String.fromCharCode(...msg.filter(b => b >= 9));
                    out.push({
                        at: Number(j.__REALTIME_TIMESTAMP) / 1000,
                        cursor: j.__CURSOR,
                        priority: Number(j.PRIORITY ?? 6),
                        ident: j.SYSLOG_IDENTIFIER || j._COMM || (j._TRANSPORT === "kernel" ? "kernel" : "?"),
                        unit: j._SYSTEMD_UNIT ?? "",
                        userUnit: j._SYSTEMD_USER_UNIT ?? "",
                        pid: j._PID ?? "",
                        message: String(msg)
                    });
                } catch (err) {}
            }
            journal.entries = out.reverse();
        }
    }
    Process {
        id: bootsProc

        command: ["journalctl", "--list-boots", "-o", "json", "--no-pager", "-q"]
        stdout: StdioCollector {
            id: bootsText
        }
        onExited: code => {
            try {
                const list = JSON.parse(bootsText.text);
                journal.boots = list.slice(-30).reverse();
            } catch (err) {
                journal.boots = [];
            }
        }
    }

    readonly property var journalRows: {
        const out = [];
        for (const e of journal.entries) {
            const r = {
                id: e.cursor ?? e.at + e.message,
                at: e.at,
                day: day(e.at),
                tag: levels[e.priority] ?? String(e.priority),
                tone: e.priority <= 2 ? "accent" : e.priority === 3 ? "peach" : e.priority === 4 ? "hazard" : "label",
                source: e.ident,
                text: e.message.replace(/\s+/g, " "),
                more: e.unit + " " + e.userUnit,
                entry: e
            };
            if (matches(r))
                out.push(r);
        }
        return out;
    }

    // ---- the shell's log -----------------------------------------------

    QtObject {
        id: shellLog

        // "W": warnings and errors; "E": errors; "": everything
        property string worst: "W"
        property var entries: []
        readonly property int limit: 4000

        function read(): void {
            // "2026-12-17 17:25:35.339 W [qs.desktopentry] message"; a
            // line that isn't one carries on the one before
            const out = [];
            for (const line of Logger.tail(limit).split("\n")) {
                const m = line.match(/^(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)\.(\d{3}) ([DIWEC]) \[([^\]]*)\] ?(.*)$/);
                if (m) {
                    out.push({
                        at: new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6], +m[7]).getTime(),
                        level: m[8],
                        category: m[9],
                        message: m[10],
                        n: out.length
                    });
                } else if (out.length > 0 && line) {
                    out[out.length - 1].message += "\n" + line;
                }
            }
            entries = out.reverse();
        }
    }

    readonly property var shellRows: {
        const out = [];
        const wanted = shellLog.worst === "E" ? "EC" : shellLog.worst === "W" ? "WEC" : "DIWEC";
        for (const e of shellLog.entries) {
            if (!wanted.includes(e.level))
                continue;
            const r = {
                id: e.at + ":" + e.n,
                at: e.at,
                day: day(e.at),
                tag: ({
                        D: "DEBUG",
                        I: "INFO",
                        W: "WARN",
                        E: "ERROR",
                        C: "FATAL"
                    })[e.level],
                tone: e.level === "W" ? "hazard" : e.level === "E" || e.level === "C" ? "accent" : e.level === "I" ? "label" : "engraving",
                source: e.category,
                text: e.message.replace(/\s+/g, " "),
                entry: e
            };
            if (matches(r))
                out.push(r);
        }
        return out;
    }

    // the rows on show, each day's first carrying its heading
    readonly property var rows: {
        const r = book === 0 ? alarmRows : book === 1 ? journalRows : shellRows;
        for (let i = 0; i < r.length; i++)
            r[i].head = i === 0 || r[i - 1].day !== r[i].day;
        return r;
    }
    readonly property int total: book === 0 ? Alarms.history.length : book === 1 ? journal.entries.length : shellLog.entries.length

    // the picked entry as text, for the clipboard
    function asText(r: var): string {
        if (!r)
            return "";
        if (book === 0) {
            const ep = episode(r.index);
            const trip = ep.find(e => e.ev === "trip");
            const lines = [r.source + " · " + Alarms.history[r.index].what];
            for (const e of ep)
                lines.push(stamp(e.at) + "  " + alarmTag(e).padEnd(9) + "  " + (e.detail || ""));
            if (trip?.report?.length)
                lines.push("", ...trip.report);
            return lines.join("\n");
        }
        const e = r.entry;
        if (book === 1)
            return stamp(e.at) + "  " + r.tag + "  " + e.ident + (e.pid ? "[" + e.pid + "]" : "") + (e.unit ? " (" + e.unit + ")" : "") + "\n" + e.message;
        return stamp(e.at) + "  " + r.tag + "  [" + e.category + "]  " + e.message;
    }

    Component.onCompleted: shellLog.read()

    // ---- the window ------------------------------------------------------

    Item {
        id: desk

        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Down || event.key === Qt.Key_J)
                list.step(1);
            else if (event.key === Qt.Key_Up || event.key === Qt.Key_K)
                list.step(-1);
            else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F)
                search.forceActiveFocus();
            else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C)
                Quickshell.clipboardText = win.asText(win.picked);
            else if (event.key === Qt.Key_F5)
                refresh.clicked();
            else
                return;
            event.accepted = true;
        }

        // ---- header ----------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Tokens.t(44)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: Alarms.unacked > 0 ? (Alarms.severe ? Colours.accent : Colours.hazard) : Alarms.standing > 0 ? Colours.hazard : Colours.uranium
            }
            Column {
                x: Tokens.t(14)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    text: "ALARM HISTORY"
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
                Txt {
                    text: {
                        const h = Alarms.history;
                        const trips = h.filter(e => e.ev === "trip").length;
                        return (h.length > 0 ? trips + " TRIPS ON RECORD SINCE " + Qt.formatDate(new Date(h[0].at), "d MMM yyyy").toUpperCase() : "NOTHING ON RECORD YET") + "  ·  " + (Alarms.unacked > 0 ? Alarms.unacked + " UNACKNOWLEDGED" : Alarms.standing > 0 ? Alarms.standing + " STANDING" : "BOARD CLEAR");
                    }
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
            }
            SetTabBar {
                id: tabs

                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: tabAlarms.implicitWidth + tabJournal.implicitWidth + tabShell.implicitWidth
                onCurrentIndexChanged: win.book = currentIndex

                SetTabButton {
                    id: tabAlarms

                    width: implicitWidth
                    text: "Alarms"
                    glyph: "warning"
                    tone: Colours.hazard
                }
                SetTabButton {
                    id: tabJournal

                    width: implicitWidth
                    text: "Journal"
                    glyph: "receipt_long"
                    tone: Colours.peach
                }
                SetTabButton {
                    id: tabShell

                    width: implicitWidth
                    text: "Shell log"
                    glyph: "terminal"
                    tone: Colours.coolant
                }
            }
        }

        // ---- the filters -----------------------------------------------
        Item {
            id: filters

            x: header.x
            y: header.y + header.height + Tokens.t(14)
            width: header.width
            height: Tokens.t(28)

            Row {
                id: filterKeys

                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(12)

                // the alarms: one window, trips alone, and clearing it all
                SetCombo {
                    visible: win.book === 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(250)
                    options: [
                        {
                            v: "",
                            l: "Every window"
                        }
                    ].concat(Alarms.tiles.map(t => ({
                                v: t.key,
                                l: t.legend.replace("\n", " ")
                            })))
                    value: win.tileKey
                    onPicked: v => win.tileKey = v
                }
                SetCheck {
                    visible: win.book === 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Trips only"
                    checked: win.tripsOnly
                    onToggled: win.tripsOnly = checked
                }
                SetButton {
                    id: wipe

                    // twice to clear: the first click arms it
                    property bool armed: false

                    visible: win.book === 0
                    anchors.verticalCenter: parent.verticalCenter
                    enabled: Alarms.history.length > 0
                    text: armed ? "Clear: sure?" : "Clear record"
                    glyph: "delete_sweep"
                    tone: armed ? Colours.accent : Colours.hazard
                    onClicked: {
                        if (armed) {
                            Alarms.clearHistory();
                            win.pickedId = "";
                            armed = false;
                        } else {
                            armed = true;
                            disarm.restart();
                        }
                    }

                    Timer {
                        id: disarm

                        interval: 3000
                        onTriggered: wipe.armed = false
                    }
                }

                // the journal: a boot, and how bad
                SetCombo {
                    visible: win.book === 1
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(300)
                    options: journal.boots.length === 0 ? [
                        {
                            v: 0,
                            l: "This boot"
                        }
                    ] : journal.boots.map(b => ({
                                v: Number(b.index),
                                l: (Number(b.index) === 0 ? "This boot" : "Boot " + b.index) + "  ·  " + Qt.formatDateTime(new Date(b.first_entry / 1000), "d MMM HH:mm") + " to " + (Number(b.index) === 0 ? "now" : Qt.formatDateTime(new Date(b.last_entry / 1000), "d MMM HH:mm"))
                            }))
                    value: journal.boot
                    onPicked: v => journal.boot = v
                }
                SetCombo {
                    visible: win.book === 1
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(200)
                    options: [
                        {
                            v: 2,
                            l: "Critical and worse"
                        },
                        {
                            v: 3,
                            l: "Errors and worse"
                        },
                        {
                            v: 4,
                            l: "Warnings and worse"
                        }
                    ]
                    value: journal.priority
                    onPicked: v => journal.priority = v
                }

                // the shell's log: how much of it
                SetCombo {
                    visible: win.book === 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(220)
                    options: [
                        {
                            v: "E",
                            l: "Errors"
                        },
                        {
                            v: "W",
                            l: "Warnings and errors"
                        },
                        {
                            v: "",
                            l: "Everything"
                        }
                    ]
                    value: shellLog.worst
                    onPicked: v => shellLog.worst = v
                }
                SetButton {
                    visible: win.book === 2
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Open the file"
                    glyph: "open_in_new"
                    onClicked: Quickshell.execDetached(["xdg-open", Logger.path])
                }
                SetButton {
                    id: refresh

                    visible: win.book !== 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: journalProc.running ? "Reading…" : "Read again"
                    glyph: "sync"
                    onClicked: {
                        if (win.book === 1)
                            journal.read();
                        else if (win.book === 2)
                            shellLog.read();
                    }
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(4)

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "search"
                    size: Tokens.ti(17)
                    color: win.query ? Colours.coolant : Colours.label
                }
                SetField {
                    id: search

                    // (narrower where the keys need the room: at the
                    // window's least width it lay over CLEAR RECORD)
                    width: Math.max(Tokens.t(120), Math.min(Tokens.t(220), filters.width - filterKeys.width - Tokens.t(40)))
                    scratch: true
                    hint: "filter  (Ctrl+F)"
                    onTextChanged: win.query = text
                    Keys.onEscapePressed: event => {
                        if (text !== "")
                            text = "";
                        else
                            desk.forceActiveFocus();
                    }
                    Keys.onDownPressed: list.step(1)
                    Keys.onUpPressed: list.step(-1)
                }
            }
        }

        // ---- the entries -----------------------------------------------
        Rectangle {
            id: listBox

            x: header.x
            y: filters.y + filters.height + Tokens.t(12)
            width: Math.round((header.width - Tokens.t(16)) * 0.55)
            height: parent.height - y - foot.height - Tokens.t(12)
            color: Colours.mantle
            border.width: 1
            border.color: Colours.edge

            ListView {
                id: list

                // move the pick by `by` rows, and keep it in view
                function step(by: int): void {
                    const rows = win.rows;
                    if (rows.length === 0)
                        return;
                    const at = rows.findIndex(r => r.id === win.pickedId);
                    const to = at < 0 ? 0 : Math.max(0, Math.min(rows.length - 1, at + by));
                    win.pickedId = rows[to].id;
                    positionViewAtIndex(to, ListView.Contain);
                }

                anchors.fill: parent
                anchors.margins: 1
                clip: true
                model: win.rows
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true
                T.ScrollBar.vertical: SetScrollBar {}

                delegate: Item {
                    id: row

                    required property var modelData
                    readonly property bool chosen: win.pickedId === modelData.id
                    readonly property color tone: Colours[modelData.tone] ?? Colours.label
                    // the day's heading, over its first entry
                    readonly property real headHeight: modelData.head ? Tokens.t(30) : 0

                    width: ListView.view.width
                    height: headHeight + Tokens.t(28)

                    Item {
                        visible: row.modelData.head
                        width: parent.width
                        height: row.headHeight

                        Txt {
                            x: Tokens.t(12)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Tokens.t(5)
                            text: row.modelData.day
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                            font.weight: Font.Bold
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            x: Tokens.t(12)
                            width: parent.width - Tokens.t(24)
                            height: 1
                            color: Colours.edge
                        }
                    }
                    Rectangle {
                        y: row.headHeight
                        width: parent.width
                        height: parent.height - y
                        color: row.chosen ? Colours.surface0 : rowMouse.containsMouse ? Colours.surfaceContainerLow : "transparent"
                    }
                    Rectangle {
                        visible: row.chosen
                        y: row.headHeight
                        width: Tokens.t(3)
                        height: parent.height - y
                        color: row.tone
                    }
                    Txt {
                        id: when

                        x: Tokens.t(12)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: row.headHeight / 2
                        text: win.clock(row.modelData.at)
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                    Txt {
                        id: tagText

                        x: when.x + Tokens.t(70)
                        width: Tokens.t(92)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: row.headHeight / 2
                        text: row.modelData.tag
                        label: true
                        color: row.tone
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                    Txt {
                        id: sourceText

                        x: tagText.x + tagText.width + Tokens.t(8)
                        width: Math.min(implicitWidth, Tokens.t(win.book === 0 ? 200 : 150))
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: row.headHeight / 2
                        text: row.modelData.source
                        color: row.chosen ? Colours.bright : Colours.text
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                    Txt {
                        anchors.left: sourceText.right
                        anchors.leftMargin: Tokens.t(10)
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.t(14)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: row.headHeight / 2
                        text: row.modelData.text
                        textFormat: Text.PlainText
                        color: row.chosen ? Colours.text : Colours.label
                        font.pixelSize: Tokens.font.tiny
                        elide: Text.ElideRight
                    }
                    MouseArea {
                        id: rowMouse

                        y: row.headHeight
                        width: parent.width
                        height: parent.height - y
                        hoverEnabled: true
                        onClicked: {
                            Sounds.play("tick");
                            win.pickedId = row.modelData.id;
                            desk.forceActiveFocus();
                        }
                    }
                }

                Coast {
                    target: list
                }
            }

            Txt {
                visible: win.rows.length === 0
                anchors.centerIn: parent
                width: parent.width - Tokens.t(40)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: {
                    if (win.book === 1 && journalProc.running)
                        return "Reading the journal…";
                    if (win.book === 1 && journal.failed)
                        return journal.failed;
                    if (win.total > 0)
                        return "Nothing here matches.";
                    if (win.book === 0)
                        return Config.alarms.history > 0 ? "Nothing on record yet: the board hasn't tripped since the record began." : "The record is off (alarms.history is 0).";
                    if (win.book === 1)
                        return "No messages that bad this boot.";
                    return "The shell's log is empty, or off (logging.enabled).";
                }
                color: Colours.label
                font.pixelSize: Tokens.font.small
            }
        }

        // ---- the entry, whole ------------------------------------------
        Rectangle {
            id: sheet

            readonly property var r: win.picked
            readonly property color tone: r ? Colours[r.tone] ?? Colours.label : Colours.label
            readonly property var alarm: win.book === 0 && r ? Alarms.history[r.index] : null
            readonly property var turns: alarm ? win.episode(r.index) : []
            readonly property var report: (turns.find(e => e.ev === "trip") ?? alarm)?.report ?? []

            anchors.left: listBox.right
            anchors.leftMargin: Tokens.t(16)
            anchors.right: header.right
            y: listBox.y
            height: listBox.height
            color: Colours.mantle
            border.width: 1
            border.color: Colours.edge

            Flickable {
                id: read

                anchors.fill: parent
                anchors.margins: Tokens.t(16)
                contentHeight: page.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: SetScrollBar {}

                Column {
                    id: page

                    width: read.width - Tokens.t(10)
                    spacing: Tokens.t(10)

                    // ---- nothing picked: the board's record in brief
                    Column {
                        visible: !sheet.r
                        width: parent.width
                        spacing: Tokens.t(8)

                        Txt {
                            text: win.book === 0 ? "TRIPS BY WINDOW" : "READING"
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                            font.weight: Font.Bold
                        }
                        Txt {
                            visible: win.book !== 0 || win.tally.length === 0
                            width: parent.width
                            text: win.book === 0 ? "No trips on record." : "Pick an entry to read it whole. The arrows go up and down the list, Ctrl+C copies the one picked."
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.small
                            wrapMode: Text.Wrap
                        }
                        Repeater {
                            model: win.book === 0 ? win.tally : []

                            Item {
                                id: bar

                                required property var modelData
                                readonly property real most: win.tally[0]?.n ?? 1

                                width: page.width
                                height: Tokens.t(34)

                                Txt {
                                    width: parent.width - count.width - Tokens.t(10)
                                    text: bar.modelData.legend
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.tiny
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                Txt {
                                    id: count

                                    anchors.right: parent.right
                                    text: bar.modelData.n + "  ·  LAST " + Qt.formatDateTime(new Date(bar.modelData.last), "d MMM HH:mm").toUpperCase()
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Rectangle {
                                    y: Tokens.t(20)
                                    width: parent.width
                                    height: Tokens.t(6)
                                    color: Colours.crust
                                    border.width: 1
                                    border.color: Colours.edge

                                    Rectangle {
                                        x: 1
                                        y: 1
                                        width: Math.max(2, (parent.width - 2) * bar.modelData.n / bar.most)
                                        height: parent.height - 2
                                        color: bar.modelData.warn ? Colours.hazard : Colours.accent
                                    }
                                }
                            }
                        }
                    }

                    // ---- an entry
                    Txt {
                        visible: !!sheet.r
                        width: parent.width
                        text: sheet.r?.source ?? ""
                        color: sheet.tone
                        font.pixelSize: Tokens.font.body
                        font.weight: Font.Bold
                        font.letterSpacing: 1
                        wrapMode: Text.Wrap
                    }
                    Txt {
                        visible: !!sheet.r
                        width: parent.width
                        text: sheet.r ? sheet.r.tag + "  ·  " + win.stamp(sheet.r.at) : ""
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                    // what the window means
                    Txt {
                        visible: !!sheet.alarm
                        width: parent.width
                        text: sheet.alarm?.what ?? ""
                        color: Colours.text
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.Wrap
                    }
                    // a journal message's particulars
                    Txt {
                        visible: win.book === 1 && !!sheet.r
                        width: parent.width
                        text: {
                            const e = sheet.r?.entry;
                            if (!e)
                                return "";
                            return [e.pid ? "PID " + e.pid : "", e.unit ? "UNIT " + e.unit : "", e.userUnit ? "USER UNIT " + e.userUnit : ""].filter(s => s).join("  ·  ");
                        }
                        color: Colours.coolant
                        font.pixelSize: Tokens.font.tiny
                        wrapMode: Text.WrapAnywhere
                    }

                    // the episode: trip to RESET, with the time between
                    Column {
                        visible: sheet.turns.length > 0
                        width: parent.width
                        spacing: Tokens.t(4)

                        Txt {
                            text: "EPISODE"
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                            font.weight: Font.Bold
                        }
                        Repeater {
                            model: sheet.turns

                            Item {
                                id: turn

                                required property var modelData
                                required property int index
                                readonly property bool here: modelData.index === sheet.r?.index

                                width: page.width
                                height: Tokens.t(22)

                                Rectangle {
                                    anchors.fill: parent
                                    color: turn.here ? Colours.surface0 : "transparent"
                                }
                                Txt {
                                    id: turnTag

                                    x: Tokens.t(8)
                                    width: Tokens.t(96)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: win.alarmTag(turn.modelData)
                                    label: true
                                    color: Colours[win.alarmTone(turn.modelData)]
                                    font.pixelSize: Tokens.font.tiny
                                    font.weight: Font.Bold
                                }
                                Txt {
                                    id: turnWhen

                                    anchors.left: turnTag.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: turn.index === 0 ? win.stamp(turn.modelData.at) : win.after(turn.modelData.at - sheet.turns[0].at)
                                    color: Colours.text
                                    font.pixelSize: Tokens.font.tiny
                                }
                                Txt {
                                    anchors.left: turnWhen.right
                                    anchors.leftMargin: Tokens.t(12)
                                    anchors.right: parent.right
                                    anchors.rightMargin: Tokens.t(8)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: turn.modelData.detail ?? ""
                                    textFormat: Text.PlainText
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                    elide: Text.ElideRight
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Sounds.play("tick");
                                        const e = turn.modelData;
                                        win.pickedId = e.at + ":" + e.key + ":" + e.ev;
                                    }
                                }
                            }
                        }
                    }

                    // the whole of it, behind glass, to be read and copied
                    Txt {
                        visible: !!sheet.r
                        text: win.book === 0 ? (sheet.report.length > 0 ? "REPORT  ·  " + sheet.report.length + (sheet.report.length === 1 ? " LINE" : " LINES") : "REPORT") : "MESSAGE"
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                    }
                    Display {
                        visible: !!sheet.r
                        width: parent.width
                        padX: Tokens.t(10)
                        padY: Tokens.t(8)

                        TextEdit {
                            width: parent.width
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            textFormat: TextEdit.PlainText
                            text: {
                                const r = sheet.r;
                                if (!r)
                                    return "";
                                if (win.book === 0) {
                                    const lines = sheet.report;
                                    if (lines.length === 0)
                                        return sheet.alarm?.detail || "Nothing more was said.";
                                    return lines.map((l, i) => String(i + 1).padStart(2, "0") + "  " + l).join("\n");
                                }
                                return r.entry.message;
                            }
                            color: Colours.displayText
                            selectionColor: Colours.coolant
                            selectedTextColor: Colours.crust
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.tiny
                        }
                    }
                    SetButton {
                        visible: !!sheet.r
                        text: "Copy"
                        glyph: "content_copy"
                        tip: "The entry as text (Ctrl+C)"
                        onClicked: Quickshell.clipboardText = win.asText(sheet.r)
                    }
                }

                Coast {
                    target: read
                }
            }
        }

        // ---- status bar --------------------------------------------------
        Rectangle {
            id: foot

            anchors.bottom: parent.bottom
            width: parent.width
            height: Tokens.t(26)
            color: Colours.crust

            Rectangle {
                width: parent.width
                height: 1
                color: Colours.edge
            }
            Txt {
                x: Tokens.t(12)
                width: parent.width - x * 2
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: {
                    const shown = win.rows.length + " OF " + win.total + " SHOWN";
                    if (win.book === 0)
                        return shown + "  ·  KEEPS THE LAST " + Config.alarms.history + "  ·  " + Alarms.historyPath;
                    if (win.book === 1)
                        return shown + (win.total >= journal.limit ? "  ·  THE LATEST " + journal.limit : "") + "  ·  journalctl -b " + journal.boot + " -p " + journal.priority;
                    return shown + "  ·  THE LAST " + shellLog.limit + " LINES  ·  " + Logger.path;
                }
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
                font.letterSpacing: 0.6
                elide: Text.ElideMiddle
            }
        }
    }
}
