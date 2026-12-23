// services/ShiftLog.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The operator's logbook (modules/shiftlog): notes stamped with the time,
// a page for each day, and the work orders, to-dos hung as tag-out cards.
// They are kept in $XDG_STATE_HOME/criticality/shiftlog.json:
//
//   { "log": { "2026-12-18": [ { "id": "…", "at": "14:30",
//                                "text": "fixed the dongle" } ] },
//     "orders": [ { "id": "…", "title": "Replace the fan",
//                   "description": "the bearing is gone",
//                   "priority": "high", "estimate": "2 h",
//                   "open": true,
//                   "created": 1797600000000, "closed": 0,
//                   "shots": [ "shot-20261221-183000-4242.png" ] } ] }
//
// An order's pictures (screenshots, mostly) are files of their own in
// $XDG_STATE_HOME/criticality/shiftlog-shots, named in its "shots": copies,
// so they stay when what they were taken from goes, and they go with the
// order when it is scrapped. One comes from the darkroom's WORK ORDER key
// (it is then in hand, `offered`, until a card or a new order takes it),
// from the clipboard (the picture key in a card's row of keys) or from a
// file (IPC).
//
// A day's entries are kept in the order of their stamps. A work order is
// open while its tag hangs; clearing the tag closes it and stamps when.
// An order has a title and, if it needs one, a description under it, and
// may say how long it should take to do (its estimate, free text such as
// "2 h" or "half a day"); all of them and its priority can be changed while
// it hangs (the card's EDIT key).
//
// Beside the dated log there is a page of free-form notes, kept as plain
// text in $XDG_STATE_HOME/criticality/shiftlog-notes.txt (any editor can
// change it; the window follows).
//
// Nothing here runs on a clock: the file is read at the start, written when
// something changes here, and read again when something else changes it
// (an editor, a script): a tag cleared in the file is cleared in the window.
//   crit-shell ipc call shiftlog toggle | open | close | today
//   crit-shell ipc call shiftlog add <text>    a note on today's page, now
//   crit-shell ipc call shiftlog wo <text>     a work order: routine, or
//                                              --low | --routine | --priority |
//                                              --urgent as its last word (as
//                                              its first too, after a `--`:
//                                              the command line takes a
//                                              leading one for its own); a
//                                              leading ! is priority, !! urgent;
//                                              what follows --desc (or -d) is
//                                              its description
//   crit-shell ipc call shiftlog orders        the open orders, a line each:
//                                              id, priority, title
//   crit-shell ipc call shiftlog clear <which> clear an open order's tag:
//                                              its id, its title, or words
//                                              only one open title holds
//   crit-shell ipc call shiftlog attach <which> <file>
//                                              a picture file onto an open
//                                              order (named as for clear)
//   crit-shell ipc call shiftlog shots <which> its pictures, a path a line
//   crit-shell ipc call shiftlog search <words> the open orders whose title
//                                              or description holds every
//                                              word, a line each
//   crit-shell ipc call shiftlog priority <which> <level>
//                                              low | routine | priority |
//                                              urgent for an open order
//   crit-shell ipc call shiftlog retitle <which> <title>
//   crit-shell ipc call shiftlog describe <which> <text>
//                                              its description ("" for none)
//   crit-shell ipc call shiftlog estimate <which> <time>
//                                              how long it should take
//                                              ("2 h"; "" for none)
//   crit-shell ipc call shiftlog scrap <which> an open order gone for good
//                                              (one hung by mistake)
//   crit-shell ipc call shiftlog notes         the window, on the notes page
//   crit-shell ipc call shiftlog day <day>     the page for 2026-12-18
Singleton {
    id: root

    property bool windowOpen: false
    // the page the window is on, as "2026-12-18"
    property string page: key(new Date())
    // "log" | "orders": the side the window shows on a narrow screen and
    // where the keyboard starts
    property string side: "log"
    // "log" | "notes": what the left side shows, the dated log or the
    // page of free-form notes
    property string leaf: "log"
    // the order the window is to bring into view and light (the
    // launcher's :wo --search), by id; the window puts it out again
    property string sought: ""
    // the window's pane while it is up (modules/shiftlog/ShiftLogPane)
    property var pane: null

    // { "2026-12-18": [ { id, at, text } ] }
    property var log: ({})
    // [ { id, title, description, priority, estimate, open, created, closed,
    //     shots } ]
    property var orders: []
    property bool loaded: false
    // notes and orders made before the file was read, put in after it is
    property var pending: []

    readonly property var priorities: [
        { key: "low", name: "LOW" },
        { key: "normal", name: "ROUTINE" },
        { key: "high", name: "PRIORITY" },
        { key: "urgent", name: "URGENT" }
    ]
    readonly property int openCount: orders.filter(o => o.open).length

    function pad(n: int): string {
        return n < 10 ? "0" + n : String(n);
    }
    function key(d: date): string {
        return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
    }
    function day(k: string): date {
        const m = /^(\d{4})-(\d\d)-(\d\d)$/.exec(k);
        return m ? new Date(+m[1], +m[2] - 1, +m[3]) : new Date();
    }
    function todayKey(): string {
        return key(new Date());
    }
    function stamp(d: date): string {
        return `${pad(d.getHours())}:${pad(d.getMinutes())}`;
    }
    function newId(): string {
        return Date.now().toString(36) + Math.random().toString(36).slice(2, 7);
    }
    function shift(k: string, days: int): string {
        const d = day(k);
        d.setDate(d.getDate() + days);
        return key(d);
    }

    // a day's entries
    function entries(k: string): var {
        return log[k] ?? [];
    }
    // how many notes each day of a month has: [0, day 1, day 2, …], for the
    // calendar's marks
    function counts(year: int, month: int): var {
        const n = new Date(year, month + 1, 0).getDate();
        const out = [0];
        for (let d = 1; d <= n; d++)
            out.push((log[`${year}-${pad(month + 1)}-${pad(d)}`] ?? []).length);
        return out;
    }

    // ---- the log ---------------------------------------------------------
    // a note on day `k` (today if not given) at `at` (now if not given)
    function add(text: string, k: string, at: string): bool {
        const t = (text ?? "").trim();
        if (t === "")
            return false;
        const now = new Date();
        const e = {
            id: newId(),
            at: /^\d\d:\d\d$/.test(at ?? "") ? at : stamp(now),
            text: t
        };
        const d = k || key(now);
        if (!loaded) {
            pending = [...pending, { kind: "note", day: d, entry: e }];
            return true;
        }
        put(d, [...entries(d), e]);
        return true;
    }
    function edit(k: string, id: string, text: string, at: string): void {
        const t = (text ?? "").trim();
        if (t === "")
            return remove(k, id);
        put(k, entries(k).map(e => e.id !== id ? e : {
            id: e.id,
            at: /^\d\d:\d\d$/.test(at ?? "") ? at : e.at,
            text: t
        }));
    }
    function remove(k: string, id: string): void {
        put(k, entries(k).filter(e => e.id !== id));
    }
    function put(k: string, list: var): void {
        const next = Object.assign({}, log);
        if (list.length === 0)
            delete next[k];
        else
            next[k] = list.slice().sort((a, b) => a.at < b.at ? -1 : a.at > b.at ? 1 : 0);
        log = next;
        save();
    }

    // ---- work orders -----------------------------------------------------
    // What is typed for an order (`:wo`, the IPC call), as its title and
    // priority: "--urgent fix the fan" or "fix the fan --urgent" (--low,
    // --routine, --priority, --urgent; --normal and --high, the keys in the
    // file, too), "!fix the fan" a priority one, "!!fix the fan" urgent.
    // With none of them it is routine. Only a whole first or last word
    // counts, so a title may hold "--low" further in. A --desc (or -d)
    // word puts what follows it in the description: "--urgent fan rattles
    // -d only under load"; the flag may then be the title's last word, or
    // the description's.
    readonly property var priorityFlags: ({
            "--low": "low",
            "--routine": "normal",
            "--normal": "normal",
            "--priority": "high",
            "--high": "high",
            "--urgent": "urgent"
        })
    function parseOrder(text: string): var {
        let t = (text ?? "").trim();
        let d = "";
        const desc = /(?:^|\s)(?:--desc|-d)(?:\s+|$)/i.exec(t);
        if (desc) {
            d = t.slice(desc.index + desc[0].length).trim();
            t = t.slice(0, desc.index).trim();
        }
        let p = "";
        const first = /^(--[a-z]+)(?:\s+|$)/i.exec(t);
        const last = /(?:^|\s+)(--[a-z]+)$/i.exec(t);
        const dlast = /(?:^|\s+)(--[a-z]+)$/i.exec(d);
        if (first && priorityFlags[first[1].toLowerCase()]) {
            p = priorityFlags[first[1].toLowerCase()];
            t = t.slice(first[0].length);
        } else if (last && priorityFlags[last[1].toLowerCase()]) {
            p = priorityFlags[last[1].toLowerCase()];
            t = t.slice(0, t.length - last[0].length);
        } else if (dlast && priorityFlags[dlast[1].toLowerCase()]) {
            p = priorityFlags[dlast[1].toLowerCase()];
            d = d.slice(0, d.length - dlast[0].length).trim();
        }
        const bangs = /^!+/.exec(t);
        if (bangs) {
            if (!p)
                p = bangs[0].length > 1 ? "urgent" : "high";
            t = t.slice(bangs[0].length);
        }
        return {
            title: t.trim(),
            priority: p || "normal",
            description: d
        };
    }
    // `priority` "" reads it from the title, as above, and a --desc there
    // too when no description is given
    function addOrder(title: string, priority: string, description = ""): bool {
        let t = (title ?? "").trim();
        let p = priority;
        if (!p) {
            const parsed = parseOrder(t);
            t = parsed.title;
            p = parsed.priority;
            if (String(description ?? "").trim() === "")
                description = parsed.description;
        }
        if (t === "")
            return false;
        const o = {
            id: newId(),
            title: t,
            description: String(description ?? "").trim(),
            priority: priorities.some(x => x.key === p) ? p : "normal",
            estimate: "",
            open: true,
            created: Date.now(),
            closed: 0,
            shots: []
        };
        if (!loaded) {
            pending = [...pending, { kind: "order", order: o }];
            return true;
        }
        orders = [o, ...orders];
        save();
        return true;
    }
    function changeOrder(id: string, changes: var): void {
        orders = orders.map(o => o.id !== id ? o : Object.assign({}, o, changes));
        save();
    }
    // the longest estimate kept ("2 h", "half a day")
    readonly property int estimateLength: 24

    // What an order's card can have changed: its title (an empty one is
    // not taken), its description, its priority, its estimate. `changes`
    // holds those of the four that change. False when there is no such order or nothing
    // in it was different.
    function amend(id: string, changes: var): bool {
        const o = orders.find(x => x.id === id);
        if (!o)
            return false;
        const next = {};
        if (typeof changes?.title === "string" && changes.title.trim() !== "" && changes.title.trim() !== o.title)
            next.title = changes.title.trim();
        if (typeof changes?.description === "string" && changes.description.trim() !== (o.description ?? ""))
            next.description = changes.description.trim();
        if (priorities.some(x => x.key === changes?.priority) && changes.priority !== o.priority)
            next.priority = changes.priority;
        if (typeof changes?.estimate === "string") {
            const e = changes.estimate.replace(/\s+/g, " ").trim().slice(0, estimateLength);
            if (e !== (o.estimate ?? ""))
                next.estimate = e;
        }
        if (Object.keys(next).length === 0)
            return false;
        changeOrder(id, next);
        return true;
    }
    // a priority as it is said (ROUTINE, --urgent, high), as its key; ""
    // for none of them
    function priorityKey(said: string): string {
        const w = (said ?? "").trim().toLowerCase();
        return priorityFlags[w.startsWith("--") ? w : "--" + w] ?? "";
    }
    // The open orders whose title or description holds every word of
    // `words` (case ignored), as they are sorted on the rack; all of them
    // for no words.
    function search(words: string): var {
        const want = (words ?? "").toLowerCase().split(/\s+/).filter(w => w !== "");
        return sortedOrders().filter(o => {
            if (!o.open)
                return false;
            const hay = (o.title + "\n" + (o.description ?? "")).toLowerCase();
            return want.every(w => hay.includes(w));
        });
    }
    // the window on the orders, with this one in view
    function seek(id: string): void {
        side = "orders";
        sought = id;
        show(todayKey());
    }
    // The open order `which` names (case ignored): by its id, else by its
    // whole title, else by words that only one open title holds. Gives
    // { order, error }: one of the two is empty.
    function findOpen(which: string): var {
        const w = (which ?? "").trim().toLowerCase();
        if (w === "")
            return {
                order: null,
                error: "which work order? give its id or its title"
            };
        const open = orders.filter(o => o.open);
        let hits = open.filter(o => o.id.toLowerCase() === w);
        if (hits.length === 0)
            hits = open.filter(o => o.title.toLowerCase() === w);
        if (hits.length === 0)
            hits = open.filter(o => o.title.toLowerCase().includes(w));
        if (hits.length === 1)
            return {
                order: hits[0],
                error: ""
            };
        return {
            order: null,
            error: hits.length === 0 ? "no open work order matches" : `${hits.length} open work orders match: give more of the title, or the id (shiftlog orders)`
        };
    }
    // hang the tag again, or clear it (closing the order)
    function setOpen(id: string, open: bool): void {
        changeOrder(id, {
            open: open,
            closed: open ? 0 : Date.now()
        });
    }
    function removeOrder(id: string): void {
        const gone = orders.find(o => o.id === id);
        orders = orders.filter(o => o.id !== id);
        save();
        for (const name of gone?.shots ?? [])
            dropFile(name);
    }

    // ---- an order's pictures ---------------------------------------------
    readonly property string shotDir: stateDir + "/shiftlog-shots"
    readonly property string shotScript: Quickshell.shellDir + "/services/shiftlog-shots.sh"
    // a picture in hand, by its name in shotDir: the darkroom's, waiting
    // for the card (or the new order) it goes on
    property string offered: ""
    // why the last picture didn't get onto its order, for the window to say
    property string shotError: ""

    // (names are the script's own: nothing with a path in it gets by)
    function shotName(name: var): bool {
        return typeof name === "string" && /^[A-Za-z0-9][A-Za-z0-9_.-]*$/.test(name);
    }
    function shotPath(name: string): string {
        return shotDir + "/" + name;
    }
    function shotsOf(id: string): var {
        return orders.find(o => o.id === id)?.shots ?? [];
    }
    function dropFile(name: string): void {
        if (shotName(name))
            Quickshell.execDetached(["rm", "-f", "--", shotPath(name)]);
    }
    // a file already in shotDir, onto an order
    function addShot(id: string, name: string): bool {
        const o = orders.find(x => x.id === id);
        if (!o || !shotName(name))
            return false;
        if (!(o.shots ?? []).includes(name))
            changeOrder(id, {
                shots: [...(o.shots ?? []), name]
            });
        return true;
    }
    function removeShot(id: string, name: string): void {
        const o = orders.find(x => x.id === id);
        if (!o || !(o.shots ?? []).includes(name))
            return;
        changeOrder(id, {
            shots: o.shots.filter(n => n !== name)
        });
        dropFile(name);
    }
    // The darkroom hands a picture over (a file it has put in shotDir):
    // the window comes up on the orders with it in hand. One at a time: a
    // second one takes the first one's place.
    function offer(name: string): void {
        if (!shotName(name))
            return;
        if (offered !== "" && offered !== name)
            dropFile(offered);
        offered = name;
        shotError = "";
        side = "orders";
        show(todayKey());
    }
    function takeOffered(id: string): bool {
        if (offered === "" || !addShot(id, offered))
            return false;
        offered = "";
        return true;
    }
    function dropOffered(): void {
        if (offered !== "")
            dropFile(offered);
        offered = "";
    }
    // a new order with the picture in hand on it
    function addOrderWithOffered(title: string, priority: string, description = ""): bool {
        const before = orders.map(o => o.id);
        if (!addOrder(title, priority, description))
            return false;
        const made = orders.find(o => !before.includes(o.id));
        if (made)
            takeOffered(made.id);
        return true;
    }
    // the clipboard's picture, or a picture file, onto an order: copied by
    // the script, one at a time (a second asked meanwhile waits its turn)
    property var shotJobs: []
    function pasteShot(id: string): void {
        shotJobs = [...shotJobs, {
                id: id,
                command: ["sh", shotScript, "clip", shotDir]
            }];
        nextShot();
    }
    function attachFile(id: string, file: string): void {
        shotJobs = [...shotJobs, {
                id: id,
                command: ["sh", shotScript, "copy", file, shotDir]
            }];
        nextShot();
    }
    function nextShot(): void {
        if (copier.running || shotJobs.length === 0)
            return;
        copier.order = shotJobs[0].id;
        copier.command = shotJobs[0].command;
        shotJobs = shotJobs.slice(1);
        copier.running = true;
    }
    Process {
        id: copier

        property string order: ""

        stdout: StdioCollector {
            id: copied
        }
        onExited: {
            const said = copied.text.trim();
            if (said.startsWith("I ") && root.addShot(order, said.slice(2))) {
                root.shotError = "";
                Sounds.play("lever-on");
            } else if (said.startsWith("I ")) {
                // the order went meanwhile
                root.dropFile(said.slice(2));
            } else {
                root.shotError = (said.startsWith("E ") ? said.slice(2) : "no picture") || "no picture";
                errorAway.restart();
                Logger.warn("shiftlog", "no picture attached: " + root.shotError);
            }
            root.nextShot();
        }
    }
    // (said for a while, not for good)
    Timer {
        id: errorAway

        interval: 10000
        onTriggered: root.shotError = ""
    }
    // open first, the most pressing first; then the closed, latest first
    function sortedOrders(): var {
        const rank = p => priorities.findIndex(x => x.key === p);
        return orders.slice().sort((a, b) => a.open !== b.open ? (a.open ? -1 : 1) : a.open ? (rank(b.priority) - rank(a.priority) || b.created - a.created) : b.closed - a.closed);
    }

    // ---- the window ------------------------------------------------------
    function show(k: string): void {
        if (/^\d{4}-\d\d-\d\d$/.test(k ?? ""))
            page = k;
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("shiftlog", false);
    }

    // ---- the file --------------------------------------------------------
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality"

    // What save() wrote in the last few seconds, as { text, at }. The watch
    // on the file reports the shell's own writes as well as anyone else's,
    // and one of them read back late (two notes in a row: the first is read
    // back after the second was written) must not undo what was done since.
    // Only for a few seconds: after that the same text is someone putting
    // the file back as it was, and is taken.
    property var written: []
    readonly property int echoMs: 3000

    function save(): void {
        if (!loaded)
            return;
        const text = JSON.stringify({
            log: log,
            orders: orders
        }, null, 1) + "\n";
        const now = Date.now();
        written = [...written.filter(w => now - w.at < echoMs), {
                text: text,
                at: now
            }];
        store.setText(text);
        // (a file that wasn't there at the start is not watched until
        // it has been read once)
        if (unwatched) {
            unwatched = false;
            reread.restart();
        }
    }
    // no file yet when the shell started
    property bool unwatched: false
    property bool notesUnwatched: false
    function ownWrite(text: string): bool {
        const now = Date.now();
        return written.some(w => w.text === text && now - w.at < echoMs);
    }

    function clean(raw: var): void {
        const out = {};
        if (raw?.log && typeof raw.log === "object")
            for (const k of Object.keys(raw.log)) {
                if (!/^\d{4}-\d\d-\d\d$/.test(k) || !Array.isArray(raw.log[k]))
                    continue;
                const list = raw.log[k].filter(e => e && typeof e.text === "string").map(e => ({
                            id: String(e.id || newId()),
                            at: /^\d\d:\d\d$/.test(e.at) ? e.at : "00:00",
                            text: e.text
                        }));
                if (list.length > 0)
                    out[k] = list;
            }
        log = out;
        orders = Array.isArray(raw?.orders) ? raw.orders.filter(o => o && typeof o.title === "string").map(o => ({
                    id: String(o.id || newId()),
                    title: o.title,
                    description: typeof o.description === "string" ? o.description : "",
                    priority: priorities.some(x => x.key === o.priority) ? o.priority : "normal",
                    estimate: typeof o.estimate === "string" ? o.estimate.slice(0, estimateLength) : "",
                    open: o.open !== false,
                    created: Number(o.created) || 0,
                    closed: Number(o.closed) || 0,
                    shots: Array.isArray(o.shots) ? o.shots.filter(n => shotName(n)) : []
                })) : [];
    }

    function settle(): void {
        loaded = true;
        const waiting = pending;
        pending = [];
        if (waiting.length === 0)
            return;
        const next = Object.assign({}, log);
        for (const w of waiting) {
            if (w.kind === "note")
                next[w.day] = [...(next[w.day] ?? []), w.entry].sort((a, b) => a.at < b.at ? -1 : a.at > b.at ? 1 : 0);
            else
                orders = [w.order, ...orders];
        }
        log = next;
        save();
    }

    FileView {
        id: store

        path: root.stateDir + "/shiftlog.json"
        printErrors: false
        watchChanges: true
        // (a moment for whoever is writing it to finish)
        onFileChanged: reread.restart()
        onLoaded: {
            const now = text();
            if (root.loaded && root.ownWrite(now))
                return;
            try {
                root.clean(JSON.parse(now));
            } catch (err) {
                if (root.loaded) {
                    // someone else's write, caught half done or left
                    // broken: what was read before stands, and the next
                    // change to the file is read again
                    Logger.warn("shiftlog", `${path} was changed to something that can't be read (${err}): keeping what the log holds`);
                    return;
                }
                // the next note saved would write over it: keep a copy
                Logger.warn("shiftlog", `can't read ${path}: ${err}; kept as ${path}.bad`);
                Quickshell.execDetached(["cp", "--", path, path + ".bad"]);
            }
            root.settle();
        }
        onLoadFailed: {
            root.unwatched = true;
            root.settle();
        }
    }
    Timer {
        id: reread

        interval: 200
        onTriggered: store.reload()
    }
    // ---- the notes page ---------------------------------------------------
    // Free-form text, a file of its own. What is typed is written a moment
    // after the typing stops (and at once when the window goes); a change
    // made to the file from outside is taken, as the log's is.
    property string notes: ""
    property bool notesLoaded: false
    property var notesWritten: []

    function setNotes(text: string): void {
        if (text === notes)
            return;
        notes = text;
        if (notesLoaded)
            notesLater.restart();
    }
    function flushNotes(): void {
        if (!notesLater.running)
            return;
        notesLater.stop();
        writeNotes();
    }
    function writeNotes(): void {
        const now = Date.now();
        notesWritten = [...notesWritten.filter(w => now - w.at < echoMs), {
                text: notes,
                at: now
            }];
        noteStore.setText(notes);
        if (notesUnwatched) {
            notesUnwatched = false;
            notesReread.restart();
        }
    }
    Timer {
        id: notesLater

        interval: 600
        onTriggered: root.writeNotes()
    }
    FileView {
        id: noteStore

        path: root.stateDir + "/shiftlog-notes.txt"
        printErrors: false
        watchChanges: true
        onFileChanged: notesReread.restart()
        onLoaded: {
            const now = text();
            const mine = root.notesWritten.some(w => w.text === now && Date.now() - w.at < root.echoMs);
            // (typed before the file was read: the typing stands)
            if (!root.notesLoaded && root.notes !== "") {
                root.notesLoaded = true;
                notesLater.restart();
                return;
            }
            root.notesLoaded = true;
            // (typing not yet written is newer than the file's own echo)
            if (mine || now === root.notes)
                return;
            notesLater.stop();
            root.notes = now;
        }
        onLoadFailed: {
            root.notesUnwatched = true;
            root.notesLoaded = true;
            if (root.notes !== "")
                notesLater.restart();
        }
    }
    Timer {
        id: notesReread

        interval: 200
        onTriggered: noteStore.reload()
    }

    // FileView won't make the folder for its first write
    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", stateDir])

    IpcHandler {
        target: "shiftlog"

        // the shift log window (today's page)
        function toggle(): void {
            if (root.windowOpen)
                Windows.summon("shiftlog", true);
            else
                root.show(root.todayKey());
        }
        function open(): void {
            // (open already, it keeps its page)
            root.show(root.windowOpen ? "" : root.todayKey());
        }
        function close(): void {
            root.windowOpen = false;
        }
        // open it on today's page
        function today(): void {
            root.show(root.todayKey());
        }
        // open it on a day, as YYYY-MM-DD
        function day(day: string): void {
            root.show(day);
        }
        // the same as day: Quickshell takes a bare "show" for its own ipc
        // show, so this one is crit-shell ipc call -- shiftlog show <day>
        function show(day: string): void {
            root.show(day);
        }
        // open it on the free-form notes page
        function notes(): void {
            root.leaf = "notes";
            root.show(root.todayKey());
        }
        // a note on today's page, stamped now
        function add(text: string): string {
            return root.add(text, "", "") ? "logged" : "nothing to log";
        }
        // hang a work order: routine, or with --low, --routine, --priority or
        // --urgent as its last word (or a leading ! for priority, !! for
        // urgent): wo "replace the fan --urgent". What follows --desc or -d is
        // its description: wo "fan rattles -d only under load"
        function wo(text: string): string {
            return root.addOrder(text, "") ? "work order hung" : "no work order: give it a title";
        }
        // the open work orders: id, priority, title
        function orders(): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const open = root.sortedOrders().filter(o => o.open);
            return open.length === 0 ? "no open work orders" : open.map(o => `${o.id}  ${root.priorities.find(p => p.key === o.priority)?.name ?? "ROUTINE"}  ${o.title}`).join("\n");
        }
        // the open orders whose title or description holds every word
        function search(words: string): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const hits = root.search(words);
            return hits.length === 0 ? "no open work order matches" : hits.map(o => `${o.id}  ${root.priorities.find(p => p.key === o.priority)?.name ?? "ROUTINE"}  ${o.title}`).join("\n");
        }
        // clear an open order's tag, named by its id, its title, or words only
        // one title holds
        function clear(which: string): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            root.setOpen(found.order.id, false);
            return "tag cleared: " + found.order.title;
        }
        // give an open order a new title
        function retitle(which: string, title: string): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            if ((title ?? "").trim() === "")
                return "no title given";
            root.amend(found.order.id, {
                title: title
            });
            return "retitled: " + title.trim();
        }
        // an open order's description ("" takes it off)
        function describe(which: string, text: string): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            root.amend(found.order.id, {
                description: text ?? ""
            });
            return ((text ?? "").trim() === "" ? "description taken off: " : "described: ") + found.order.title;
        }
        // how long an open order should take, as free text ("2 h", "half a
        // day"; "" takes it off), shown on its card
        function estimate(which: string, time: string): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            root.amend(found.order.id, {
                estimate: time ?? ""
            });
            const t = (time ?? "").trim();
            return (t === "" ? "estimate taken off: " : "estimate " + t.slice(0, root.estimateLength) + ": ") + found.order.title;
        }
        // an open order's priority: low, routine, priority or urgent
        function priority(which: string, level: string): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            const p = root.priorityKey(level);
            if (!p)
                return "no such priority (low, routine, priority, urgent): " + level;
            root.amend(found.order.id, {
                priority: p
            });
            return `${root.priorities.find(x => x.key === p).name}: ${found.order.title}`;
        }
        // an open order gone for good
        function scrap(which: string): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            root.removeOrder(found.order.id);
            return "scrapped: " + found.order.title;
        }
        // a picture file (png, jpg, webp, gif) onto an open order
        function attach(which: string, file: string): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            if (!/\.(png|jpe?g|webp|gif)$/i.test(file ?? ""))
                return "not a picture (png, jpg, webp, gif): " + file;
            root.attachFile(found.order.id, file);
            return "attaching to: " + found.order.title;
        }
        // an order's pictures, a path to a line
        function shots(which: string): string {
            if (!root.loaded)
                return "the log isn't read yet: try again";
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            const names = found.order.shots ?? [];
            return names.length === 0 ? "no pictures" : names.map(n => root.shotPath(n)).join("\n");
        }
    }
}
