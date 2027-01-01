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
//                   "spent": "40 min", "open": true,
//                   "created": 1797600000000, "closed": 0,
//                   "changed": 1797600000000,
//                   "summary": "",
//                   "shots": [ "shot-20261221-183000-9f3a61c07b2e.png" ],
//                   "files": [ "my7at0k3x/report.pdf" ] } ],
//     "scrapped": [ { "id": "…", "at": 1797700000000 } ] }
//
// An order's "changed" is when it was last changed (an older file's
// orders are given their latest time); "scrapped" keeps the orders gone
// for good, by id and when, so that SYNC carries a scrap to the other
// machines instead of bringing the order back from them.
//
// SYNC (the window's header, and the IPC call) carries the work orders
// between machines, one of two ways. Through a folder that is the same on
// each of them, by Syncthing say (shiftlog.syncFolder): a file there per
// machine, merged by itself whenever one changes (services/ShiftFolder.qml).
// Or, with no such folder, through a file in a git checkout, shiftlog.sync:
// services/shiftlog-sync.sh pulls it (fast-forward only, and only when
// nothing else in the checkout has changed), the orders here and there
// are merged by id (the newer version of each wins whole, its list of
// pictures too: a union would bring back a picture removed on one
// machine; only a time to clear and the files are kept from the older,
// where the newer was written by a build that knows none; a scrap newer
// than the order wins over it), and the set is
// written here and there, that file alone committed and pushed (only
// when every commit not pushed is a sync's own). Files stay on the machine
// they were put on, and pictures too but for the folder's: their names
// travel, a missing one shows as missing.
//
// An order's pictures (screenshots, mostly) are files of their own, named
// in its "shots": copies, so they stay when what they were taken from goes.
// services/ShiftShots.qml says where they are, and carries them through
// the shared folder; a scrapped order's stay, with its words, which go to
// the archive (a file of its own that is read only when asked for:
// services/ShiftArchive). One comes from the darkroom's WORK ORDER key
// (it is then in hand, `offered`, until a card or a new order takes it),
// from the clipboard (the picture key in a card's row of keys) or from a
// file (the card's paper clip, IPC).
//
// Any other file goes on an order too ("files", services/Enclosures.qml):
// a copy in $XDG_STATE_HOME/criticality/shiftlog-files, off to the trash
// when it is taken off or its order is scrapped.
//
// What is changed here by hand can be taken back (Ctrl+Z in the window:
// `steps`, services/ShiftUndo.qml), a scrap too; a picture or a file taken
// off goes only when it can't be any more. What comes in over IPC is not
// among it.
//
// A day's entries are kept in the order of their stamps. A work order is
// open while its tag hangs; clearing the tag closes it and stamps when.
// An order has a title and, if it needs one, a description under it, and
// may say how long it should take to do (its estimate, free text such as
// "2 h" or "half a day"); all of them and its priority can be changed while
// it hangs (the card's EDIT key). A cleared order can carry a summary,
// what was done (written as it is cleared over IPC, or on the card's
// REPORT afterwards): the report shows it with the time the order hung
// for, from hung to cleared, and its time to clear ("spent"): how long the
// work itself took, which nothing here can know, so it is written in, free
// text as the estimate is.
//
// A hanging order can be timed: its card's timer key stamps when the work
// started ("timing", epoch ms, in the order itself, so it outlives the
// shell and crosses to the other machines), and stopping it adds the time
// since, in whole minutes, to the order's time to clear. One runs at a
// time: starting one stops the other, and clearing a tag stops its own.
// Nothing counts meanwhile: the time is worked out from the stamp.
//
// An order can be handed to the assistant (the card's key, `shiftlog
// hand`): a new Claude Code tab in its window with the order written out
// on its line (id, title, priority, estimate, description, its files'
// paths) and its pictures attached, for you to add to and send.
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
//                                              its id (or the id's first
//                                              four characters or more),
//                                              its title, or words only one
//                                              open title holds
//   crit-shell ipc call shiftlog done <which> <summary>
//                                              clear it with a summary of
//                                              what was done
//   crit-shell ipc call shiftlog toTry <which> <text>
//                                              what is left to try by hand
//                                              for an order, cleared ones
//                                              too, onto the checklist
//                                              under the order's title; a
//                                              line of the text an item
//   crit-shell ipc call shiftlog summary <which> <text>
//                                              an order's summary, cleared
//                                              ones too ("" for none)
//   crit-shell ipc call shiftlog spent <which> <time>
//                                              its time to clear: how long
//                                              the work took ("40 min"; ""
//                                              for none), cleared ones too
//   crit-shell ipc call shiftlog timer <which> <what>
//                                              start | stop an open order's
//                                              timer; "" for <what> says
//                                              how it stands, and "" for
//                                              <which> is the one running
//   crit-shell ipc call shiftlog hand <which>  the order to the assistant:
//                                              a new Claude Code tab with
//                                              it written out and its
//                                              pictures attached, not sent
//   crit-shell ipc call shiftlog report <which> its title, times, how long
//                                              it hung, its time to clear
//                                              and summary
//   crit-shell ipc call shiftlog attach <which> <file>
//                                              a file onto an open order
//                                              (named as for clear), a
//                                              picture among its pictures
//   crit-shell ipc call shiftlog shots <which> its pictures, a path a line
//   crit-shell ipc call shiftlog files <which> its other files, the same
//   crit-shell ipc call shiftlog search <words> the open orders whose title
//                                              or description holds every
//                                              word, a line each; a word
//                                              can be an id or its first
//                                              four characters or more,
//                                              which finds a cleared order
//                                              too (CLEARED)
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
//   crit-shell ipc call shiftlog archive       the window, the scrapped orders
//                                              over it as a page to read
//   crit-shell ipc call shiftlog takeIn <file> a file's orders into the
//                                              archive (an older copy of the
//                                              log, another machine's archive)
//   crit-shell ipc call shiftlog notes         the window, on the notes page
//   crit-shell ipc call shiftlog day <day>     the page for 2026-12-18
//   crit-shell ipc call shiftlog sync          merge with shiftlog.sync's file
//   crit-shell ipc call shiftlog synced        how the last sync went
Singleton {
    id: root

    property bool windowOpen: false
    // the page the window is on, as "2026-12-18"
    property string page: key(new Date())
    // "log" | "orders": the side the window shows on a narrow screen and
    // where the keyboard starts
    property string side: "log"
    // "orders" | "log" | "notes": the window's tab, what hangs a new
    // work order, the dated log or the page of free-form notes. The
    // window opens on WORK ORDERS, unless what opens it asks for another
    // (show's `tab`)
    property string leaf: "orders"
    // the order the window is to bring into view and light (the
    // launcher's :wo --search), by id; the window puts it out again
    property string sought: ""
    // the window's pane while it is up (modules/shiftlog/ShiftLogPane)
    property var pane: null

    // { "2026-12-18": [ { id, at, text } ] }
    property var log: ({})
    // [ { id, title, description, priority, estimate, spent, open, created,
    //     closed, changed, summary, shots, files } ]
    property var orders: []
    // the orders scrapped for good: [ { id, at } ], kept so a sync does not
    // bring one back from a machine that still has it
    property var scrapped: []
    property bool loaded: false
    // notes and orders made before the file was read, put in after it is
    property var pending: []

    readonly property var priorities: [
        {
            key: "low",
            name: "LOW"
        },
        {
            key: "normal",
            name: "ROUTINE"
        },
        {
            key: "high",
            name: "PRIORITY"
        },
        {
            key: "urgent",
            name: "URGENT"
        }
    ]
    readonly property int openCount: orders.filter(o => o.open).length

    // the changes made by hand, for Ctrl+Z
    readonly property alias steps: steps
    ShiftUndo {
        id: steps

        book: root
    }
    // the orders carried through a shared folder
    ShiftFolder {
        id: folder

        book: root
    }
    // the files of the orders' pictures
    readonly property alias pictures: pictures
    ShiftShots {
        id: pictures

        book: root
    }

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
    // What the clock has to say of day `k`, in its order: its notes, the
    // orders hung and cleared on it, and the annunciator's trips among
    // `alarms` (Alarms.history), as [ { kind, minute, at, says, id, warn } ],
    // kind being "entry", "hung", "cleared" or "trip"
    function eventsOf(k: string, alarms: var): var {
        const out = entries(k).map(e => ({
                    kind: "entry",
                    minute: Number(e.at.slice(0, 2)) * 60 + Number(e.at.slice(3, 5)),
                    at: e.at,
                    says: e.text,
                    id: e.id,
                    warn: false
                }));
        const mark = (kind, ms, says, id, warn) => {
            const d = new Date(ms);
            if (ms > 0 && key(d) === k)
                out.push({
                    kind: kind,
                    minute: d.getHours() * 60 + d.getMinutes(),
                    at: stamp(d),
                    says: says,
                    id: id,
                    warn: warn
                });
        };
        for (const o of orders) {
            mark("hung", o.created, o.title, o.id, false);
            if (!o.open)
                mark("cleared", o.closed, o.title, o.id, false);
        }
        for (const a of alarms)
            if (a?.ev === "trip")
                mark("trip", a.at, String(a.legend ?? "") + (a.detail ? ": " + a.detail : ""), a.key, a.warn === true);
        return out.sort((a, b) => a.minute - b.minute);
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
        if (t === "" || !changeable())
            return false;
        const now = new Date();
        const e = {
            id: newId(),
            at: /^\d\d:\d\d$/.test(at ?? "") ? at : stamp(now),
            text: t
        };
        const d = k || key(now);
        if (!loaded) {
            pending = [...pending,
                {
                    kind: "note",
                    day: d,
                    entry: e
                }
            ];
            return true;
        }
        const place = entries(d).length;
        put(d, [...entries(d), e]);
        steps.record({
            kind: "note",
            id: e.id,
            day: d,
            was: null,
            now: e,
            place: place
        });
        return true;
    }
    function edit(k: string, id: string, text: string, at: string): void {
        if (!changeable())
            return;
        const t = (text ?? "").trim();
        if (t === "")
            return remove(k, id);
        const place = entries(k).findIndex(e => e.id === id);
        const was = entries(k)[place];
        if (!was)
            return;
        const now = {
            id: id,
            at: /^\d\d:\d\d$/.test(at ?? "") ? at : was.at,
            text: t
        };
        if (now.at === was.at && now.text === was.text)
            return;
        put(k, entries(k).map(e => e.id !== id ? e : now));
        steps.record({
            kind: "note",
            id: id,
            day: k,
            was: was,
            now: now,
            place: place
        });
    }
    function remove(k: string, id: string): void {
        if (!changeable())
            return;
        const place = entries(k).findIndex(e => e.id === id);
        if (place < 0)
            return;
        const was = entries(k)[place];
        put(k, entries(k).filter(e => e.id !== id));
        steps.record({
            kind: "note",
            id: id,
            day: k,
            was: was,
            now: null,
            place: place
        });
    }
    // (the callers look first, changeable(), before they build `list`
    // from the day's entries: an outside change is taken before, never
    // written over)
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
    // too when no description is given; `shots` are pictures already in
    // shotDir
    function addOrder(title: string, priority: string, description = "", shots = []): bool {
        let t = (title ?? "").trim();
        let p = priority;
        if (!p) {
            const parsed = parseOrder(t);
            t = parsed.title;
            p = parsed.priority;
            if (String(description ?? "").trim() === "")
                description = parsed.description;
        }
        if (t === "" || !changeable())
            return false;
        const o = {
            id: newId(),
            title: t,
            description: String(description ?? "").trim(),
            priority: priorities.some(x => x.key === p) ? p : "normal",
            estimate: "",
            spent: "",
            open: true,
            created: Date.now(),
            closed: 0,
            changed: Date.now(),
            summary: "",
            shots: shots.filter(n => shotName(n)),
            files: []
        };
        if (!loaded) {
            pending = [...pending,
                {
                    kind: "order",
                    order: o
                }
            ];
            return true;
        }
        orders = [o, ...orders];
        save();
        steps.record({
            kind: "order",
            id: o.id,
            was: null,
            now: o,
            place: 0
        });
        return true;
    }
    function changeOrder(id: string, changes: var): void {
        if (!changeable())
            return;
        const o = orders.find(x => x.id === id);
        if (!o)
            return;
        // (later than the version it changes even if this machine's clock
        // is behind the one that made it: an edit wins over what it edited)
        orders = orders.map(o => o.id !== id ? o : Object.assign({}, o, changes, {
                changed: Math.max(Date.now(), (o.changed || 0) + 1)
            }));
        save();
        const was = {}, now = {};
        for (const k of Object.keys(changes))
            if (!steps.same(o[k], changes[k])) {
                was[k] = o[k];
                now[k] = changes[k];
            }
        if (Object.keys(now).length > 0)
            steps.record({
                kind: "fields",
                id: id,
                title: o.title,
                was: was,
                now: now
            });
    }
    // the longest estimate kept ("2 h", "half a day"), and time to clear
    readonly property int estimateLength: 24
    // a time as it is kept: one line, no longer than that
    function timeText(said: string): string {
        return String(said ?? "").replace(/\s+/g, " ").trim().slice(0, estimateLength);
    }

    // What an order's card can have changed: its title (an empty one is
    // not taken), its description, its priority, its estimate. `changes`
    // holds those of the four that change. False when there is no such order or nothing
    // in it was different.
    function amend(id: string, changes: var): bool {
        if (!changeable())
            return false;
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
            const e = timeText(changes.estimate);
            if (e !== (o.estimate ?? ""))
                next.estimate = e;
        }
        if (Object.keys(next).length === 0)
            return false;
        changeOrder(id, next);
        return true;
    }
    // The start of a description, for a card that shows no more of it
    // until it is asked to: more than such a card has room for and never
    // much, as a whole document may be kept in one, and what is given to
    // be laid out is laid out whole. The words as given when that is all.
    function start(words: string): string {
        const most = 2000;
        const head = words.split("\n", 24).join("\n");
        if (head.length <= most)
            return head;
        const at = Math.max(head.lastIndexOf("\n", most), head.lastIndexOf(" ", most));
        return head.slice(0, at > 0 ? at : most);
    }
    // a priority as it is said (ROUTINE, --urgent, high), as its key; ""
    // for none of them
    function priorityKey(said: string): string {
        const w = (said ?? "").trim().toLowerCase();
        return priorityFlags[w.startsWith("--") ? w : "--" + w] ?? "";
    }
    // the fewest characters of an id's start that name it: fewer, and a
    // short word ("fan") could be taken for one. (The first four of an
    // id are the same for the orders hung in about half an hour.)
    readonly property int idStart: 4
    // whether the word (lower case) names this order by its id: the whole
    // id, or its first idStart characters or more
    function idHolds(o: var, w: string): bool {
        const id = (o.id ?? "").toLowerCase();
        return w === id || (w.length >= idStart && id.startsWith(w));
    }
    // The orders that hold every word of `words` (case ignored), as they
    // are sorted on the rack; a word holds when the title or description
    // has it, or when it is the order's id or its start (idHolds). A
    // cleared order is in only when `cleared` is true (the log's own
    // search) or when one of the words names it by its id: an id is a
    // precise thing to ask for. All the open ones (and the cleared, with
    // `cleared`) for no words.
    function search(words: string, cleared: bool): var {
        const want = (words ?? "").toLowerCase().split(/\s+/).filter(w => w !== "");
        return sortedOrders().filter(o => {
            const hay = (o.title + "\n" + (o.description ?? "")).toLowerCase();
            if (!want.every(w => hay.includes(w) || idHolds(o, w)))
                return false;
            return o.open || cleared === true || want.some(w => idHolds(o, w));
        });
    }
    // an order's line in what the IPC calls print: id, priority (CLEARED
    // for a cleared one), title
    function orderLine(o: var): string {
        return `${o.id}  ${o.open ? (priorities.find(p => p.key === o.priority)?.name ?? "ROUTINE") : "CLEARED"}  ${o.title}`;
    }
    // the window on the orders, with this one in view
    function seek(id: string): void {
        side = "orders";
        sought = id;
        show(todayKey(), "orders");
    }
    // The open order `which` names (case ignored): by its id, else by its
    // whole title, else by the start of an id (idStart characters or
    // more), else by words that only one open title holds. Gives
    // { order, error }: one of the two is empty.
    function findOpen(which: string): var {
        return findAmong(which, orders.filter(o => o.open), "open ");
    }
    // The same, among every order, cleared ones too (a summary is
    // written on one after it is cleared)
    function findAny(which: string): var {
        return findAmong(which, orders, "");
    }
    function findAmong(which: string, open: var, kind: string): var {
        const w = (which ?? "").trim().toLowerCase();
        if (w === "")
            return {
                order: null,
                error: "which work order? give its id or its title"
            };
        let hits = open.filter(o => o.id.toLowerCase() === w);
        if (hits.length === 0)
            hits = open.filter(o => o.title.toLowerCase() === w);
        if (hits.length === 0)
            hits = open.filter(o => idHolds(o, w));
        if (hits.length > 1)
            return {
                order: null,
                error: `${hits.length} ${kind}work orders match: their ids start the same, give more of the id`
            };
        if (hits.length === 0)
            hits = open.filter(o => o.title.toLowerCase().includes(w));
        if (hits.length === 1)
            return {
                order: hits[0],
                error: ""
            };
        return {
            order: null,
            error: hits.length === 0 ? `no ${kind}work order matches` : `${hits.length} ${kind}work orders match: give more of the title, or the id (shiftlog orders)`
        };
    }
    // hang the tag again, or clear it (closing the order)
    function setOpen(id: string, open: bool): void {
        changeOrder(id, Object.assign({
            open: open,
            closed: open ? 0 : Date.now()
        }, open ? {} : stopped(orders.find(x => x.id === id), Date.now())));
    }
    // clear it, saying what was done (a summary of none keeps the one it
    // had, from an earlier clearing)
    function finish(id: string, summary: string): void {
        const changes = Object.assign({
            open: false,
            closed: Date.now()
        }, stopped(orders.find(x => x.id === id), Date.now()));
        const said = String(summary ?? "").trim();
        if (said !== "")
            changes.summary = said;
        changeOrder(id, changes);
    }
    // What is left to try by hand for an order, put on the checklist
    // (services/Checklist.qml) under the order's title as the group: each
    // line of `text` an item of its own. The ids of the new items.
    function toTry(o: var, text: string): var {
        const made = [];
        for (const line of String(text ?? "").split("\n")) {
            // (a list's mark at its start is not part of the item)
            const id = Checklist.add(line.replace(/^\s*(?:[-*•]|\[ ?\])\s+/, ""), o.title);
            if (id !== "")
                made.push(id);
        }
        return made;
    }
    // what was done, written on the order ("" takes it off); false when
    // there is no such order or it said that already
    function setSummary(id: string, text: string): bool {
        const o = orders.find(x => x.id === id);
        const said = String(text ?? "").trim();
        if (!o || !changeable() || said === (o.summary ?? ""))
            return false;
        changeOrder(id, {
            summary: said
        });
        return true;
    }
    // How long the work took, written on the order ("" takes it off);
    // false as for setSummary
    function setSpent(id: string, time: string): bool {
        const o = orders.find(x => x.id === id);
        const said = timeText(time);
        if (!o || !changeable() || said === (o.spent ?? ""))
            return false;
        changeOrder(id, {
            spent: said
        });
        return true;
    }
    // ---- an order's timer ------------------------------------------------
    // the order being timed (the one started last, should a merge have
    // brought in two), or null
    readonly property var timed: orders.reduce((best, o) => o.timing > 0 && o.open && (!best || o.timing > best.timing) ? o : best, null)
    // A time as it is written ("40 min", "2 h", "1 h 30 min", "1:30", "90")
    // in minutes; -1 for words that are no such time ("half a day").
    function minutesOf(said: string): int {
        const t = String(said ?? "").trim().toLowerCase();
        if (t === "")
            return 0;
        const clock = /^(\d+):([0-5]\d)$/.exec(t);
        if (clock)
            return Number(clock[1]) * 60 + Number(clock[2]);
        if (/^\d+$/.test(t))
            return Number(t);
        const short = /^(\d+)\s*h\s*([0-5]?\d)$/.exec(t);
        if (short)
            return Number(short[1]) * 60 + Number(short[2]);
        let total = 0;
        const rest = t.replace(/(\d+(?:[.,]\d+)?)\s*(hours?|hrs?|h|minutes?|mins?|m)(?![a-z])/g, (all, n, unit) => {
            total += Number(n.replace(",", ".")) * (unit.startsWith("h") ? 60 : 1);
            return "";
        });
        return /^[\s,+]*(and)?[\s,+]*$/.test(rest) ? Math.round(total) : -1;
    }
    // minutes as a time is written here: "40 min", "2 h", "1 h 30 min"
    function timeSaid(min: int): string {
        const h = Math.floor(min / 60), m = min % 60;
        return h > 0 ? h + " h" + (m > 0 ? " " + m + " min" : "") : m + " min";
    }
    // A time to clear with `min` minutes more: summed where it reads as a
    // time; after words that do not ("half a day + 20 min") while they
    // fit the line with it, and else the minutes alone.
    function plusTime(spent: string, min: int): string {
        const had = timeText(spent);
        if (min <= 0)
            return had;
        const was = minutesOf(had);
        if (was >= 0)
            return timeSaid(was + min);
        const both = had + " + " + timeSaid(min);
        return both.length <= estimateLength ? both : timeSaid(min);
    }
    // how long an order's timer has run at `now`, in ms: 0 with none, and
    // never under it (a stamp from a machine whose clock is ahead)
    function timedFor(o: var, now: real): real {
        return o && o.timing > 0 ? Math.max(0, now - o.timing) : 0;
    }
    // that as a counter reads: 4:05, 1:04:05
    function counter(ms: real): string {
        const s = Math.floor(ms / 1000), h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60);
        return (h > 0 ? h + ":" + pad(m) : m) + ":" + pad(s % 60);
    }
    // What stopping an order's timer at `at` changes on it: the timer off,
    // and its whole minutes (half a minute and more is one) on its time to
    // clear. Nothing for an order with none running.
    function stopped(o: var, at: real): var {
        if (!o || !(o.timing > 0))
            return {};
        const min = Math.round(timedFor(o, at) / 60000);
        return min > 0 ? {
            timing: 0,
            spent: plusTime(o.spent ?? "", min)
        } : {
            timing: 0
        };
    }
    // Start an open order's timer, stopping the one that runs; false when
    // there is no such order, it is cleared, or its own runs already.
    function startTimer(id: string): bool {
        const o = orders.find(x => x.id === id);
        if (!o || !o.open || o.timing > 0 || !changeable())
            return false;
        const now = Date.now();
        for (const other of orders.filter(x => x.timing > 0))
            changeOrder(other.id, stopped(other, now));
        changeOrder(id, {
            timing: now
        });
        return true;
    }
    // stop it: its time goes on the order's time to clear; false as above
    function stopTimer(id: string): bool {
        const o = orders.find(x => x.id === id);
        if (!o || !(o.timing > 0) || !changeable())
            return false;
        changeOrder(id, stopped(o, Date.now()));
        return true;
    }
    // What a merge or another hand can leave that the keys here never do:
    // two timers running (one started on each of two machines before they
    // met), or one on a cleared order (cleared by a build from before
    // there were timers). The one started last runs on; each other is
    // stopped as that one started, a cleared one's as it was cleared: the
    // same on every machine, whichever sees it first. No step to take
    // back, as nobody did it.
    readonly property bool timersAwry: loaded && (orders.filter(o => o.timing > 0).length > 1 || orders.some(o => o.timing > 0 && !o.open))
    onTimersAwryChanged: if (timersAwry)
        Qt.callLater(root.settleTimers)
    function settleTimers(): void {
        if (!timersAwry || unwritable() !== "" || !timersAwry)
            return;
        const last = timed;
        orders = orders.map(o => {
            if (!(o.timing > 0) || o === last)
                return o;
            const at = o.open ? last.timing : o.closed || o.timing;
            return Object.assign({}, o, stopped(o, at), {
                changed: Math.max(Date.now(), (o.changed || 0) + 1)
            });
        });
        save();
    }

    // ---- an order handed to the assistant --------------------------------
    // An order as the assistant is given it, to be read with nothing else
    // known: its id (which the IPC calls take), title, priority, estimate
    // and description, where its files are, and a word on its pictures
    // (`shown` of them are attached to the message).
    function orderMessage(o: var, shown: int): string {
        const lines = ["Work order " + o.id + " (from the shift log): " + o.title];
        const facts = ["Priority: " + (priorities.find(p => p.key === o.priority)?.name ?? "ROUTINE").toLowerCase()];
        if ((o.estimate ?? "") !== "")
            facts.push("to complete: " + o.estimate);
        if ((o.spent ?? "") !== "")
            facts.push("so far: " + o.spent);
        if (!o.open)
            facts.push("cleared");
        lines.push(facts.join("; "));
        if ((o.description ?? "").trim() !== "")
            lines.push("", o.description.trim());
        if ((o.summary ?? "").trim() !== "")
            lines.push("", "Summary of what was done: " + o.summary.trim());
        if (o.files?.length > 0)
            lines.push("", "Files:", ...o.files.map(f => papers.path(f)));
        const all = o.shots?.length ?? 0;
        if (all > 0)
            lines.push("", shown === all ? (all === 1 ? "Its picture is attached." : "Its " + all + " pictures are attached.") : shown + " of its " + all + " pictures attached (the others are not on this machine yet).");
        return lines.join("\n") + "\n\n";
    }
    // Hand an order to the assistant (Assistant.takeWork): "" when its
    // window is up with the order on a new tab, else why not.
    function hand(id: string): string {
        const o = orders.find(x => x.id === id);
        if (!o)
            return "no such work order";
        const shown = (o.shots ?? []).map(n => pictures.find(n)).filter(p => p !== "");
        return Assistant.takeWork(orderMessage(o, shown.length), shown, "WO " + o.title) !== "" ? "" : Assistant.notTaken;
    }

    // How long a cleared order hung, from hung to cleared, as a plant's
    // log would put it ("3 D 4 H", "2 H 10 MIN", "40 MIN"); "" for an
    // open one or one with no times.
    function hungFor(o: var): string {
        if (!o || o.open || !(o.created > 0) || !(o.closed >= o.created))
            return "";
        const min = Math.floor((o.closed - o.created) / 60000);
        const d = Math.floor(min / 1440), h = Math.floor(min % 1440 / 60), m = min % 60;
        if (d > 0)
            return d + " D" + (h > 0 ? " " + h + " H" : "");
        if (h > 0)
            return h + " H" + (m > 0 ? " " + m + " MIN" : "");
        return min < 1 ? "UNDER 1 MIN" : m + " MIN";
    }
    // Scrap an order: out of the log, its words and its pictures' names into
    // the archive, its files gone (once Ctrl+Z can't bring it back). False,
    // and nothing done, when the archive can't be read (the words would be
    // lost).
    function removeOrder(id: string): bool {
        if (!changeable())
            return false;
        const place = orders.findIndex(o => o.id === id);
        if (place < 0)
            return true;
        const gone = orders[place];
        const at = Math.max(Date.now(), (gone.changed || 0) + 1);
        if (!ShiftArchive.put([Object.assign({}, gone, {
                gone: at
            })]))
            return false;
        orders = orders.filter(o => o.id !== id);
        scrapped = [...scrapped.filter(g => g.id !== id),
            {
                id: id,
                at: at
            }
        ];
        save();
        steps.record({
            kind: "order",
            id: id,
            was: gone,
            now: null,
            place: place
        });
        dropAll(gone);
        return true;
    }
    // An order hung a moment ago and not wanted after all (CANCEL on the
    // card the pick mode opened): out of the log as a scrapped one is, but
    // with no page in the archive, which is for orders that were meant.
    // Ctrl+Z brings it back all the same.
    function dropOrder(id: string): bool {
        if (!changeable())
            return false;
        const place = orders.findIndex(o => o.id === id);
        if (place < 0)
            return true;
        const gone = orders[place];
        const at = Math.max(Date.now(), (gone.changed || 0) + 1);
        orders = orders.filter(o => o.id !== id);
        scrapped = [...scrapped.filter(g => g.id !== id),
            {
                id: id,
                at: at
            }
        ];
        save();
        steps.record({
            kind: "order",
            id: id,
            was: gone,
            now: null,
            place: place
        });
        dropAll(gone);
        return true;
    }
    // A scrapped order in the log again, as it was (Ctrl+Z): newer than its
    // scrap, so that a sync which has carried that brings the order back on
    // the other machines too. (Its words stay in the archive's file, whose
    // page leaves out what the log has.)
    function bringBack(o: var, place: int): void {
        const gone = scrapped.find(g => g.id === o.id)?.at ?? 0;
        const next = orders.slice();
        next.splice(place, 0, Object.assign({}, o, {
            changed: Math.max(Date.now(), (o.changed || 0) + 1, gone + 1)
        }));
        orders = next;
        scrapped = scrapped.filter(g => g.id !== o.id);
        save();
    }
    // the files put on an order that is gone (its pictures stay: the archive
    // has them)
    function dropAll(o: var): void {
        steps.letGo(steps.filesOn(o));
    }

    // ---- an order's pictures ---------------------------------------------
    // where a new one is put (services/ShiftShots.qml takes it from there)
    readonly property string shotDir: pictures.dir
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
    // one that got onto no order, away at once: it is nowhere but here
    function dropFile(name: string): void {
        if (shotName(name))
            Quickshell.execDetached(["rm", "-f", "--", shotDir + "/" + name]);
    }
    // a file already in shotDir, onto an order
    function addShot(id: string, name: string): bool {
        if (!changeable())
            return false;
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
        if (!changeable())
            return;
        const o = orders.find(x => x.id === id);
        if (!o || !(o.shots ?? []).includes(name))
            return;
        changeOrder(id, {
            shots: o.shots.filter(n => n !== name)
        });
        steps.letGo(["shots/" + name]);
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
        page = todayKey();
        leaf = "orders";
        ShiftArchive.up = false;
        // (over the darkroom: floated if it is tiled)
        Windows.summon("shiftlog", false, true);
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
        if (!addOrder(title, priority, description, [offered]))
            return false;
        offered = "";
        return true;
    }
    // the clipboard's picture, or a picture file, onto an order: copied by
    // the script, one at a time (a second asked meanwhile waits its turn)
    property var shotJobs: []
    function pasteShot(id: string): void {
        shotJobs = [...shotJobs,
            {
                id: id,
                aside: steps.off,
                command: ["sh", shotScript, "clip", shotDir]
            }
        ];
        nextShot();
    }
    function attachFile(id: string, file: string): void {
        shotJobs = [...shotJobs,
            {
                id: id,
                aside: steps.off,
                command: ["sh", shotScript, "copy", file, shotDir]
            }
        ];
        nextShot();
    }
    function nextShot(): void {
        if (copier.running || shotJobs.length === 0)
            return;
        copier.order = shotJobs[0].id;
        copier.aside = shotJobs[0].aside;
        copier.command = shotJobs[0].command;
        shotJobs = shotJobs.slice(1);
        copier.running = true;
    }
    Process {
        id: copier

        property string order: ""
        // (asked for over IPC: no step of Ctrl+Z's)
        property bool aside: false
        function put(name: string): bool {
            return aside ? steps.aside(() => root.addShot(order, name)) : root.addShot(order, name);
        }

        stdout: StdioCollector {
            id: copied
        }
        onExited: {
            const said = copied.text.trim();
            if (said.startsWith("I ") && put(said.slice(2))) {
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

    // ---- its other files ---------------------------------------------------
    // a picture larger than this goes on as any file does, and is not
    // drawn on the card (what services/shiftlog-shots.sh takes)
    readonly property int shotMost: 20000000
    readonly property alias papers: papers
    Enclosures {
        id: papers

        folder: "shiftlog-files"
        from: "app:shiftlog"
        take: (id, file, aside) => {
            const o = root.changeable() ? root.orders.find(x => x.id === id) : null;
            const put = () => root.changeOrder(id, {
                    files: [...(o.files ?? []), file]
                });
            if (o && aside)
                steps.aside(put);
            else if (o)
                put();
            return !!o;
        }
    }
    // A file onto an order, a picture among its pictures: "" as it is
    // copied, else why not
    function attach(id: string, file: string): string {
        const f = papers.whole(file);
        if (!/\.(png|jpe?g|webp|gif)$/i.test(f) || FileFacts.plainSize(f) > shotMost)
            return papers.put(id, f, steps.off);
        const no = papers.fault(f);
        if (!no)
            attachFile(id, f);
        return no;
    }
    // picked in the file picker (which is the order's, not the card's: a
    // card is made again for another as the page scrolls)
    function pickFiles(o: var): void {
        const id = o.id;
        FilePicker.ask({
            caller: "shiftlog",
            owner: root,
            mode: "many",
            title: "Attach to: " + o.title,
            accept: "ATTACH"
        }, answer => {
            for (const f of answer.ok ? answer.paths : []) {
                const no = root.attach(id, f);
                if (no)
                    papers.refuse(no);
            }
        });
    }
    function removeFile(id: string, file: string): void {
        const o = changeable() ? orders.find(x => x.id === id) : null;
        if (!(o?.files ?? []).includes(file))
            return;
        changeOrder(id, {
            files: o.files.filter(f => f !== file)
        });
        steps.letGo(["files/" + file]);
    }

    // open first, the most pressing first; then the closed, latest first
    function sortedOrders(): var {
        const rank = p => priorities.findIndex(x => x.key === p);
        return orders.slice().sort((a, b) => a.open !== b.open ? (a.open ? -1 : 1) : a.open ? (rank(b.priority) - rank(a.priority) || b.created - a.created) : b.closed - a.closed);
    }

    // ---- the overview ----------------------------------------------------
    // what a title is about: its start before the first ":" ("panels" of
    // "panels: the clock drifts"), "" for a title with none
    function about(title: string): string {
        const at = (title ?? "").indexOf(":");
        return at > 0 ? title.slice(0, at).trim() : "";
    }
    // The orders given, in the OVERVIEW's groups [{ name, orders }]: the
    // settings' groups (shiftlog.groups) in their order, or with none set
    // every start the titles have, A to Z; then OTHER, for the titles no
    // group takes. A group with no orders is left out. A name is taken
    // as it may be typed in the settings: "Panels:" is "panels", and one
    // written twice is one group (two of a name would share their fold).
    function groupsOf(list: var): var {
        const named = [...new Set(Config.shiftlog.groups.map(g => String(g).replace(/:\s*$/, "").trim().toLowerCase()).filter(g => g !== ""))];
        const names = named.length > 0 ? named : [...new Set(list.map(o => about(o.title).toLowerCase()).filter(a => a !== ""))].sort();
        // (titles that start "other:" go with the rest, under the one OTHER)
        const out = names.filter(n => n !== "other").map(n => ({
                    name: n.toUpperCase(),
                    orders: list.filter(o => about(o.title).toLowerCase() === n)
                }));
        const taken = new Set(out.map(g => g.name.toLowerCase()));
        out.push({
            name: "OTHER",
            orders: list.filter(o => !taken.has(about(o.title).toLowerCase()))
        });
        return out.filter(g => g.orders.length > 0);
    }
    // the OVERVIEW's groups folded shut, by name: kept while the shell
    // runs, through the window closing
    property var folded: ({})
    function fold(name: string): void {
        const next = Object.assign({}, folded);
        next[name] = !next[name];
        folded = next;
    }

    // ---- the window ------------------------------------------------------
    // The window, on the day `k` if it is one ("2026-12-18"), and on the
    // tab `tab` if one is given ("log" for a day's notes); a window opening
    // anew without one is on WORK ORDERS, one open already stays where it is.
    function show(k: string, tab = ""): void {
        // (asked for a page of its own: the archive's off it)
        if (k || tab)
            ShiftArchive.up = false;
        if (/^\d{4}-\d\d-\d\d$/.test(k ?? ""))
            page = k;
        if (tab !== "")
            leaf = tab;
        else if (!windowOpen)
            leaf = "orders";
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("shiftlog", false);
    }

    // the window with the archive's page over it
    function showArchive(): void {
        show("");
        ShiftArchive.show();
    }

    // back after a restart of the shell (ShellApp.resumes)
    function resume(c: var): void {
        if (/^\d{4}-\d\d-\d\d$/.test(c.page ?? ""))
            page = c.page;
        if (["orders", "log", "notes"].includes(c.leaf))
            leaf = c.leaf;
    }

    // ---- the file --------------------------------------------------------
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality"

    // Before a change to the log or the orders: true when it may be made.
    // The file is looked at first (an outside change is taken, and the
    // change made on it); while it can't be read the change is refused
    // (services/StateFile.qml says so). Nothing is held for later.
    function changeable(): bool {
        return store.canChange();
    }
    // what an IPC call that changes the log says instead, or ""
    function refused(): string {
        return store.canChange() ? "" : store.refusal;
    }
    // the same for a change nobody asked for: no toast says it was refused
    function unwritable(): string {
        return store.canWrite() ? "" : store.refusal;
    }
    // What an IPC call says to words too long to keep, or "". Any program
    // of the user's can call in, what it says is kept in the log for good
    // and laid out whenever the log is on show: megabytes of it would
    // hold the shell each time. (12,000, not more: Quickshell's IPC now and
    // then leaves an argument much over 16,000 characters with no answer,
    // and what is allowed should always get one.)
    readonly property int most: 12000
    function overlong(text: string): string {
        const n = String(text ?? "").length;
        return n > most ? "too long: " + n + " characters, " + most + " at most" : "";
    }
    // what an IPC call that reads the log says before it can, or ""
    function unread(): string {
        return loaded ? "" : store.broken !== "" ? store.refusal : "the log isn't read yet: try again";
    }

    function save(): void {
        if (!loaded)
            return;
        store.save({
            log: log,
            orders: orders,
            scrapped: scrapped
        });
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
        orders = cleanOrders(raw?.orders);
        scrapped = cleanScrapped(raw?.scrapped);
    }
    // a file's orders as they are kept, the keys always in this order (so
    // that the synced file's diffs stay small)
    function cleanOrders(list: var): var {
        return Array.isArray(list) ? list.filter(o => o && typeof o.title === "string").map(o => {
            const created = Number(o.created) || 0, closed = Number(o.closed) || 0;
            return {
                // (one without an id, hand-written: one made of what it
                // says, the same on every read and every machine, so that
                // each sync does not hang it again under a new one)
                id: String(o.id || "h" + Qt.md5(o.title + "\n" + (Number(o.created) || 0)).slice(0, 12)),
                title: o.title,
                description: typeof o.description === "string" ? o.description : "",
                priority: priorities.some(x => x.key === o.priority) ? o.priority : "normal",
                estimate: typeof o.estimate === "string" ? o.estimate.slice(0, estimateLength) : "",
                // (undefined, and so left out when written, in a file from
                // before it was kept: "" says there is none, this that it
                // is not known, and a merge takes it from the other side)
                spent: typeof o.spent === "string" ? timeText(o.spent) : undefined,
                open: o.open !== false,
                created: created,
                closed: closed,
                // (an order from before changes were timed: its latest time)
                changed: Number(o.changed) || Math.max(created, closed),
                summary: typeof o.summary === "string" ? o.summary : "",
                shots: Array.isArray(o.shots) ? o.shots.filter(n => shotName(n)) : [],
                // (undefined in a file from before there were any, as
                // `spent` is)
                files: Array.isArray(o.files) ? papers.clean(o.files) : undefined,
                // when its timer was started, 0 with none running
                // (undefined from a build before there were timers, as
                // `spent` is: such a build clearing or changing an order
                // must not stop a timer it knows nothing of)
                timing: typeof o.timing === "number" && isFinite(o.timing) ? Math.max(0, o.timing) : undefined
            };
        }) : [];
    }
    function cleanScrapped(list: var): var {
        return Array.isArray(list) ? list.filter(g => g && typeof g.id === "string" && g.id !== "").map(g => ({
                    id: g.id,
                    at: Number(g.at) || 0
                })) : [];
    }

    // An order changed in the file from outside, its time left as it was:
    // timed now, where the orders are synced, or the copies elsewhere, as
    // new, could win over it. (One with an older time is an older copy put
    // back, and stays that; one left out of the file is not a scrap.)
    function stampOutside(had: var): void {
        if (syncWith === "")
            return;
        const was = new Map(had.map(o => [o.id, o]));
        let any = false;
        const next = orders.map(o => {
            const old = was.get(o.id);
            if (!old || old.changed !== o.changed || JSON.stringify(old) === JSON.stringify(o))
                return o;
            any = true;
            return Object.assign({}, o, {
                changed: Math.max(Date.now(), o.changed + 1)
            });
        });
        if (!any)
            return;
        orders = next;
        save();
    }
    function settle(): void {
        loaded = true;
        // (what an earlier shell's Ctrl+Z still held)
        steps.sweep();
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

    // (services/StateFile.qml: one that can't be read is left alone, the
    // log isn't loaded then, and changes are refused until it reads)
    StateFile {
        id: store

        name: "shiftlog.json"
        tag: "shiftlog"
        indent: 1
        newline: true
        onTaken: (value, outside) => {
            if (!outside && store.broken !== "")
                return;
            const had = root.orders;
            root.clean(value ?? {});
            if (!root.loaded)
                root.settle();
            else if (outside)
                root.stampOutside(had);
        }
    }
    // ---- carried between machines ----------------------------------------
    // shiftlog.syncFolder and shiftlog.sync with a leading ~ for the home:
    // "" while it is off. With both set the folder is used, and git is left
    // alone
    readonly property string syncFolder: homed(Config.shiftlog.syncFolder).replace(/(.)\/+$/, "$1")
    readonly property string syncFile: homed(Config.shiftlog.sync)
    readonly property string syncWith: syncFolder || syncFile
    function homed(path: var): string {
        const p = String(path ?? "").trim();
        return p === "~" || p.startsWith("~/") ? Quickshell.env("HOME") + p.slice(1) : p;
    }
    readonly property string syncScript: Quickshell.shellDir + "/services/shiftlog-sync.sh"
    // how the last sync went: "" (none yet), "syncing", "synced",
    // "current" (nothing to carry either way), "refused", "failed"; what
    // it said (why not, or what was carried); when it ended
    property string syncState: ""
    property string syncSaid: ""
    property real syncAt: 0
    readonly property bool syncing: syncState === "syncing"
    // (a second round when the push met the other machine's version of
    // the file: theirs is then read in and merged too)
    property int syncRound: 0
    property bool syncMoved: false
    // (a round pushed: the sync pushed, whatever a later round says)
    property bool syncPushed: false
    // how long git may take before it is given up on (and stopped, with
    // whatever it started: the script runs in a process group of its own)
    property int syncPatience: 120000

    // Start a sync: "" when it started, else why not (it is then the result
    // too). The result comes later (syncState, syncSaid).
    function sync(): string {
        if (syncing)
            return "already syncing";
        if (syncFolder !== "")
            return folder.run(true);
        if (syncFile === "")
            return syncEnd("refused", "nothing to sync with: set shiftlog.syncFolder or shiftlog.sync");
        if (!syncFile.startsWith("/"))
            return syncEnd("refused", "shiftlog.sync is not a full path: " + syncFile);
        const no = unread() || refused();
        if (no)
            return syncEnd("refused", no);
        syncRound = 1;
        syncMoved = false;
        syncPushed = false;
        syncBegin();
        syncRead();
        return "";
    }
    function syncBegin(): void {
        syncState = "syncing";
        syncSaid = "";
    }
    function syncRead(): void {
        syncReader.command = syncCommand("read");
        syncReader.running = true;
        syncGuard.restart();
    }
    // (timeout(1) puts the script in a group of its own, and a signal it
    // gets, or its own limit a little after the shell's, goes to the whole
    // group: no git left running on, mid-rebase or holding index.lock)
    function syncCommand(mode: string): var {
        return ["timeout", "-k", "5", String(Math.ceil(syncPatience / 1000) + 5), "sh", syncScript, mode, syncFile];
    }
    function syncEnd(state: string, said: string): string {
        syncGuard.stop();
        // (once, for one that goes by itself and fails the same way again)
        if ((state === "refused" || state === "failed") && said !== syncSaid)
            Logger.warn("shiftlog", "sync: " + said);
        syncState = state;
        syncSaid = said;
        syncAt = Date.now();
        return said;
    }
    // what the last sync came to, as the IPC call says it
    function syncLine(): string {
        const name = {
            "": "NOT SYNCED YET",
            syncing: "SYNCING",
            synced: "SYNCED",
            current: "UP TO DATE",
            refused: "NOT SYNCED",
            failed: "NOT SYNCED"
        }[syncState] ?? syncState.toUpperCase();
        return syncSaid !== "" ? name + ": " + syncSaid : name;
    }

    // The newer version of each order of two sets ({ orders, scrapped },
    // as kept), and every scrap: a scrap as new as an order or newer takes
    // it away. Two versions of one time go by their text, so that every
    // machine picks the same one. A build from before orders had a time to
    // clear, or files, leaves `spent` or `files` out of all it writes:
    // where the version that wins has none at all, the other's stays.
    function mergeOrders(a: var, b: var): var {
        const gone = {};
        for (const g of [...a.scrapped, ...b.scrapped])
            gone[g.id] = Math.max(gone[g.id] ?? 0, g.at);
        const best = {};
        for (const o of [...a.orders, ...b.orders]) {
            const was = best[o.id];
            const wins = !was || o.changed > was.changed || o.changed === was.changed && JSON.stringify(o) > JSON.stringify(was);
            const newer = wins ? o : was, other = wins ? was : o;
            best[o.id] = Object.assign({}, newer);
            for (const k of ["spent", "files", "timing"])
                best[o.id][k] = newer[k] ?? other?.[k];
        }
        return {
            orders: sortForFile(Object.values(best).filter(o => !(gone[o.id] >= o.changed))),
            scrapped: Object.keys(gone).sort().map(id => ({
                        id: id,
                        at: gone[id]
                    }))
        };
    }
    // (the newest first, as they are hung: a file that does not shuffle)
    function sortForFile(list: var): var {
        return list.slice().sort((x, y) => y.created - x.created || (x.id < y.id ? -1 : x.id > y.id ? 1 : 0));
    }
    function sameSet(a: var, b: var): bool {
        return JSON.stringify(sortForFile(a.orders)) === JSON.stringify(sortForFile(b.orders)) && JSON.stringify(a.scrapped.slice().sort((x, y) => x.id < y.id ? -1 : 1)) === JSON.stringify(b.scrapped.slice().sort((x, y) => x.id < y.id ? -1 : 1));
    }

    // a file's text as a set to merge ({ orders, scrapped }), null when it is
    // not a shift log
    function setOf(text: string): var {
        let v = null;
        try {
            v = JSON.parse(text);
        } catch (e) {}
        return v && typeof v === "object" && !Array.isArray(v) ? {
            orders: cleanOrders(v.orders),
            scrapped: cleanScrapped(v.scrapped)
        } : null;
    }
    // Sets from elsewhere merged into the orders here: `why` they can't be
    // ("" when they were), and whether anything here changed (`moved`).
    function takeSets(sets: var): var {
        // (looked at now: an outside change to the file here is taken first)
        if (!changeable())
            return {
                why: store.refusal || "the log can't be changed now",
                moved: false
            };
        const here = {
            orders: orders,
            scrapped: scrapped
        };
        let merged = here;
        for (const set of sets)
            merged = mergeOrders(merged, set);
        if (sameSet(merged, here))
            return {
                why: "",
                moved: false
            };
        const kept = new Set(merged.orders.map(o => o.id));
        const dropped = orders.filter(o => !kept.has(o.id));
        // (scrapped on another machine: into this one's archive too)
        const goneAt = new Map(merged.scrapped.map(g => [g.id, g.at]));
        if (!ShiftArchive.put(dropped.map(o => Object.assign({}, o, {
                gone: goneAt.get(o.id) ?? 0
            }))))
            return {
                why: ShiftArchive.refusal,
                moved: false
            };
        orders = merged.orders;
        scrapped = merged.scrapped;
        save();
        // (a scrap carried here takes the order's files with it, once it
        // can't be taken back any more)
        for (const o of dropped)
            steps.keep(steps.filesOn(o));
        return {
            why: "",
            moved: true
        };
    }

    // What the script read: the file (and the upstream's version, when it
    // has another) merged with the orders here, the set written here, and
    // handed back to be written there and pushed.
    function syncTake(text: string): void {
        // (given up on meanwhile)
        if (!syncing)
            return;
        const head = text.split("\n", 1)[0];
        if (head.startsWith("E "))
            return void syncEnd("refused", head.slice(2));
        if (!head.startsWith("P "))
            return void syncEnd("failed", "the sync script said nothing it should: " + (head || "no answer"));
        const how = head.slice(2);
        const fileAt = text.indexOf("\n--- file\n");
        const upAt = text.indexOf("\n--- upstream\n");
        const parse = t => {
            try {
                const v = JSON.parse(t);
                return v && typeof v === "object" && !Array.isArray(v) ? v : null;
            } catch (e) {
                return null;
            }
        };
        let there = {};
        if (fileAt >= 0) {
            const raw = text.slice(fileAt + 10);
            there = raw.trim() === "" ? {} : parse(raw);
            if (!there)
                return void syncEnd("refused", syncFile + " is not a shift log (not JSON): left as it is");
        } else if (text.indexOf("\n--- none") < 0) {
            return void syncEnd("failed", "the sync script's answer was cut short");
        }
        const sets = [
            {
                orders: cleanOrders(there.orders),
                scrapped: cleanScrapped(there.scrapped)
            }
        ];
        if (upAt >= 0) {
            const up = parse(text.slice(upAt + 14, fileAt >= 0 ? fileAt : text.indexOf("\n--- none")));
            if (up)
                sets.push({
                    orders: cleanOrders(up.orders),
                    scrapped: cleanScrapped(up.scrapped)
                });
        }
        const took = takeSets(sets);
        if (took.why !== "")
            return void syncEnd("refused", took.why);
        if (took.moved)
            syncMoved = true;
        // the file there keeps what else it holds (a log copied in by hand)
        const out = {};
        for (const k of Object.keys(there))
            if (k !== "orders" && k !== "scrapped")
                out[k] = there[k];
        out.orders = sortForFile(orders);
        out.scrapped = scrapped.slice().sort((x, y) => x.id < y.id ? -1 : 1);
        syncWriter.text = JSON.stringify(out, null, 1) + "\n";
        syncWriter.pulled = how;
        syncWriter.command = syncCommand("write");
        syncWriter.stdinEnabled = true;
        syncWriter.running = true;
        syncGuard.restart();
    }
    function syncDone(text: string, pulled: string): void {
        if (!syncing)
            return;
        const line = text.split("\n", 1)[0];
        const why = {
            dirty: "the checkout has other changes, so it was not pulled",
            detached: "the checkout is on no branch, so it was not pulled",
            "no-upstream": "the branch has no upstream"
        }[pulled] ?? (pulled.startsWith("offline") ? "the remote could not be reached" + (pulled.length > 8 ? " (" + pulled.slice(8) + ")" : "") : "");
        if (line.startsWith("E "))
            return void syncEnd("failed", line.slice(2) + (why !== "" ? "; " + why : ""));
        if (line !== "S pushed" && line !== "S nothing" && line !== "S again")
            return void syncEnd("failed", "the sync script said nothing it should: " + (line || "no answer"));
        if (line !== "S nothing")
            syncPushed = true;
        const at = text.indexOf("\n--- file\n");
        if (line === "S again" && syncRound < 2 && at >= 0 && syncAdds(text.slice(at + 10))) {
            // (pushed, but the other machine's version had moved on: it
            // is merged in, and written and pushed again)
            syncRound = 2;
            return syncTake("P " + pulled + text.slice(at));
        }
        const carried = syncPushed || syncMoved || pulled === "pulled";
        syncEnd(carried ? "synced" : "current", [syncPushed ? "pushed" : "", why].filter(w => w !== "").join("; "));
    }
    // whether the upstream's version (the text of a file) has anything the
    // orders here lack: a version that is only older (the remote moved
    // another file) needs no second round
    function syncAdds(raw: string): bool {
        let v = null;
        try {
            v = JSON.parse(raw);
        } catch (e) {
            // (not JSON: the second round says so)
            return true;
        }
        if (!v || typeof v !== "object" || Array.isArray(v))
            return true;
        const here = {
            orders: orders,
            scrapped: scrapped
        };
        return !sameSet(mergeOrders(here, {
            orders: cleanOrders(v.orders),
            scrapped: cleanScrapped(v.scrapped)
        }), here);
    }
    Process {
        id: syncReader

        environment: ({
                GIT_TERMINAL_PROMPT: "0"
            })
        stdout: StdioCollector {
            onStreamFinished: root.syncTake(text)
        }
    }
    Process {
        id: syncWriter

        property string text: ""
        property string pulled: ""

        environment: ({
                GIT_TERMINAL_PROMPT: "0"
            })
        stdinEnabled: true
        onStarted: {
            write(text);
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: root.syncDone(text, syncWriter.pulled)
        }
    }
    // (git waiting on something no one will answer: given up)
    Timer {
        id: syncGuard

        interval: root.syncPatience
        onTriggered: {
            root.syncEnd("failed", "git took over " + (root.syncPatience === 120000 ? "two minutes" : Math.round(root.syncPatience / 1000) + " s") + ": is it asking for something?");
            // (to timeout(1), which hands it on to the script's group)
            for (const p of [syncReader, syncWriter])
                if (p.running)
                    p.signal(15);
        }
    }

    // ---- the notes page ---------------------------------------------------
    // Free-form text, a file of its own. What is typed is written a moment
    // after the typing stops (and at once when the window goes); a change
    // made to the file from outside is taken, as the log's is.
    property string notes: ""
    property bool notesLoaded: false
    // shiftlog-notes.txt can't be read: the page takes no typing
    readonly property bool notesRefused: noteStore.broken !== ""

    // (refused while the file can't be read: the page is put back as it
    // was). The page's whole text comes, made on the notes before the
    // look: when the look takes an outside edit, this keystroke is
    // dropped, not written over it (the page shows the file's text).
    function setNotes(text: string): void {
        if (text === notes)
            return;
        const before = notes, waiting = noteStore.pending;
        if (!noteStore.canChange()) {
            Qt.callLater(() => root.notesChanged());
            return;
        }
        if (notes !== before) {
            // (with a save waiting, services/StateFile.qml has said so)
            if (waiting)
                return;
            Logger.warn("shiftlog", "shiftlog-notes.txt was changed elsewhere before what was typed here was written: the file's version is taken, and the typing dropped");
            Qt.callLater(() => Toasts.show("shiftlog-notes.txt changed elsewhere", "What was just typed was not written: the file's version is kept. Type it again.", "error", "warn", -1, "app:shiftlog"));
            return;
        }
        notes = text;
        if (notesLoaded)
            noteStore.save(notes);
    }
    function flushNotes(): void {
        noteStore.flush();
    }
    // The page as it was when the typing began (null: nobody types): the
    // typing from there to its end is one step of Ctrl+Z's, which the page
    // itself has key by key meanwhile.
    property var notesWas: null
    function typeNotes(on: bool): void {
        const was = notesWas;
        notesWas = on ? notes : null;
        if (!on && was !== null)
            padStep(was);
    }
    // a box of the page's ticked: a step of its own
    function tickNotes(text: string): void {
        const was = notes;
        setNotes(text);
        padStep(was);
    }
    function padStep(was: string): void {
        if (was !== notes)
            steps.record({
                kind: "pad",
                was: was,
                now: notes
            });
    }
    StateFile {
        id: noteStore

        name: "shiftlog-notes.txt"
        tag: "shiftlog"
        json: false
        delay: 600
        onTaken: (value, outside) => {
            // (typed before the file was read: the typing stands)
            if (!outside && root.notes !== "")
                noteStore.save(root.notes);
            else
                root.notes = value ?? "";
            // (Ctrl+Z takes back typing, not what another program wrote)
            if (root.notesWas !== null)
                root.notesWas = root.notes;
            root.notesLoaded = true;
        }
    }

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
        // open it on today's page of the log
        function today(): void {
            root.show(root.todayKey(), "log");
        }
        // open it on a day of the log, as YYYY-MM-DD
        function day(day: string): void {
            root.show(day, "log");
        }
        // the same as day: Quickshell takes a bare "show" for its own ipc
        // show, so this one is crit-shell ipc call -- shiftlog show <day>
        function show(day: string): void {
            root.show(day, "log");
        }
        // open it on the free-form notes page
        function notes(): void {
            root.show(root.todayKey(), "notes");
        }
        // a note on today's page, stamped now (12,000 characters at most,
        // as for every text these calls take)
        function add(text: string): string {
            const no = root.refused() || root.overlong(text);
            if (no)
                return no;
            return steps.aside(() => root.add(text, "", "")) ? "logged" : "nothing to log";
        }
        // hang a work order: routine, or with --low, --routine, --priority or
        // --urgent as its last word (or a leading ! for priority, !! for
        // urgent): wo "replace the fan --urgent". What follows --desc or -d is
        // its description: wo "fan rattles -d only under load"
        function wo(text: string): string {
            const no = root.refused() || root.overlong(text);
            if (no)
                return no;
            return steps.aside(() => root.addOrder(text, "")) ? "work order hung" : "no work order: give it a title";
        }
        // the open work orders: id, priority, title
        function orders(): string {
            if (root.unread())
                return root.unread();
            const open = root.sortedOrders().filter(o => o.open);
            return open.length === 0 ? "no open work orders" : open.map(o => root.orderLine(o)).join("\n");
        }
        // the open orders that hold every word in the title or description,
        // or as their id or its first four characters or more; a cleared
        // one too (CLEARED) when a word is its id or the id's start
        function search(words: string): string {
            if (root.unread())
                return root.unread();
            const hits = root.search(words, false);
            return hits.length === 0 ? "no open work order matches" : hits.map(o => root.orderLine(o)).join("\n");
        }
        // clear an open order's tag, named by its id (or the id's first four
        // characters or more), its title, or words only one title holds
        function clear(which: string): string {
            const no = root.unread() || root.refused();
            if (no)
                return no;
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            steps.aside(() => root.setOpen(found.order.id, false));
            return "tag cleared: " + found.order.title;
        }
        // clear an open order's tag (named as for clear) with a summary of
        // what was done, shown on its cleared card's report
        function done(which: string, summary: string): string {
            const no = root.unread() || root.refused() || root.overlong(summary);
            if (no)
                return no;
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            steps.aside(() => root.finish(found.order.id, summary));
            return "tag cleared: " + found.order.title;
        }
        // what is left to try by hand for an order, onto the checklist
        // under the order's title, each line of `text` an item of its
        // own; prints the new items' ids. For a cleared order too (named
        // as for summary), so it follows `done`: done 4f2a "what was
        // built", then toTry 4f2a "the menu opens under the bar"
        function toTry(which: string, text: string): string {
            const no = root.unread() || root.overlong(text);
            if (no)
                return no;
            const found = root.findAny(which);
            if (!found.order)
                return found.error;
            if (String(text ?? "").trim() === "")
                return "nothing to try: give it a text";
            const made = root.toTry(found.order, text);
            if (made.length === 0)
                return Checklist.refusal !== "" ? Checklist.refusal : "nothing put on the checklist";
            return made.join(" ") + "  on the checklist under: " + Checklist.byId[made[0]].group;
        }
        // an order's summary of what was done, a cleared one's too (named
        // by its id or the id's start, its title or words only one title
        // holds); "" takes it off
        function summary(which: string, text: string): string {
            const no = root.unread() || root.refused() || root.overlong(text);
            if (no)
                return no;
            const found = root.findAny(which);
            if (!found.order)
                return found.error;
            steps.aside(() => root.setSummary(found.order.id, text));
            return ((text ?? "").trim() === "" ? "summary taken off: " : "summary written: ") + found.order.title;
        }
        // an order's time to clear, how long the work itself took, as free
        // text ("40 min", "2 h"; "" takes it off), shown on its cleared
        // card's report; named as for summary
        function spent(which: string, time: string): string {
            const no = root.unread() || root.refused();
            if (no)
                return no;
            const found = root.findAny(which);
            if (!found.order)
                return found.error;
            steps.aside(() => root.setSpent(found.order.id, time));
            const t = root.timeText(time);
            return (t === "" ? "time to clear taken off: " : "time to clear " + t + ": ") + found.order.title;
        }
        // An open order's timer: `what` is start (the one that runs is
        // stopped) or stop, which adds its whole minutes to the order's
        // time to clear; "" says how it stands. The order is named as
        // for clear; "" for `which` is the one being timed.
        function timer(which: string, what: string): string {
            const no = root.unread() || (what !== "" ? root.refused() : "");
            if (no)
                return no;
            if (!["", "start", "stop"].includes(what))
                return "no such thing to do: " + what + " (start, stop, or \"\" for how it stands)";
            const now = Date.now();
            const runs = o => "timing " + root.counter(root.timedFor(o, now)) + ": " + o.title;
            let o = root.timed;
            if (String(which ?? "").trim() !== "") {
                const found = root.findOpen(which);
                if (!found.order)
                    return found.error;
                o = found.order;
            } else if (!o || what === "start") {
                return what === "start" ? "which work order? give its id or its title" : "no timer runs";
            }
            if (what === "")
                return o.timing > 0 ? runs(o) : "no timer on: " + o.title;
            if (what === "start") {
                if (o.timing > 0)
                    return runs(o);
                const other = root.timed;
                steps.aside(() => root.startTimer(o.id));
                return "timer started: " + o.title + (other ? "\ntimer stopped: " + other.title + ", time to clear " + (root.orders.find(x => x.id === other.id)?.spent || "-") : "");
            }
            if (!(o.timing > 0))
                return "no timer on: " + o.title;
            steps.aside(() => root.stopTimer(o.id));
            return "timer stopped: " + o.title + ", time to clear " + (root.orders.find(x => x.id === o.id)?.spent || "-");
        }
        // hand an order (named as for summary) to the assistant: its
        // window comes up on a new Claude Code tab with the order written
        // out on its line and its pictures attached; nothing is sent
        // until you press Enter there
        function hand(which: string): string {
            if (root.unread())
                return root.unread();
            const found = root.findAny(which);
            if (!found.order)
                return found.error;
            const no = root.hand(found.order.id);
            return no !== "" ? "not handed over: " + no : "handed to the assistant, not sent: " + found.order.title;
        }
        // an order's report: its line, when it was hung and cleared, how
        // long it hung for, its time to clear, how long its timer has
        // run, its files' names and its summary (a cleared one is named
        // as for summary)
        function report(which: string): string {
            if (root.unread())
                return root.unread();
            const found = root.findAny(which);
            if (!found.order)
                return found.error;
            const o = found.order;
            const at = ms => ms > 0 ? Qt.formatDateTime(new Date(ms), "yyyy-MM-dd hh:mm") : "-";
            const lines = [root.orderLine(o), "hung    " + at(o.created)];
            if (!o.open)
                lines.push("cleared " + at(o.closed), "hung for " + (root.hungFor(o).toLowerCase() || "-"));
            if (!o.open || o.spent)
                lines.push("time to clear " + (o.spent || "-"));
            if (o.timing > 0)
                lines.push("timing  " + root.counter(root.timedFor(o, Date.now())));
            if (o.files?.length > 0)
                lines.push("files   " + o.files.map(f => papers.name(f)).join(", "));
            lines.push("", o.summary || "no summary");
            return lines.join("\n");
        }
        // give an open order a new title
        function retitle(which: string, title: string): string {
            const no = root.unread() || root.refused();
            if (no)
                return no;
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            if ((title ?? "").trim() === "")
                return "no title given";
            steps.aside(() => root.amend(found.order.id, {
                    title: title
                }));
            return "retitled: " + title.trim();
        }
        // an open order's description ("" takes it off)
        function describe(which: string, text: string): string {
            const no = root.unread() || root.refused();
            if (no)
                return no;
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            steps.aside(() => root.amend(found.order.id, {
                    description: text ?? ""
                }));
            return ((text ?? "").trim() === "" ? "description taken off: " : "described: ") + found.order.title;
        }
        // how long an open order should take, as free text ("2 h", "half a
        // day"; "" takes it off), shown on its card
        function estimate(which: string, time: string): string {
            const no = root.unread() || root.refused();
            if (no)
                return no;
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            steps.aside(() => root.amend(found.order.id, {
                    estimate: time ?? ""
                }));
            const t = (time ?? "").trim();
            return (t === "" ? "estimate taken off: " : "estimate " + t.slice(0, root.estimateLength) + ": ") + found.order.title;
        }
        // an open order's priority: low, routine, priority or urgent
        function priority(which: string, level: string): string {
            const no = root.unread() || root.refused();
            if (no)
                return no;
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            const p = root.priorityKey(level);
            if (!p)
                return "no such priority (low, routine, priority, urgent): " + level;
            steps.aside(() => root.amend(found.order.id, {
                    priority: p
                }));
            return `${root.priorities.find(x => x.key === p).name}: ${found.order.title}`;
        }
        // an open order out of the log for good: its words go to the archive
        function scrap(which: string): string {
            const no = root.unread() || root.refused();
            if (no)
                return no;
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            return steps.aside(() => root.removeOrder(found.order.id)) ? "scrapped: " + found.order.title : ShiftArchive.refusal;
        }
        // the window with the archive over it: every scrapped order's words
        // as a page to read, newest first, by day
        function archive(): void {
            root.showArchive();
        }
        // the orders of a file into the archive, but for those still in the
        // log: an older copy of shiftlog.json, or another machine's
        // shiftlog-archive.json (a full path; the file is only read)
        function takeIn(file: string): string {
            return root.unread() || ShiftArchive.takeIn(file);
        }
        // a file onto an open order, by its full path: a copy, 100 MB at
        // most; a picture (png, jpg, webp, gif) goes among its pictures
        function attach(which: string, file: string): string {
            const no = root.unread() || root.refused();
            if (no)
                return no;
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            return steps.aside(() => root.attach(found.order.id, file)) || "attaching to: " + found.order.title;
        }
        // merge the work orders with the other machines' files in the
        // folder shiftlog.syncFolder names (done by itself too, whenever
        // one changes); without one, with the file shiftlog.sync names, in a
        // git checkout (pulled when nothing else there has changed), and
        // commit and push that file alone; the result comes after, from
        // shiftlog synced
        function sync(): string {
            return root.sync() || "syncing with " + root.syncWith;
        }
        // how the last sync went: SYNCED, UP TO DATE, SYNCING, or NOT
        // SYNCED and why not
        function synced(): string {
            return root.syncLine();
        }
        // an order's pictures, a path to a line; one put on it at another
        // machine and not here yet is said to be so
        function shots(which: string): string {
            if (root.unread())
                return root.unread();
            const found = root.findOpen(which);
            if (!found.order)
                return found.error;
            const names = found.order.shots ?? [];
            return names.length === 0 ? "no pictures" : names.map(n => pictures.find(n) || "not here yet: " + n).join("\n");
        }
        // an order's other files, a path to a line (a cleared one is named
        // as for summary)
        function files(which: string): string {
            if (root.unread())
                return root.unread();
            const found = root.findAny(which);
            if (!found.order)
                return found.error;
            const files = found.order.files ?? [];
            return files.length === 0 ? "no files" : files.map(f => papers.path(f)).join("\n");
        }
    }
}
