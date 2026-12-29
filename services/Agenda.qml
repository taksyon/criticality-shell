// services/Agenda.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The shift calendar's entries, and their reminders.
//
// An entry is a title on a day, at a time or all day, once or repeating
// (daily, weekly, monthly, yearly), with reminders some while ahead of it,
// as many of `leads` as are wanted, or none. They are kept in
// $XDG_STATE_HOME/criticality/calendar.json:
//
//   { "entries": [ { "id": "…", "title": "Dentist", "date": "2026-12-18",
//                    "time": "14:30", "repeat": "none", "remind": [1440, 10],
//                    "notes": "bring the forms",
//                    "files": [ "my7at0k3x/forms.pdf" ] } ] }
//
// `time` is "" for an all-day entry; `remind` is minutes ahead, the furthest
// ahead first, [] for no reminder (a number, as it was before an entry could
// have several, is read as the one). An all-day entry's reminders count from
// `allDayAt` (09:00).
// `notes` is plain text of any length, `files` what was put on the entry
// (services/Enclosures.qml, copies in calendar-files beside the file):
// both are the entry's, the same on each day a repeating one comes.
//
// A reminder is a desktop notification (notify-send), so it comes up as a
// popup and stays in the event log; clicked, it opens the calendar on the
// entry's day with the entry lit. One that fell due while the shell was
// down or the machine asleep is sent when it's back, if that is within
// twelve hours; of several of one entry's, the last to fall due. Entries
// written for a time already gone don't remind.
//
// The full calendar is a window of its own (modules/planner), opened on a
// day by show(day) and through its entry in ShellApps ("calendar").
Singleton {
    id: root

    property var entries: []
    property bool loaded: false
    // "", or what a refused change says: calendar.json can't be read
    readonly property string refusal: store.refusal

    // ---- the window ----------------------------------------------------
    // open (its entry's flag: set by the entry and its keeper, never here)
    property bool windowOpen: false
    // the day it was last asked to open on ("" for none: it opens on
    // today, or stays on the day it was on)
    property string asked: ""
    // asked for on a day while it is open: it goes there
    signal dayAsked(string day)
    // what the window shows (modules/planner/PlannerPane.qml), while open
    property var pane: null

    onWindowOpenChanged: if (!windowOpen)
        asked = ""
    // turned off while it is open, it is shut (and stays shut when the
    // calendar is turned on again)
    Connections {
        target: Config.calendar

        function onEnabledChanged(): void {
            if (!Config.calendar.enabled)
                root.windowOpen = false;
        }
    }

    // Open the window (or bring it to you), on a day "2026-12-18" if one
    // is given. Nothing while the calendar is turned off.
    function show(day: string): void {
        if (!Config.calendar.enabled)
            return;
        asked = validDay(day ?? "") ? day : "";
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("calendar", false);
        if (asked)
            dayAsked(asked);
    }

    readonly property var repeats: [
        {
            key: "none",
            name: "Once"
        },
        {
            key: "daily",
            name: "Daily"
        },
        {
            key: "weekly",
            name: "Weekly"
        },
        {
            key: "monthly",
            name: "Monthly"
        },
        {
            key: "yearly",
            name: "Yearly"
        }
    ]
    // how long ahead an entry can remind: any of them, together (`name` on
    // its key, `said` in a sentence, which breaks only between two of them)
    readonly property var leads: [
        {
            minutes: 0,
            name: "On time",
            said: "on\u00a0time"
        },
        {
            minutes: 10,
            name: "10 min",
            said: "10\u00a0min\u00a0ahead"
        },
        {
            minutes: 60,
            name: "1 hour",
            said: "1h\u00a0ahead"
        },
        {
            minutes: 1440,
            name: "1 day",
            said: "1d\u00a0ahead"
        }
    ]
    // when an all-day entry is taken to start, for its reminder
    readonly property int allDayAt: 9 * 60

    // today, changing only at midnight
    readonly property string todayKey: key(Time.now)
    readonly property date today: day(todayKey)
    // the next few, from today on
    readonly property var upcoming: ahead(today, 4, 60)

    function pad(n: int): string {
        return n < 10 ? "0" + n : String(n);
    }

    // a day as "2026-12-18", and back (local midnight)
    function key(d): string {
        return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate());
    }

    function day(k: string): date {
        const p = k.split("-");
        return new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]));
    }

    function validDay(k: string): bool {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(k))
            return false;
        return key(day(k)) === k;
    }

    // "14:30" from 14:30, 1430, 14, 2pm, 2.30 pm; "" from nothing (all
    // day); null from what isn't a time
    function parseTime(s): var {
        const t = String(s ?? "").trim().toLowerCase();
        if (!t || t === "all day")
            return "";
        const m = t.match(/^(\d{1,2})(?:[:.h]?(\d{2}))?\s*(am?|pm?)?$/);
        if (!m)
            return null;
        let h = Number(m[1]);
        const min = Number(m[2] ?? 0);
        if (m[3]) {
            if (h < 1 || h > 12)
                return null;
            if (m[3][0] === "p" && h < 12)
                h += 12;
            if (m[3][0] === "a" && h === 12)
                h = 0;
        }
        if (h > 23 || min > 59)
            return null;
        return pad(h) + ":" + pad(min);
    }

    // a stored time as the clock shows it
    function showTime(t: string): string {
        if (!t)
            return "";
        const p = t.split(":");
        return Qt.formatTime(new Date(2000, 0, 1, Number(p[0]), Number(p[1])), Time.twentyFour ? "HH:mm" : "h:mm AP");
    }

    // an entry's reminders from what is kept of them, or asked for: those
    // there are, once each, the furthest ahead first
    function cleanLeads(kept: var): var {
        const want = (Array.isArray(kept) ? kept : [kept]).filter(m => typeof m === "number");
        return leads.map(l => l.minutes).filter(m => want.includes(m)).sort((a, b) => b - a);
    }
    // and in words, each with its own "ahead", or two of them read as one
    // reminder a day and an hour ahead: "Remind 1d ahead, 1h ahead and on
    // time", "No reminder"
    function leadsSaid(list: var): string {
        const said = list.map(m => leads.find(l => l.minutes === m).said);
        if (said.length === 0)
            return "No reminder";
        return "Remind " + (said.length > 1 ? said.slice(0, -1).join(", ") + " and " : "") + said[said.length - 1];
    }

    function repeatName(k: string): string {
        return (repeats.find(r => r.key === k) ?? repeats[0]).name;
    }

    function occurs(e, d): bool {
        const k = key(d);
        if (e.date === k)
            return true;
        if (e.repeat === "none" || k < e.date)
            return false;
        const s = day(e.date);
        switch (e.repeat) {
        case "daily":
            return true;
        case "weekly":
            return s.getDay() === d.getDay();
        case "monthly":
            return s.getDate() === d.getDate();
        case "yearly":
            return s.getDate() === d.getDate() && s.getMonth() === d.getMonth();
        }
        return false;
    }

    // a day's entries: all-day first, then by the clock
    // an entry's colour: a subscription's own, else by whether it has a time
    function colourOf(e): color {
        return e.readOnly && e.colour ? e.colour : e.time ? Colours.coolant : Colours.hazard;
    }

    // the entries of a day, subscriptions' events among them
    function on(d): var {
        return entries.filter(e => occurs(e, d)).concat(CalendarSync.on(key(d))).sort((a, b) => a.time < b.time ? -1 : a.time > b.time ? 1 : a.title.localeCompare(b.title));
    }

    // how many entries each day of a month has, by day of the month
    function counts(year: int, month: int): var {
        const n = new Date(year, month + 1, 0).getDate();
        const out = [0];
        for (let d = 1; d <= n; d++) {
            const date = new Date(year, month, d);
            out.push(entries.reduce((c, e) => c + (occurs(e, date) ? 1 : 0), 0) + CalendarSync.on(key(date)).length);
        }
        return out;
    }

    // the first `count` occurrences from `from`, looking `span` days on:
    // [{ entry, date }]
    function ahead(from, count: int, span: int): var {
        const out = [];
        if (entries.length === 0 && CalendarSync.count === 0)
            return out;
        for (let i = 0; i < span && out.length < count; i++) {
            const d = new Date(from.getFullYear(), from.getMonth(), from.getDate() + i);
            for (const e of on(d)) {
                out.push({
                    entry: e,
                    date: d
                });
                if (out.length >= count)
                    break;
            }
        }
        return out;
    }

    function find(id: string): var {
        return entries.find(e => e.id === id) ?? null;
    }

    // what's kept of an entry, or null if it has no title or day
    function clean(f): var {
        const title = String(f?.title ?? "").trim().slice(0, 160);
        const date = String(f?.date ?? "");
        if (!title || !validDay(date))
            return null;
        const time = parseTime(f.time);
        return {
            id: String(f.id || ""),
            title: title,
            date: date,
            time: time ?? "",
            repeat: repeats.some(r => r.key === f.repeat) ? f.repeat : "none",
            remind: cleanLeads(f.remind),
            notes: typeof f.notes === "string" ? f.notes : "",
            files: papers.clean(f.files),
            // reminders count for what starts after this, and after the
            // last one sent (both ms since the epoch)
            after: Number(f.after) || 0,
            fired: Number(f.fired) || 0
        };
    }

    // (each change looks at the file first: an outside change is taken and
    // the change made on it; while calendar.json can't be read it is
    // refused, and `refusal` says why)
    function add(fields): string {
        if (!store.canChange())
            return "";
        const e = clean(fields);
        if (!e || !loaded)
            return "";
        e.id = Date.now().toString(36) + Math.floor(Math.random() * 46656).toString(36);
        e.after = Date.now();
        e.fired = 0;
        entries = entries.concat([e]);
        save();
        check();
        return e.id;
    }

    function update(id: string, fields): bool {
        if (!store.canChange())
            return false;
        const old = find(id);
        const e = clean(Object.assign({}, old ?? {}, fields, {
            id: id
        }));
        if (!old || !e || !loaded)
            return false;
        // moved: its reminders start over; reminded differently, they go on
        // from the last one sent
        const moved = e.date !== old.date || e.time !== old.time || e.repeat !== old.repeat;
        if (moved || e.remind.join() !== old.remind.join())
            e.after = Date.now();
        if (moved)
            e.fired = 0;
        entries = entries.map(x => x.id === id ? e : x);
        save();
        check();
        return true;
    }

    function remove(id: string): void {
        if (!store.canChange() || !loaded)
            return;
        const gone = find(id);
        entries = entries.filter(e => e.id !== id);
        save();
        for (const file of gone?.files ?? [])
            papers.drop(file);
    }

    // ---- the files on an entry -------------------------------------------
    readonly property alias papers: papers
    Enclosures {
        id: papers

        folder: "calendar-files"
        from: "app:calendar"
        take: (id, file) => {
            const e = store.canChange() ? root.find(id) : null;
            return !!e && root.update(id, {
                files: [...e.files, file]
            });
        }
    }
    // picked in the file picker
    function pickFiles(e: var): void {
        const id = e.id;
        FilePicker.ask({
            caller: "calendar-files",
            owner: root,
            mode: "many",
            title: "Attach to: " + e.title,
            accept: "ATTACH"
        }, answer => {
            if (answer.ok)
                papers.putAll(id, answer.paths);
        });
    }
    function removeFile(id: string, file: string): void {
        const e = store.canChange() ? find(id) : null;
        if (e?.files.includes(file) && update(id, {
            files: e.files.filter(f => f !== file)
        }))
            papers.drop(file);
    }

    function save(): void {
        store.save({
            entries: entries
        });
    }

    // when an occurrence on day `d` starts
    function startOf(e, d): date {
        const mins = e.time ? Number(e.time.slice(0, 2)) * 60 + Number(e.time.slice(3, 5)) : allDayAt;
        return new Date(d.getFullYear(), d.getMonth(), d.getDate(), Math.floor(mins / 60), mins % 60);
    }

    function inWords(ms: real): string {
        const m = Math.round(ms / 60000);
        if (m < 60)
            return m + (m === 1 ? " minute" : " minutes");
        const h = Math.round(m / 60);
        if (h < 24)
            return h + (h === 1 ? " hour" : " hours");
        const d = Math.round(h / 24);
        return d + (d === 1 ? " day" : " days");
    }

    // What of an entry's reminders has fallen due by `now` and was not sent:
    // `fired`, when the last of them was due, and `say`, the occurrences to
    // tell of ({day, start}), each once however many of its reminders came
    // due since (the machine was asleep).
    function fallen(e: var, now: real): var {
        const t = new Date(now);
        const say = [];
        let fired = e.fired;
        for (let i = -1; i <= 1; i++) {
            const d = new Date(t.getFullYear(), t.getMonth(), t.getDate() + i);
            if (!occurs(e, d))
                continue;
            const start = startOf(e, d).getTime();
            if (start < e.after)
                continue;
            const dues = e.remind.map(m => start - m * 60000);
            const due = Math.max(...dues.filter(at => at <= now && at > e.fired));
            if (!isFinite(due))
                continue;
            fired = Math.max(fired, due);
            // long gone, or gone before the entry was written with another
            // still to come: marked, and nothing said
            if (now - due <= 12 * 3600000 && !(due < e.after && dues.some(at => at > now)))
                say.push({
                    day: d,
                    start: start
                });
        }
        return {
            fired: fired,
            say: say
        };
    }

    // send what has fallen due
    function check(): void {
        if (!loaded || !Config.calendar.enabled || !Config.calendar.reminders)
            return;
        const now = Date.now();
        let changed = false;
        const next = entries.map(e => {
            const was = fallen(e, now);
            for (const o of was.say)
                announce(e, o.day, o.start, now);
            if (was.fired === e.fired)
                return e;
            changed = true;
            return Object.assign({}, e, {
                fired: was.fired
            });
        });
        if (changed) {
            entries = next;
            save();
        }
    }

    function announce(e, d, start: real, now: real): void {
        const at = e.time ? showTime(e.time) : "All day";
        const dayName = key(d) === todayKey ? "Today" : Qt.formatDate(d, "dddd d MMMM");
        let when;
        if (!e.time)
            when = dayName;
        else if (start - now > 90000)
            when = "In " + inWords(start - now);
        else if (now - start > 90000)
            when = "Was " + inWords(now - start) + " ago";
        else
            when = "Now";
        Logger.info("calendar", `reminder: ${e.title} (${e.date} ${e.time || "all day"})`);
        // with a default action, and waited on: a click on the
        // notification opens the calendar on that day, the entry lit
        waiter.createObject(root, {
            entry: e.id,
            day: key(d),
            command: ["notify-send", "-a", "Calendar", "-i", "appointment-soon", "-A", "default=Open the calendar", "--wait", e.title, (e.time ? at + " · " + (key(d) === todayKey ? "" : dayName + " · ") : "") + when]
        });
    }

    // the entry a reminder was clicked for, lit on the calendar a while
    property string pointed: ""

    function point(id: string, day: string): void {
        pointed = id;
        unpoint.restart();
        show(day);
    }
    Timer {
        id: unpoint

        interval: 8000
        onTriggered: root.pointed = ""
    }
    // one notify-send a reminder: it prints the action taken, if one is,
    // and ends when the notification is closed
    Component {
        id: waiter

        Process {
            id: proc

            property string entry
            property string day

            running: true
            // (done with when its output ends, which is after it has
            // been read: `exited` can come first)
            stdout: StdioCollector {
                onStreamFinished: {
                    if (text.trim() === "default")
                        root.point(proc.entry, proc.day);
                    proc.destroy();
                }
            }
        }
    }

    // twice a minute is close enough for a reminder, and nothing at all
    // when none is set
    Timer {
        interval: 30000
        repeat: true
        triggeredOnStart: true
        running: root.loaded && Config.calendar.enabled && Config.calendar.reminders && root.entries.some(e => e.remind.length > 0)
        onTriggered: root.check()
    }

    // (services/StateFile.qml: one that can't be read is left alone, the
    // calendar isn't loaded then, and changes are refused until it reads)
    StateFile {
        id: store

        name: "calendar.json"
        tag: "calendar"
        indent: 1
        newline: true
        onTaken: (value, outside) => {
            if (!outside && store.broken !== "")
                return;
            const kept = value?.entries;
            root.entries = Array.isArray(kept) ? kept.map(e => root.clean(e)).filter(e => e && e.id) : [];
            root.loaded = true;
        }
    }
}
