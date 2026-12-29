// services/ShiftUndo.qml
import QtQuick
import Quickshell

// What Ctrl+Z takes back in the shift log, and Ctrl+Shift+Z makes again
// (services/ShiftLog.qml has one, `steps`): each change made by hand, a
// step each, the last `most` of them, while the shell runs.
//
// A step says what it changed as it was and as it came to be:
//   { kind: "order", id, was, now, place }   an order hung (was null) or
//                                            scrapped (now null), whole
//   { kind: "fields", id, was, now }         what of an order was changed,
//                                            those fields alone
//   { kind: "note", id, day, was, now, place }   an entry of the log
//   { kind: "pad", was, now }                the notes page
// It is taken back only where the log still says what the step left there:
// something changed since (a script, another machine's sync) stays as it
// is, and the step is dropped with words to say so.
//
// What a script does over IPC, and what a sync brings, is no step: Ctrl+Z
// never takes back what the hand at the keyboard did not do (`aside`).
//
// A picture or a file taken off an order, or a file gone with a scrapped
// one, stays where it is while a step could bring it back, and is let go of
// when none can: a file goes to the trash, a picture has a while yet
// (services/ShiftShots.qml). Those are `loose`, kept by name in
// $XDG_STATE_HOME/criticality/shiftlog-loose.json, so that a shell that
// ended meanwhile (its steps went with it) sees to them at its next start.
Scope {
    id: root

    // the shift log
    required property var book

    readonly property int most: 50
    // oldest first: the last of each is the next to be taken back, or made
    // again
    property var done: []
    property var undone: []
    readonly property bool canUndo: done.length > 0
    readonly property bool canRedo: undone.length > 0
    // when the change next to be taken back was made, ms
    readonly property real last: done[done.length - 1]?.at ?? 0

    // changes made while it is on are no steps
    property bool off: false
    function aside(change: var): var {
        const was = off;
        off = true;
        try {
            return change();
        } finally {
            off = was;
        }
    }
    function record(step: var): void {
        if (off)
            return;
        step.at = Date.now();
        done = [...done, step].slice(-most);
        undone = [];
        sweep();
    }

    // Take back the last change (`back`), or make the last one taken back
    // again: null when there is none or the log can't be changed now, else
    // the step with what it did in words (`what`), and why it could not be
    // done, or "" (`why`).
    function go(back: bool): var {
        // (looked at first: an outside change is taken before)
        if (!(back ? canUndo : canRedo) || !book.changeable())
            return null;
        const step = back ? done[done.length - 1] : undone[undone.length - 1];
        const why = aside(() => back ? turn(step, step.now, step.was, true) : turn(step, step.was, step.now, false));
        // (not lost for an archive that has to be mended first)
        if (why !== ShiftArchive.refusal) {
            const went = why === "" ? [Object.assign({}, step, {
                    at: Date.now()
                })] : [];
            if (back) {
                done = done.slice(0, -1);
                undone = [...undone, ...went];
            } else {
                undone = undone.slice(0, -1);
                done = [...done, ...went];
            }
        }
        letGo(names(step));
        return Object.assign({}, step, {
            what: words(step),
            why: why
        });
    }
    // From what is there now (`have`) to what is wanted: "", or why not
    function turn(step: var, have: var, want: var, back: bool): string {
        const since = "changed since, so it stays as it is";
        if (step.kind === "pad") {
            if (book.notes !== have)
                return since;
            book.setNotes(want);
            return book.notes === want ? "" : since;
        }
        if (step.kind === "note") {
            const list = book.entries(step.day);
            const at = list.findIndex(e => e.id === step.id);
            if (!alike(list[at] ?? null, have))
                return since;
            // (back in its own place among those of the same minute)
            const next = list.filter(e => e.id !== step.id);
            if (want)
                next.splice(back || at < 0 ? step.place : at, 0, want);
            book.put(step.day, next);
            return "";
        }
        const o = book.orders.find(x => x.id === step.id) ?? null;
        if (step.kind === "fields") {
            if (!o)
                return "the order is no longer in the log";
            if (Object.keys(have).some(k => !same(o[k], have[k])))
                return since;
            book.changeOrder(step.id, want);
            return "";
        }
        if (!alike(o, have))
            return since;
        if (want)
            book.bringBack(want, step.place);
        else if (!book.removeOrder(step.id))
            return ShiftArchive.refusal;
        return "";
    }
    function same(a: var, b: var): bool {
        return JSON.stringify(a ?? null) === JSON.stringify(b ?? null);
    }
    // the same order or entry, whenever it was last changed
    function alike(a: var, b: var): bool {
        if (!a || !b)
            return !a && !b;
        return [...new Set([...Object.keys(a), ...Object.keys(b)])].every(k => k === "changed" || same(a[k], b[k]));
    }

    // a step in words, for the toast: "tag cleared: Replace the fan"
    function words(step: var): string {
        const of = (what, title) => what + ": " + (title.length > 80 ? title.slice(0, 79) + "…" : title);
        const was = step.was, now = step.now;
        if (step.kind === "pad")
            return "the notes page changed";
        if (step.kind === "note")
            return of(!was ? "entry written" : !now ? "entry taken out" : "entry changed", (now ?? was).text);
        if (step.kind === "order")
            return of(!was ? "work order hung" : "work order scrapped", (now ?? was).title);
        const keys = Object.keys(now);
        const more = k => (now[k] ?? []).length > (was[k] ?? []).length;
        let what = "work order changed";
        if ("open" in now)
            what = now.open ? "tag hung again" : "tag cleared";
        else if ("shots" in now)
            what = more("shots") ? "picture attached" : "picture taken off";
        else if ("files" in now)
            what = more("files") ? "file attached" : "file taken off";
        else if (keys.length === 1)
            what = ({
                    title: "title changed",
                    description: "description changed",
                    priority: "priority changed",
                    estimate: "time to complete changed",
                    summary: "summary changed",
                    spent: "time to clear changed"
                })[keys[0]] ?? what;
        return of(what, step.title);
    }

    // ---- pictures and files no order has ----------------------------------
    // "shots/<name>" and "files/<id>/<name>"
    property var loose: []
    // of those, the ones on an order another machine scrapped: kept while
    // the shell runs, since Ctrl+Z over there brings the order back here, and
    // they may be nowhere else
    property var carried: []
    function filesOn(o: var): var {
        return (o?.files ?? []).map(f => "files/" + f);
    }
    function namesOn(o: var): var {
        return [...(o?.shots ?? []).map(n => "shots/" + n), ...filesOn(o)];
    }
    function names(step: var): var {
        return step.kind === "order" || step.kind === "fields" ? [...namesOn(step.was), ...namesOn(step.now)] : [];
    }
    // off an order: away with them, now or once no step has them
    function letGo(list: var): void {
        if (list.length > 0)
            loose = [...new Set([...loose, ...list])];
        sweep();
    }
    function keep(list: var): void {
        carried = [...carried, ...list];
        letGo(list);
    }
    function sweep(): void {
        // (the log not read yet: nothing is known to be on no order)
        if (loose.length === 0 || !book.loaded)
            return;
        const on = new Set(), held = new Set(carried), left = [];
        for (const o of book.orders)
            for (const n of namesOn(o))
                on.add(n);
        for (const s of [...done, ...undone])
            for (const n of names(s))
                held.add(n);
        for (const n of loose) {
            if (on.has(n))
                continue;
            if (held.has(n))
                left.push(n);
            else if (n.startsWith("shots/"))
                book.pictures.letGo(n.slice(6));
            else
                book.papers.drop(n.slice(6));
        }
        loose = left;
        if (store.ready && store.canWrite() && !same(store.value?.loose ?? [], left))
            store.save({
                loose: left
            });
    }
    // (kept for the next start alone: this shell's list is the truth)
    StateFile {
        id: store

        name: "shiftlog-loose.json"
        tag: "shiftlog-loose"
        follow: false
        onTaken: value => {
            const list = Array.isArray(value?.loose) ? value.loose : [];
            root.letGo(list.filter(n => typeof n === "string" && /^(shots|files)\//.test(n)));
        }
    }
}
