// services/CalendarSync.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The calendars the shift calendar subscribes to: read-only ICS feeds,
// from calendar.subscriptions in shell.json:
//
//   "subscriptions": [ { "name": "Work", "url": "https://…/basic.ics",
//                        "colour": "#4fd8c4" } ]
//
// webcal:// is read as https://. A CalDAV calendar comes in through its
// ICS export URL. calendar-sync.py, beside this file, does the work: it
// fetches each feed with curl (an unchanged one is a 304, from the copy
// kept in $XDG_CACHE_HOME/criticality/calendar), reads the events and
// their repeats, and hands back every occurrence from two months back to
// a year and a bit ahead. It runs at start, every calendar.refresh
// minutes, and from the cache at midnight to move the window on; with no
// subscriptions it never runs at all. A "url" can also be an .ics file's
// path (a leading ~ is home), read again at every sync. subscribe() and
// unsubscribe() change the list in shell.json (the calendar's IMPORT).
//
// Agenda merges what is here into its own entries. They come marked
// readOnly, with the feed's name and colour, and never remind.
Singleton {
    id: root

    readonly property var subscriptions: (Config.calendar.subscriptions ?? []).filter(s => s && String(s.url ?? "").trim())
    readonly property bool active: Config.calendar.enabled && subscriptions.length > 0
    // minutes between fetches, 5 at the least
    readonly property int refresh: Math.max(5, Number(Config.calendar.refresh) || 30)

    // occurrences by day: { "2026-12-18": [entry, …] }
    property var byDay: ({})
    property int count: 0
    // the last error per subscription, by index; "" when it fetched
    property var errors: ({})
    property bool busy: false

    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/criticality/calendar"
    readonly property string helper: Quickshell.shellDir + "/services/calendar-sync.py"

    // ---- adding and dropping subscriptions (the calendar's IMPORT) ------
    // shell.json is read, given the one change and written back whole, as
    // the settings window does it: the other keys stay as they were. A
    // machine with a list of its own in `hosts` has it changed there.
    // Returns "" or why not.
    function editSubscriptions(change: var): string {
        cfg.reload();
        let doc;
        try {
            const text = cfg.text();
            doc = text.trim() ? JSON.parse(text) : {};
        } catch (err) {
            return "shell.json isn't JSON: " + err;
        }
        if (doc === null || typeof doc !== "object" || Array.isArray(doc))
            return "shell.json isn't a JSON object";
        // (this machine's own list, if it has one in `hosts`)
        const at = Config.writtenAt(doc, "calendar.subscriptions");
        const was = Config.valueIn(doc, at);
        const list = Array.isArray(was) ? was.slice() : [];
        const why = change(list);
        if (why)
            return why;
        Config.putIn(doc, at, list);
        // (how it stands is kept first, to go back to)
        SettingsSnapshots.before();
        cfg.setText(JSON.stringify(doc, null, 4) + "\n");
        return "";
    }

    // a feed's URL (https, http, webcal) or an .ics file's path
    function subscribe(name: string, from: string, colour: string): string {
        let url = from.trim();
        if (!url)
            return "NEEDS A URL OR A FILE";
        if (url.startsWith("file://"))
            url = url.slice(7);
        if (!/^(https?|webcal):\/\//i.test(url) && !url.startsWith("/") && !url.startsWith("~"))
            return "A URL (HTTPS://, WEBCAL://) OR A PATH (/…, ~/…)";
        return editSubscriptions(list => {
            if (list.some(s => String(s?.url ?? "").trim() === url))
                return "ALREADY SUBSCRIBED";
            list.push({
                name: name.trim() || "Calendar",
                url: url,
                colour: colour
            });
            return "";
        });
    }

    function unsubscribe(url: string): string {
        return editSubscriptions(list => {
            const i = list.findIndex(s => String(s?.url ?? "").trim() === url);
            if (i < 0)
                return "NOT SUBSCRIBED";
            list.splice(i, 1);
            return "";
        });
    }

    FileView {
        id: cfg

        path: Config.path
        blockLoading: true
        printErrors: false
        onSaveFailed: err => {
            Logger.warn("calendar", `couldn't write ${Config.path}: ${FileViewError.toString(err)}`);
            Toasts.show("Subscription not saved", "shell.json can't be written: " + FileViewError.toString(err), "event_busy", "error", -1);
        }
    }

    // a day's subscribed events
    function on(k: string): var {
        return byDay[k] ?? [];
    }

    function dayKey(d): string {
        const p = n => n < 10 ? "0" + n : String(n);
        return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate());
    }

    // fetch again now; `offline` only reads the cache
    function sync(offline: bool): void {
        if (!active) {
            byDay = {};
            count = 0;
            errors = {};
            return;
        }
        if (proc.running) {
            // one already out: go again when it's back
            pending = pending || (offline ? 1 : 2);
            return;
        }
        const t = new Date();
        proc.command = ["setpriv", "--pdeathsig", "TERM", Quickshell.env("CRITICALITY_PYTHON") || "python3", helper, "--subs", JSON.stringify(subscriptions.map(s => ({
                        url: String(s.url).trim()
                    }))), "--cache", cacheDir, "--from", dayKey(new Date(t.getFullYear(), t.getMonth() - 2, 1)), "--to", dayKey(new Date(t.getFullYear() + 1, t.getMonth() + 3, 0))].concat(offline ? ["--offline"] : []);
        busy = true;
        proc.running = true;
    }
    // 0 nothing waiting, 1 a cache read, 2 a fetch
    property int pending: 0

    function take(text: string): void {
        let got;
        try {
            got = JSON.parse(text);
        } catch (err) {
            Logger.warn("calendar", `subscriptions: helper said ${text.slice(0, 200)}`);
            return;
        }
        const days = {};
        let n = 0;
        for (const ev of got.events ?? []) {
            const s = subscriptions[ev.sub];
            if (!s)
                continue;
            const name = String(s.name ?? "") || "Subscribed";
            (days[ev.date] = days[ev.date] ?? []).push({
                id: "sub" + ev.sub + ":" + ev.uid + "@" + ev.date + "T" + ev.time,
                title: ev.title,
                date: ev.date,
                time: ev.time,
                end: ev.end,
                location: ev.location,
                repeat: "none",
                remind: [],
                readOnly: true,
                source: name,
                colour: String(s.colour ?? "")
            });
            n++;
        }
        const errs = {};
        for (const e of got.errors ?? []) {
            errs[e.sub] = e.error;
            Logger.warn("calendar", `subscription ${subscriptions[e.sub]?.name ?? e.sub}: ${e.error}`);
        }
        byDay = days;
        count = n;
        errors = errs;
    }

    // triggers in one tick (config arriving moves subscriptions and
    // active together) make one sync
    property bool syncQueued: false
    function scheduleSync(): void {
        if (syncQueued)
            return;
        syncQueued = true;
        Qt.callLater(() => {
            syncQueued = false;
            sync(false);
        });
    }
    onSubscriptionsChanged: scheduleSync()
    onActiveChanged: scheduleSync()
    Component.onCompleted: scheduleSync()

    // midnight: the window moves on, from what's cached
    readonly property string today: dayKey(Time.now)
    onTodayChanged: sync(true)

    Timer {
        interval: root.refresh * 60000
        repeat: true
        running: root.active
        onTriggered: root.sync(false)
    }

    Process {
        id: proc

        stdout: StdioCollector {
            onStreamFinished: root.take(text)
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim())
                    Logger.warn("calendar", `subscriptions: ${text.trim().slice(0, 300)}`);
            }
        }
        onExited: {
            root.busy = false;
            const again = root.pending;
            root.pending = 0;
            if (again)
                Qt.callLater(() => root.sync(again === 1));
        }
    }
}
