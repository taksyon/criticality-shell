// services/ShiftShots.qml
import QtQuick
import Quickshell
import Criticality

// The pictures on the shift log's work orders, as files
// (services/ShiftLog.qml has one, `pictures`): where each is, how it gets
// to the other machines, and when one goes for good. The work on the files
// is the plugin's (ShotStore), off the shell's own thread.
//
// A new one is put in $XDG_STATE_HOME/criticality/shiftlog-shots, as it
// came, and named on its order. A moment later it is made a WebP (a third
// or so of the size, nothing lost of a screenshot) and, with a shared folder
// (shiftlog.syncFolder), moved into shots/ there, which whatever keeps the
// folder the same carries to every machine. The order goes on calling it
// what it was called: the name is looked for with .webp too. Pictures from
// before any of this go the same way, those of cleared and archived orders
// too, the first time the shell starts with it.
//
// Orders travel faster than pictures: one that is named and not here yet
// has no path(), and gets one as soon as the folder has it.
//
// One taken off its order by hand, and past Ctrl+Z's reach (letGo), stays
// where it is for another `grace` days. Then it goes to the trash, if this
// machine put it there and no order names it, in any machine's log or
// archive, each of them written since: a file taken out of the folder is
// gone from them all, so with any doubt it stays. A scrapped order's
// pictures stay with its words in the archive.
//
// What a run has to know of earlier ones is in shiftlog-shots.json:
//   { "folders": [ the shared folders used, the last one last ],
//     "mine": [ the files in shots/ this machine put there ],
//     "going": { "<name>": { "at": <since when nothing names it, ms>,
//                            "logs": [ the machines' logs seen then ] } } }
Scope {
    id: root

    // the shift log
    required property var book
    readonly property string dir: book.stateDir + "/shiftlog-shots"
    readonly property string shared: book.syncFolder.startsWith("/") ? book.syncFolder : ""
    readonly property string sharedDir: shared !== "" ? shared + "/shots" : ""

    // how long one let go of is kept, in days
    property real grace: 30
    // no WebP is made, as where Qt has no plugin for it
    property bool plain: false

    // The pictures the archive names, which this machine's file in the
    // shared folder tells the others (services/ShiftFolder.qml), so that
    // none of them throws one away. null: it can't be read, or has gone.
    // Asked for as the log is read, `surveyed` once it is known.
    property var archived: null
    property bool surveyed: false

    property var mine: []
    property var going: ({})
    property var folders: []

    // ---- where one is ----------------------------------------------------
    // (bumped when a picture may have come, or moved)
    property int turn: 0
    property var there: new Set()
    // the shared folder has been looked through: one with no path is not here
    readonly property bool listed: sharedDir === "" || list.path === sharedDir && list.status !== "reading"

    // The file of the picture an order calls `name`, or "" while it is not
    // here. For a view: it changes as pictures come. (The shared folder,
    // which may be a mount that hangs, is never asked from here: it is
    // listed off the thread while the window is up.)
    function path(name: string): string {
        root.turn;
        const own = keeper.find(name, [dir]);
        // (just moved to another folder: what is `there` is still the old one's)
        if (own !== "" || sharedDir === "" || list.path !== sharedDir)
            return own;
        const f = keeper.fileNames(name).find(n => there.has(n));
        return f ? sharedDir + "/" + f : "";
    }
    // the same as the disk has it now, for a script that asks
    function find(name: string): string {
        return keeper.find(name, [dir, sharedDir]);
    }
    function url(path: string): string {
        return path !== "" ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "";
    }
    // a path for a new picture that has none yet
    function fresh(): string {
        return keeper.newPath(dir, "png");
    }

    function look(): void {
        there = new Set(list.paths().map(p => p.slice(p.lastIndexOf("/") + 1)));
        turn++;
    }
    DirModel {
        id: list

        // (what a syncing program has half written is a hidden file, which
        // is not listed)
        path: root.book.windowOpen ? root.sharedDir : ""
        // (what was in another folder is nothing of this one's)
        onPathChanged: {
            root.there = new Set();
            root.turn++;
        }
        onRevisionChanged: settled.restart()
        onStatusChanged: {
            if (status === "ready")
                root.look();
        }
    }
    // (one moved out of this machine's own folder is gone there before the
    // shared one's list has it: both are looked at once that is through)
    Timer {
        id: settled

        interval: 400
        onTriggered: root.look()
    }

    // ---- stored, carried and thrown away -----------------------------------
    function names(): var {
        const all = new Set();
        for (const o of book.orders)
            for (const n of o.shots ?? [])
                all.add(n);
        return [...all].sort();
    }
    // off its order, and nothing brings it back
    function letGo(name: string): void {
        if (going[name])
            return;
        const next = Object.assign({}, going);
        next[name] = {
            at: 0,
            logs: []
        };
        going = next;
        keep();
        stir();
    }
    function keep(): void {
        // (one that can't be read is left alone: nothing is known to be
        // this machine's then, and nothing goes)
        if (store.ready && store.canWrite())
            store.save({
                folders: folders,
                mine: mine,
                going: going
            });
    }
    // a run by itself, a moment after the last change
    function stir(): void {
        soon.restart();
    }
    property bool again: false
    property var asked: ({})
    function run(): void {
        if (!book.loaded || !store.ready)
            return;
        if (keeper.busy) {
            again = true;
            return;
        }
        again = false;
        if (shared !== "" && folders[folders.length - 1] !== shared) {
            folders = [...folders.filter(f => f !== shared), shared].slice(-5);
            keep();
        }
        asked = going;
        keeper.tidy({
            dir: dir,
            folder: shared,
            earlier: folders.filter(f => f !== shared),
            log: book.stateDir + "/shiftlog.json",
            archive: book.stateDir + "/shiftlog-archive.json",
            scrapped: book.scrapped.length > 0,
            named: names(),
            mine: mine,
            going: going,
            now: Date.now(),
            grace: grace * 86400000,
            plain: plain
        });
    }
    property var said: new Set()
    function ran(r: var): void {
        const next = {};
        for (const n of Object.keys(going)) {
            if (r.going[n])
                next[n] = r.going[n];
            else if (!asked[n])
                next[n] = going[n];
        }
        const own = [...new Set([...mine, ...r.mine])].filter(f => !r.gone.includes(f));
        if (JSON.stringify([own, next]) !== JSON.stringify([mine, going])) {
            mine = own;
            going = next;
            keep();
        }
        for (const why of r.faults)
            if (!said.has(why)) {
                said.add(why);
                Logger.warn("shiftlog", "pictures: " + why);
            }
        // (shots/ made just now is not watched yet)
        if (list.path !== "" && list.status !== "ready" && list.status !== "reading")
            list.refresh();
        settled.restart();
        if (again)
            stir();
    }

    Component.onCompleted: stir()
    onSharedChanged: stir()
    Connections {
        target: root.book

        function onLoadedChanged(): void {
            root.stir();
        }
        function onOrdersChanged(): void {
            root.stir();
        }
    }
    Timer {
        id: soon

        interval: 1000
        onTriggered: root.run()
    }
    ShotStore {
        id: keeper

        onSurveyed: names => {
            root.archived = names ?? null;
            root.surveyed = true;
        }
        onDone: result => root.ran(result)
    }
    // (kept for the next start alone: this shell's word is the truth)
    StateFile {
        id: store

        name: "shiftlog-shots.json"
        tag: "shiftlog-shots"
        follow: false
        onTaken: value => {
            const strings = l => Array.isArray(l) ? l.filter(s => typeof s === "string") : [];
            root.folders = strings(value?.folders);
            root.mine = strings(value?.mine);
            const held = value?.going && typeof value.going === "object" && !Array.isArray(value.going) ? value.going : {};
            const early = Object.keys(root.going).length > 0;
            const next = Object.assign({}, root.going);
            for (const n of Object.keys(held))
                next[n] = {
                    at: Number(held[n]?.at) || 0,
                    logs: strings(held[n]?.logs)
                };
            root.going = next;
            // (let go of before this was read)
            if (early)
                root.keep();
            root.stir();
        }
    }
}
