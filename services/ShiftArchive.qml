// services/ShiftArchive.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The shift log's ARCHIVE: the words of the work orders scrapped from it
// (services/ShiftLog), kept to be read back, on the page that comes up
// over the log (modules/shiftlog/ArchiveSheet).
//
// They are in a file of their own, $XDG_STATE_HOME/criticality/
// shiftlog-archive.json, so that the log carries none of them:
//
//   { "orders": [ { an order as shiftlog.json has it,
//                   "gone": 1797700000000 } ] }
//
// "gone" is when it was scrapped. The file is read only while the page is
// up, and for the moment it takes to put an order in; what it holds is
// let go of again after. An order is in it once, by its id: put in again
// (scrapped on two machines, a file taken in twice) the newer version
// stays. Its pictures are kept too, as files where they were
// (services/ShiftShots.qml goes by the names here); of its files only the
// names are.
//
// Each machine has its own. SYNC does not carry it: the file it goes
// through is committed whole at each sync, and an archive only grows. But
// an order a sync takes away here, scrapped on another machine, goes into
// this one's archive too, so what is missing here is only an order that
// was hung and scrapped elsewhere between two syncs. takeIn() reads one
// from a file: another machine's archive, or an older copy of the log.
Singleton {
    id: root

    // the page is up over the shift log
    property bool up: false
    function show(): void {
        if (up)
            return;
        Sounds.move(Sounds.pick("archive-out", "panel-out"));
        up = true;
    }
    // what is kept, as in the file: only while it is read
    property var kept: []
    // orders put in before the file was read, in after it is
    property var waiting: []
    // the file has been read (the page has something to say)
    readonly property bool read: store?.ready ?? false
    // "", or why the file can't be read
    readonly property string broken: store?.broken ?? ""

    onUpChanged: {
        if (up)
            open();
        else
            rest();
    }

    // Orders into the archive, each with its "gone". False when the file
    // can't be read (it is left as it is, and a toast says so): the caller
    // then keeps the orders.
    function put(orders: var): bool {
        if (orders.length === 0)
            return true;
        open();
        if (!store.canChange()) {
            rest();
            return false;
        }
        waiting = [...waiting, ...orders];
        if (store.ready)
            settle();
        return true;
    }
    // what a refused put says (an IPC reply)
    readonly property string refusal: "shiftlog-archive.json can't be read: fix it first"

    // the orders waiting, in and written
    function settle(): void {
        if (waiting.length > 0) {
            kept = merged(kept, waiting);
            waiting = [];
            store.save({
                orders: kept
            });
            // (now: the log lets go of them in the same moment)
            store.flush();
            ShiftLog.pictures.stir();
        }
        rest();
    }
    // The file let go of, unless the page shows it. Not while a write is
    // still owed (a full disk) or the file can't be read (it is watched
    // until it can). Later: this is called from the file's own signal.
    function rest(): void {
        Qt.callLater(root.letGo);
    }
    function letGo(): void {
        if (up || waiting.length > 0 || !store || !store.ready || store.pending || store.broken !== "")
            return;
        const was = store;
        store = null;
        was.destroy();
        kept = [];
    }

    // two lists as one: an order once, the version changed last
    function merged(a: var, b: var): var {
        const best = new Map();
        for (const o of [...a, ...b]) {
            const was = best.get(o.id);
            if (!was || o.changed > was.changed || o.changed === was.changed && o.gone >= was.gone)
                best.set(o.id, o);
        }
        return [...best.values()];
    }
    function clean(list: var): var {
        const out = ShiftLog.cleanOrders(list);
        const gone = new Map();
        for (const o of Array.isArray(list) ? list : [])
            if (o && typeof o.id === "string")
                gone.set(o.id, Number(o.gone) || 0);
        return out.map(o => Object.assign(o, {
                gone: gone.get(o.id) ?? 0
            }));
    }

    // ---- a file taken in -------------------------------------------------
    // The orders of a file that this log no longer has, into the archive:
    // an older copy of shiftlog.json, or another machine's archive. The
    // file is only read. What was done, in words.
    readonly property int most: 32 * 1024 * 1024
    function takeIn(file: string): string {
        const home = Quickshell.env("HOME") ?? "";
        const f = file.startsWith("~/") ? home + file.slice(1) : file;
        if (!f.startsWith("/"))
            return "give the file's full path";
        if (!FileFacts.exists(f))
            return "no such file: " + f;
        // (a pipe or a device would hold the shell)
        const size = FileFacts.plainSize(f);
        if (size < 0)
            return "not a file to read: " + f;
        if (size > most)
            return "too large: " + f;
        other.path = f;
        other.reload();
        let raw = null;
        try {
            raw = JSON.parse(other.text());
        } catch (e) {}
        other.path = "";
        // (a plain list of orders too, as a script may have cut one out)
        const list = Array.isArray(raw) ? raw : raw?.orders;
        if (!Array.isArray(list))
            return "no work orders in it: " + f;
        const here = new Set(ShiftLog.orders.map(o => o.id));
        const scrapped = new Map(ShiftLog.scrapped.map(g => [g.id, g.at]));
        // (one with no time of its own: when it was scrapped here, else
        // the last that is known of it)
        const found = clean(list).filter(o => !here.has(o.id)).map(o => Object.assign(o, {
                gone: o.gone || scrapped.get(o.id) || o.changed
            }));
        if (!put(found))
            return refusal;
        const left = list.length - found.length;
        return `${found.length} ${found.length === 1 ? "work order" : "work orders"} into the archive` + (left > 0 ? `, ${left} left out (still in the log)` : "");
    }
    FileView {
        id: other

        preload: false
        blockAllReads: true
        printErrors: false
    }

    // ---- the page --------------------------------------------------------
    // the time an order goes by on the page: when its tag was cleared, or
    // scrapped, for one scrapped while it hung
    function timeOf(o: var): real {
        return !o.open && o.closed > 0 ? o.closed : o.gone;
    }
    // What the page lists: the orders that hold every word of `words`,
    // newest first, each day under a heading: [ { day, count } or
    // { order } ]. One that is in the log again (an edit made elsewhere
    // after the scrap brought it back) is not listed.
    function rows(words: string): var {
        const want = words.toLowerCase().split(/\s+/).filter(w => w !== "");
        const here = new Set(ShiftLog.orders.map(o => o.id));
        const list = kept.filter(o => {
            if (here.has(o.id))
                return false;
            const hay = [o.title, o.description, o.summary, o.id].join("\n").toLowerCase();
            return want.every(w => hay.includes(w));
        }).sort((a, b) => timeOf(b) - timeOf(a));
        const out = [];
        let head = null;
        for (const o of list) {
            const day = ShiftLog.key(new Date(timeOf(o)));
            if (head?.day !== day) {
                head = {
                    day: day,
                    count: 0
                };
                out.push(head);
            }
            head.count++;
            out.push({
                order: o
            });
        }
        return out;
    }
    // Words typed in the log's plain boxes as Markdown: their line breaks
    // kept, which Markdown would run together (but for a block of code's,
    // which is copied as it is). With `low`, for a card: no heading
    // larger than its title. Line for line the words given.
    function lines(text: string, low = false): string {
        const all = String(text ?? "").split("\n");
        let fence = "";
        return all.map((line, i) => {
            const mark = /^\s*(`{3,}|~{3,})/.exec(line)?.[1] ?? "";
            if (mark !== "" && (fence === "" || mark.startsWith(fence))) {
                fence = fence === "" ? mark : "";
                return line;
            }
            if (fence !== "" || line === "")
                return line;
            // (Qt lays a third heading out a little over the words' size,
            // and a fourth at it)
            const says = low ? line.replace(/^( {0,3})(#{1,6})(?=\s)/, (m, room, marks) => room + (marks === "#" ? "###" : "####")) : line;
            return all[i + 1] ? says + "  " : says;
        }).join("\n");
    }
    // an order as Markdown (its key that copies it)
    function markdown(o: var): string {
        const at = ms => Qt.formatDateTime(new Date(ms), "yyyy-MM-dd hh:mm");
        const facts = ["ID " + o.id, "hung " + at(o.created), o.open ? "scrapped while it hung " + at(o.gone) : "cleared " + at(o.closed)];
        if (o.spent)
            facts.push("took " + o.spent);
        return ["## " + o.title, facts.join(" · "), lines(o.description), o.summary ? "**What was done:** " + lines(o.summary) : ""].filter(p => p !== "").join("\n\n") + "\n";
    }

    // The file, while it is needed. Made by hand and not by a LazyLoader:
    // one of those makes nothing in the call that first makes this
    // singleton, and put() needs the file there and then.
    property StateFile store: null
    function open(): void {
        if (!store)
            store = storePart.createObject(root);
    }
    Component {
        id: storePart

        StateFile {
            name: "shiftlog-archive.json"
            tag: "shiftlog-archive"
            indent: 1
            newline: true
            onTaken: value => {
                root.kept = root.clean(value?.orders);
                // (what waits stays waiting while it can't be read: it is
                // taken again once it can)
                if (broken === "")
                    root.settle();
            }
        }
    }
}
