// modules/files/FilePane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// One directory in the fuel handling window (FilesPane.qml has two): the
// path along the top (PathBar.qml), and what is in the directory as a list
// (name, size, when changed) or a grid.
//
// The plugin's DirModel reads the directory, sorts it and watches it, all
// off the GUI thread, and the views take the model as it is: only the rows
// on screen exist, and a change on disk puts rows in and takes them out
// without the list losing its place. The cursor follows its file by path,
// not by row number. A folder that cannot be read, is not there or is a
// file says so in the middle of the pane; one that goes away under the pane
// (a drive pulled, deleted elsewhere) is left for the nearest folder above.
//
// The path "trash:" shows the trash: where each thing was and when it went.
// A search of the folders under this one (Ctrl+Shift+F) turns the pane into
// the list of what was found.
//
// Pointer: a click picks (Ctrl toggles, Shift takes the range), a double
// click opens, the right button opens the menu, a drag carries what is
// picked into a folder of either pane (moved, or copied with Ctrl), to the
// other pane or to a place (copied, or moved with Shift). The margins round
// the entries (the sides, between the grid's cells, under the last row) are
// the folder's: a click there clears what is picked, a drag draws a box that
// picks what it touches, the right button opens the folder's menu. A finger
// scrolls; a tap moves the cursor (and picks, once anything is picked), a
// double tap opens, a long press picks the row and opens the menu. Two
// fingers across the touchpad go back and forward (SwipeNav.qml).
// Nothing here runs while the window is closed: the window, and so the
// model and its watch, is not made.
Item {
    id: pane

    // the pane keys go to; the other one is where F5/F6 copy and move to
    property bool active: false
    // lit as it: not while the keys are in another part of the window
    property bool lit: active
    // 0 the left pane, 1 the right: which half of the remembered view
    property int side: 0
    // FileActions and the window (FilesPane), for the keys and the menu
    required property var actions
    required property var win
    // The file picker's pane (modules/picker/PickerPane.qml), or null in the
    // file manager. A pane of the picker is asked for files and moves none:
    // a click marks its row, nothing is dragged, what is opened goes to
    // picker.take(path), only what picker.kinds (and foldersOnly) names is
    // listed, one row at a time is marked with picker.one, and how it is
    // shown is the picker's to remember (picker.remember). The box marks there
    // too, where more than one may be.
    property var picker: null

    property string path: Files.home
    readonly property bool inTrash: path === "trash:"
    property bool showHidden: false
    property bool grid: false
    // "name" | "size" | "time" | "type" (| "deleted" in the trash)
    property string sortBy: "name"
    property bool reversed: false
    readonly property bool foldersFirst: Config.files.foldersFirst
    property string search: ""
    // showing what a search of the tree found, not the folder
    property bool finding: false
    // searching inside the files here and under (FileHits, over the list)
    property bool inside: false
    property bool searching: false
    property int ticket: 0

    // the paths picked, as a set; `current` is the row the keys are on and
    // `currentPath` the file it is on, which is what is kept through changes
    property var chosen: ({})
    property int nChosen: 0
    property int current: 0
    property string currentPath: ""
    // where a Shift+move or a v range started
    property int anchor: 0
    property bool ranging: false
    // a path the cursor is to land on once the model lists it
    property string wantPath: ""
    readonly property int count: finding ? found.count : dir.count
    readonly property var picked: nChosen > 0 ? Object.keys(chosen) : currentPath !== "" ? [currentPath] : []
    // { files, folders, bytes } of what is picked
    property var sum: ({
            files: 0,
            folders: 0,
            bytes: 0
        })

    // back and forward through where the pane has been, and the file the
    // cursor was on in each folder
    property var back: []
    property var forward: []
    property var seenAt: ({})

    signal activated
    // it was put to use, by a press or a key: more than the pointer over it
    signal used

    // a name, a path or a search is being typed here
    readonly property bool halfTyped: editing !== "" || bar.halfTyped

    readonly property real rowH: Tokens.t(({
            compact: 24,
            roomy: 40
        })[Config.files.rows] ?? 30)
    // The margins that are the folder's and no entry's: at the left; at the
    // right (the scrollbar runs in it, with some left beside it); under the
    // last row; round a cell of the grid.
    readonly property real gapL: Tokens.t(14)
    readonly property real gapR: Tokens.t(20)
    readonly property real gapUnder: Tokens.t(32)
    readonly property real gapCell: Tokens.t(4)
    readonly property Item view: grid ? gridView : listView
    // contentY with the last of it on show
    readonly property real scrollEnd: view.originY + Math.max(0, view.contentHeight - view.height)
    readonly property alias model: dir
    readonly property alias stackItem: stack
    readonly property alias hits: hits
    readonly property alias nameTip: nameTip

    function focusView(): void {
        stack.forceActiveFocus();
    }
    // something in it has the keys: the rows, a field, what a search inside
    // files found
    function holdsKeys(): bool {
        for (let it = Window.activeFocusItem; it; it = it.parent)
            if (it === pane)
                return true;
        return false;
    }
    // the pane keys go to, from now on; what has them in it keeps them
    function takeKeys(): void {
        activated();
        if (holdsKeys())
            return;
        if (inside && hits.rows.length > 0)
            hits.focusList();
        else
            focusView();
    }

    // ---- rows ---------------------------------------------------------------
    function rowAt(i: int): var {
        if (i < 0 || i >= count)
            return null;
        return finding ? found.get(i) : dir.get(i);
    }
    function indexOfPath(p: string): int {
        if (!finding)
            return dir.indexOfPath(p);
        for (let i = 0; i < found.count; i++)
            if (found.get(i).path === p)
                return i;
        return -1;
    }
    function rowOf(p: string): var {
        return rowAt(indexOfPath(p));
    }
    function setChosen(c: var): void {
        clickMarked = false;
        const all = Object.keys(c);
        // (the newest of them: a set keeps the order they were put in)
        if (picker?.one && all.length > 1)
            c = {
                [all[all.length - 1]]: true
            };
        chosen = c;
        nChosen = Object.keys(c).length;
        tally.restart();
    }
    function sync(): void {
        const r = rowAt(current);
        currentPath = r ? r.path : "";
    }
    // after the rows changed: the cursor back on its file, what is gone
    // out of the selection
    function settle(): void {
        let i = -1;
        if (wantPath !== "") {
            i = indexOfPath(wantPath);
            if (i >= 0)
                wantPath = "";
            else if (dir.status === "ready" && !dir.working && !Files.busy)
                wantPath = "";
        }
        if (i < 0 && currentPath !== "")
            i = indexOfPath(currentPath);
        // (its file narrowed away by the search: the first match)
        if (i < 0 && narrowed && dir.filter !== "")
            i = 0;
        narrowed = false;
        current = Math.max(0, Math.min(count - 1, i >= 0 ? i : current));
        sync();
        if (nChosen > 0) {
            const c = {};
            let dropped = false;
            for (const p in chosen)
                if (indexOfPath(p) >= 0)
                    c[p] = true;
                else
                    dropped = true;
            if (dropped)
                setChosen(c);
            else
                tally.restart();
        }
        if (boxOn) {
            const keep = {};
            for (const p in boxKeep)
                if (indexOfPath(p) >= 0)
                    keep[p] = true;
            boxKeep = keep;
            readBoxPaths();
            moveBox(boxAt);
        }
    }
    // the picker: the row marked was only clicked, so the cursor moving on
    // takes the mark off it
    property bool clickMarked: false
    function clickMark(p: string): void {
        setChosen({
            [p]: true
        });
        clickMarked = true;
    }
    function setCurrent(i: int): void {
        if (clickMarked)
            setChosen({});
        current = Math.max(0, Math.min(count - 1, i));
        sync();
        view.positionViewAtIndex(current, ListView.Contain);
    }
    Timer {
        id: tally

        interval: 30
        onTriggered: pane.sum = pane.nChosen > 0 && !pane.finding ? dir.tally(Object.keys(pane.chosen)) : ({
                files: 0,
                folders: 0,
                bytes: 0
            })
    }

    // ---- going places -------------------------------------------------------
    function tidy(p: string): string {
        p = p.replace(/^file:\/\//, "").replace(/^~(?=\/|$)/, Files.home);
        if (p.length > 1)
            p = p.replace(/\/+$/, "");
        return p;
    }
    // cursorOn: the path the cursor lands on there (else where it was the
    // last time the pane was in that folder)
    function go(p: string, keepHistory: bool, cursorOn: string): void {
        p = tidy(p);
        landing = "";
        boxOn = false;
        if (p === "" || (picker && p === "trash:"))
            return;
        if (p === path && !finding) {
            if (cursorOn) {
                if (clickMarked)
                    setChosen({});
                wantPath = cursorOn;
                settle();
                view.positionViewAtIndex(current, ListView.Contain);
            }
            return;
        }
        if (!keepHistory && p !== path) {
            back = back.concat([path]).slice(-50);
            forward = [];
        }
        const s = Object.assign({}, seenAt);
        if (currentPath !== "" && !finding)
            s[path] = currentPath;
        seenAt = s;
        endSearch();
        endEdit();
        typing = false;
        ranging = false;
        setChosen({});
        current = 0;
        currentPath = "";
        // going up to a folder above (a crumb, back): on the one it holds
        // that leads to where the pane was
        let below = "";
        if (!cursorOn && path.startsWith(p === "/" ? "/" : p + "/") && path !== p) {
            const rest = path.slice(p === "/" ? 1 : p.length + 1);
            below = (p === "/" ? "" : p) + "/" + rest.split("/")[0];
        }
        wantPath = cursorOn || below || s[p] || "";
        path = p;
        if (inTrash && sortBy !== "name" && sortBy !== "deleted")
            sortBy = "name";
    }
    // go(), where a click or Enter asked for the folder: it is heard once
    // it did open, and not where it can't be read (or is on show already)
    property string landing: ""
    function enter(p: string, cursorOn: string): void {
        go(p, false, cursorOn);
        landing = path === tidy(p) && dir.status === "reading" ? path : "";
    }
    function up(): void {
        if (inTrash)
            go(Files.home, false, "");
        else if (path !== "/")
            go(path.slice(0, path.lastIndexOf("/")) || "/", false, path);
    }
    function goBack(): void {
        if (back.length === 0)
            return;
        forward = [path].concat(forward);
        const p = back[back.length - 1];
        back = back.slice(0, -1);
        go(p, true, "");
    }
    function goForward(): void {
        if (forward.length === 0)
            return;
        back = back.concat([path]);
        const p = forward[0];
        forward = forward.slice(1);
        go(p, true, "");
    }
    // where it has been, newest first (or what is ahead, the next one
    // first), as a menu under `item`
    function historyMenu(item: Item, ahead: bool): void {
        const list = (ahead ? forward : back.slice().reverse()).slice(0, 14).map((p, i) => ({
                    text: shortDir(p),
                    glyph: "history",
                    where: [],
                    run: c => {
                        // that many steps
                        for (let k = 0; k <= i; k++)
                            ahead ? goForward() : goBack();
                    }
                }));
        if (list.length > 0)
            win.menu.openItems(list, pane, item, 0, item.height);
    }
    function refresh(): void {
        dir.refresh();
    }
    function openRow(r: var): void {
        if (!r)
            return;
        if (inTrash) {
            Toasts.show("In the trash", "Restore it to open it.", "delete", "info", 3000);
            return;
        }
        if (picker) {
            // (a result of a search too: it is the file that is wanted)
            if (r.dir)
                enter(r.path, "");
            else
                picker.take(r.path);
            return;
        }
        if (finding) {
            // a result: its folder, with the cursor on it
            const p = r.path;
            enter(Files.dirOf(p), p);
            return;
        }
        if (r.dir)
            enter(r.path, "");
        else if (r.broken)
            Toasts.show("A broken link", r.name + " points at " + r.linkTarget + ", which is not there.", "link_off", "error", -1, "app:files");
        else if (r.exec)
            // a program (or a script with its run bit): run, in a
            // terminal, or edit
            win.askRun(r.path);
        else
            Files.open(r.path, true);
    }
    // what is picked, in the text editor (Procedures): the files, or a
    // folder as the editor's project
    function edit(): void {
        const files = picked.filter(p => {
            const r = rowOf(p);
            return r && !r.dir;
        });
        if (files.length > 0) {
            Procedures.show("");
            for (const p of files)
                Procedures.open(p, -1, 0);
        } else if (picked.length === 1)
            Procedures.show(picked[0]);
        else
            Procedures.show(path);
    }

    // ---- picking ------------------------------------------------------------
    function toggle(p: string): void {
        const c = Object.assign({}, chosen);
        if (c[p])
            delete c[p];
        else
            c[p] = true;
        setChosen(c);
    }
    function toggleCurrent(): void {
        if (currentPath === "")
            return;
        toggle(currentPath);
        setCurrent(current + 1);
        anchor = current;
    }
    function selectAll(): void {
        const c = {};
        if (finding)
            for (let i = 0; i < found.count; i++)
                c[found.get(i).path] = true;
        else
            for (const p of dir.paths())
                c[p] = true;
        setChosen(c);
    }
    function invert(): void {
        const c = {};
        for (let i = 0; i < count; i++) {
            const p = rowAt(i).path;
            if (!chosen[p])
                c[p] = true;
        }
        setChosen(c);
    }
    // exactly the rows from a to b
    function selectRange(a: int, b: int): void {
        const c = {};
        const lo = Math.max(0, Math.min(a, b)), hi = Math.min(count - 1, Math.max(a, b));
        for (let k = lo; k <= hi; k++)
            c[rowAt(k).path] = true;
        setChosen(c);
    }
    function startRange(): void {
        ranging = !ranging;
        if (ranging) {
            anchor = current;
            selectRange(anchor, current);
        }
    }
    readonly property int cols: grid ? Math.max(1, Math.floor((gridView.width - gapL - gapR) / Tokens.t(104))) : 1
    function step(n: int, extend: bool): void {
        setCurrent(current + n * (Math.abs(n) === 1 && grid ? cols : 1));
        if (extend || ranging)
            selectRange(anchor, current);
        else
            anchor = current;
    }
    function stepSide(n: int, extend: bool): void {
        setCurrent(current + n);
        if (extend || ranging)
            selectRange(anchor, current);
        else
            anchor = current;
    }
    function jump(i: int): void {
        setCurrent(i);
        if (ranging)
            selectRange(anchor, current);
        else
            anchor = current;
    }
    function page(by: int): void {
        const rows = Math.max(1, Math.floor(stack.height / (grid ? gridView.cellHeight : rowH) / 2)) * cols;
        jump(current + by * rows);
    }
    function sortSet(k: string): void {
        sortBy = k;
        Sounds.play("tick");
    }
    function sortTo(k: string): void {
        if (sortBy === k)
            reversed = !reversed;
        else {
            sortBy = k;
            reversed = k !== "name";
        }
        Sounds.play("tick");
    }

    function size(n: real): string {
        return Files.size(n);
    }
    function when(d: var): string {
        if (!d || isNaN(d.getTime()) || d.getTime() === 0)
            return "";
        if (Config.files.fullDates)
            return Qt.formatDateTime(d, "yyyy-MM-dd hh:mm");
        const now = new Date();
        return d.toDateString() === now.toDateString() ? Qt.formatTime(d, "hh:mm") : d.getFullYear() === now.getFullYear() ? Qt.formatDate(d, "dd MMM") : Qt.formatDate(d, "dd MMM yyyy");
    }
    function shortDir(p: string): string {
        return Format.tilde(p);
    }

    // ---- searching ------------------------------------------------------------
    // tree: the folders under this one, as a list of results
    function startSearch(tree: bool): void {
        if (inTrash && tree)
            return;
        inside = false;
        if (tree && !finding) {
            finding = true;
            found.clear();
            setChosen({});
            current = 0;
            currentPath = "";
            if (search !== "")
                seek.restart();
        }
        bar.toSearch();
    }
    // the search inside files: the field asks, the lines show over the list
    function startInside(): void {
        if (inTrash)
            return;
        if (!inside) {
            if (finding)
                endSearch();
            inside = true;
            dir.filter = "";
        }
        bar.toSearch();
    }
    function endSearch(): void {
        inside = false;
        if (ticket !== 0)
            Files.ops.stop(ticket);
        ticket = 0;
        searching = false;
        if (finding) {
            finding = false;
            found.clear();
            current = 0;
            currentPath = "";
        }
        search = "";
    }
    function nextMatch(by: int): void {
        if (search === "" || finding)
            return;
        const i = dir.findNext(search, current + by, by);
        if (i >= 0)
            jump(i);
    }
    onSearchChanged: {
        if (inside)
            return;
        if (finding)
            seek.restart();
        else
            narrow();
    }
    // only the matches stay, at each key: the model narrows what it has read
    // on its own thread, and drops an answer that is late
    property bool narrowed: false
    function narrow(): void {
        narrowed = true;
        dir.filter = search;
    }
    Timer {
        id: seek

        interval: 250
        onTriggered: {
            if (pane.ticket !== 0)
                Files.ops.stop(pane.ticket);
            pane.ticket = 0;
            found.clear();
            pane.setChosen({});
            pane.current = 0;
            pane.currentPath = "";
            pane.searching = pane.finding && pane.search.length > 0;
            if (pane.searching)
                pane.ticket = Files.ops.search(pane.path, pane.search, pane.showHidden);
        }
    }
    ListModel {
        id: found
    }
    Connections {
        target: Files.ops

        function onFound(ticket: int, rows: var): void {
            if (ticket !== pane.ticket)
                return;
            for (const r of rows.filter(r => !pane.picker || dir.takes(r.name, r.dir)))
                found.append({
                    name: r.name,
                    raw: r.name,
                    path: r.path,
                    dir: r.dir,
                    size: r.size,
                    time: r.time,
                    suffix: r.name.includes(".") ? r.name.split(".").pop().toLowerCase() : "",
                    link: false,
                    linkTarget: "",
                    broken: false,
                    hidden: false,
                    special: false,
                    exec: false,
                    origin: r.folder,
                    deleted: new Date(0),
                    odd: false
                });
            if (pane.currentPath === "")
                pane.sync();
        }
        function onSearched(ticket: int, n: int, stopped: bool): void {
            if (ticket !== pane.ticket)
                return;
            pane.ticket = 0;
            pane.searching = false;
        }
        // a result that was moved (or whose move was undone) is shown where
        // it is now: nothing watches the folders of what was found
        function onFinished(id: int, kind: string, words: string, cmd: var, code: int, failures: var, result: var): void {
            if (!pane.finding || !["move", "unmove"].includes(kind))
                return;
            const from = result.from ?? [], to = result.to ?? [];
            for (let i = 0; i < found.count; i++) {
                const p = found.get(i).path;
                const k = from.findIndex(f => p === f || p.startsWith(f + "/"));
                if (k < 0)
                    continue;
                const now = to[k] + p.slice(from[k].length);
                if (pane.currentPath === p)
                    pane.currentPath = now;
                found.set(i, {
                    path: now,
                    name: Files.base(now),
                    raw: Files.base(now),
                    origin: Files.dirOf(now)
                });
            }
            pane.settle();
        }
    }
    Connections {
        target: Files

        // a paste, a new folder, a rename: the cursor goes to what was put
        // here
        function onPlaced(paths: var): void {
            for (const p of paths)
                if (Files.dirOf(p) === pane.path) {
                    pane.wantPath = p;
                    // the watch says so too, a moment later; ask now
                    dir.refresh();
                    return;
                }
        }
        function onFinished(words: string, cmd: var, code: int): void {
            if (pane.inTrash)
                dir.refresh();
        }
    }

    // ---- the model ----------------------------------------------------------
    DirModel {
        id: dir

        path: pane.path
        showHidden: pane.showHidden || pane.inTrash
        sortBy: pane.sortBy
        reversed: pane.reversed
        foldersFirst: pane.foldersFirst
        kinds: pane.picker?.kinds ?? []
        foldersOnly: pane.picker?.foldersOnly ?? false
        onRevisionChanged: pane.settle()
        onRowsReset: Qt.callLater(() => pane.view.positionViewAtIndex(pane.current, ListView.Contain))
        onStatusChanged: {
            if (pane.landing !== "" && status !== "reading") {
                if (status === "ready" && path === pane.landing)
                    Sounds.play(Sounds.pick("open-folder", "tick"));
                pane.landing = "";
            }
            // remembered (and put in the recent places) once it has been
            // read, so a mistyped path or a file never is
            if (status === "ready" && path === pane.path && !pane.inTrash)
                pane.remember({
                    path: path
                });
            // gone from under the pane: the nearest folder above, and a word
            if (status === "missing" && path === pane.path && nearest !== "" && !pane.inTrash) {
                const was = pane.path;
                Toasts.show(Files.base(was) + " is gone", "Showing " + pane.shortDir(nearest) + ".", "folder_off", "info", -1, "app:files");
                pane.go(nearest, true, "");
            } else if (status === "notdir" && path === pane.path)
                // a file: its folder, with the cursor on it
                pane.go(Files.dirOf(path), true, path);
        }
    }
    // a volume went: what the watch may not have said
    Connections {
        target: Drives

        function onDrivesChanged(): void {
            if (!pane.inTrash)
                dir.refresh();
        }
    }
    onShowHiddenChanged: remember({
        hidden: showHidden
    })
    onGridChanged: {
        boxOn = false;
        remember({
            grid: grid
        });
        Qt.callLater(() => view.positionViewAtIndex(current, ListView.Contain));
    }
    onSortByChanged: if (sortBy !== "deleted")
        remember({
            sortBy: sortBy
        })
    onReversedChanged: remember({
        reversed: reversed
    })
    // for the next time the window opens
    function remember(what: var): void {
        if (picker)
            picker.remember(what);
        else
            Files.remember(side, what);
    }
    // what the window was showing the last time
    function recall(v: var): void {
        if (!v)
            return;
        if (v.hidden !== undefined)
            showHidden = !!v.hidden;
        if (v.grid !== undefined)
            grid = !!v.grid;
        if (["name", "size", "time", "type"].includes(v.sortBy))
            sortBy = v.sortBy;
        if (v.reversed !== undefined)
            reversed = !!v.reversed;
        if (typeof v.path === "string" && v.path.startsWith("/"))
            path = v.path;
    }

    // ---- the menu -------------------------------------------------------------
    // on row i (-1: the folder's own background), at x, y of the views
    function menuAt(i: int, x: real, y: real, touch: bool, keyboard: bool): void {
        activated();
        focusView();
        const r = rowAt(i);
        if (r) {
            // a row that is not picked becomes the only one picked; one
            // inside the selection leaves it as it is
            if (!chosen[r.path])
                setChosen({});
            current = i;
            anchor = i;
            sync();
        }
        win.menu.openFor(actions.context(pane, !r), stack, x, y, touch, keyboard);
    }
    // from the keys: on what the keys act on, so with rows picked, those,
    // wherever the cursor is
    function menuAtCursor(): void {
        const it = view.itemAtIndex(current);
        if (it && currentPath !== "") {
            const p = it.mapToItem(stack, Tokens.t(40), it.height);
            const y = Math.min(p.y, stack.height - Tokens.t(4));
            if (nChosen > 0 && !chosen[currentPath]) {
                activated();
                focusView();
                win.menu.openFor(actions.context(pane, false), stack, p.x, y, false, true);
            } else
                menuAt(current, p.x, y, false, true);
        } else if (nChosen > 0) {
            activated();
            focusView();
            win.menu.openFor(actions.context(pane, false), stack, Tokens.t(40), Tokens.t(20), false, true);
        } else
            menuAt(-1, Tokens.t(40), Tokens.t(20), false, true);
    }
    // the pointer on (or off) a row's name: the tip of its whole name
    // follows it. It is moved only to a name, and back once that is left,
    // so it never comes up on a row the pointer is not on.
    function hoverName(item: Txt, on: bool): void {
        if (on) {
            // (off first: the wait starts again for this name)
            nameTip.over = null;
            nameTip.parent = item;
            nameTip.over = item;
        } else if (nameTip.over === item) {
            nameTip.over = null;
            nameTip.parent = stack;
        }
    }
    // the entry at a point of `stack`; -1 on the folder's own ground
    function indexAtPoint(x: real, y: real): int {
        const cx = x + view.contentX, cy = y + view.contentY;
        const i = view.indexAt(cx, cy);
        if (i < 0 || !grid)
            return i;
        const inX = cx - i % cols * gridView.cellWidth, inY = cy - gridView.originY - Math.floor(i / cols) * gridView.cellHeight;
        return inX < gapCell || inX > gridView.cellWidth - gapCell || inY < gapCell || inY > gridView.cellHeight - gapCell ? -1 : i;
    }

    // ---- the box --------------------------------------------------------------
    // Pulled from the folder's own ground, it picks the entries it touches: in
    // place of what was picked, or with Ctrl or Shift as well as it. Its
    // corners are in the content's own px, so it holds to the rows while the
    // list scrolls under it.
    property bool boxOn: false
    property rect box: Qt.rect(0, 0, 0, 0)
    property point boxFrom: Qt.point(0, 0)
    // where the pointer is, in `stack`
    property point boxAt: Qt.point(0, 0)
    // what stays picked beside what it touches, and every path of the folder
    // in its order
    property var boxKeep: ({})
    // that is only the row the cursor was on, never picked: it stays while
    // the box touches something
    property bool boxLone: false
    property var boxPaths: []
    // the rows it touches, as they were read last
    property string boxHas: ""
    function startBox(from: point, at: point, adds: bool): void {
        boxLone = adds && nChosen === 0;
        boxKeep = !adds ? {} : nChosen > 0 ? chosen : currentPath !== "" ? {
            [currentPath]: true
        } : {};
        boxFrom = Qt.point(from.x + view.contentX, from.y + view.contentY - view.originY);
        readBoxPaths();
        boxOn = true;
        moveBox(at);
    }
    function readBoxPaths(): void {
        const all = [];
        if (finding)
            for (let i = 0; i < found.count; i++)
                all.push(found.get(i).path);
        boxPaths = finding ? all : dir.paths();
        boxHas = "";
    }
    function moveBox(at: point): void {
        boxAt = at;
        // (the pointer may be out of the pane: the box stays in it)
        const x = Math.max(0, Math.min(view.width, at.x)) + view.contentX;
        const y = Math.max(0, Math.min(view.height, at.y)) + view.contentY - view.originY;
        box = Qt.rect(Math.min(x, boxFrom.x), Math.min(y, boxFrom.y), Math.abs(x - boxFrom.x), Math.abs(y - boxFrom.y));
        const span = boxSpan();
        const has = span.join();
        if (has === boxHas)
            return;
        boxHas = has;
        const hit = boxRows(span);
        const c = hit.length > 0 || !boxLone ? Object.assign({}, boxKeep) : {};
        for (const i of hit)
            c[boxPaths[i]] = true;
        setChosen(c);
    }
    // [the first row its drawn part touches, the last, and the columns]
    function boxSpan(): var {
        const h = grid ? gridView.cellHeight : rowH, gap = grid ? gapCell : 0;
        const w = grid ? gridView.cellWidth : listView.width - gapL - gapR;
        const first = (at, size) => Math.max(0, Math.floor((at + gap) / size));
        const last = (at, size, n) => Math.min(n - 1, Math.floor((at - gap) / size));
        return [first(box.y, h), last(box.y + box.height, h, Math.ceil(boxPaths.length / cols)), first(box.x, w), last(box.x + box.width, w, cols)];
    }
    function boxRows(span: var): var {
        const out = [];
        for (let r = span[0]; r <= span[1]; r++)
            for (let c = span[2]; c <= span[3]; c++)
                if (r * cols + c < boxPaths.length)
                    out.push(r * cols + c);
        return out;
    }
    // let go: the cursor to the end of it the pointer was at, and Shift+click
    // goes on from the other
    function endBox(): void {
        const hit = boxRows(boxSpan());
        boxOn = false;
        if (hit.length === 0)
            return;
        const up = boxAt.y + view.contentY - view.originY < boxFrom.y;
        anchor = up ? hit[hit.length - 1] : hit[0];
        current = up ? hit[0] : hit[hit.length - 1];
        sync();
    }

    // ---- a name typed in place: rename, new file, new folder, an archive ------
    // "" | "rename" | "newfile" | "newdir" | "compress"
    property string editing: ""
    property string editFault: ""
    property string editWas: ""
    function startEdit(kind: string): void {
        if (inTrash || finding) {
            Toasts.show("Not here", inTrash ? "Restore it first: nothing is changed in the trash." : "Open its folder first (Enter).", "block", "info", 3000);
            return;
        }
        let text = "";
        if (kind === "rename") {
            if (picked.length !== 1) {
                Toasts.show("Rename takes one item", picked.length + " are picked.", "edit", "info", 3000);
                return;
            }
            const i = indexOfPath(picked[0]);
            const r = rowAt(i);
            if (!r)
                return;
            setCurrent(i);
            text = r.raw;
            editWas = r.raw;
        } else if (kind === "compress") {
            if (picked.length === 0)
                return;
            text = (picked.length === 1 ? Files.base(picked[0]) : Files.base(path) || "archive") + ".tar.zst";
            editWas = "";
        } else
            editWas = "";
        editing = kind;
        nameField.text = text;
        nameField.forceActiveFocus();
        // the name without its ending picked, ready to type over (and a
        // double ending, .tar.gz, left whole)
        let dot = text.lastIndexOf(".");
        if (dot > 0 && /\.tar$/i.test(text.slice(0, dot)))
            dot -= 4;
        const isDir = kind === "rename" && rowAt(current)?.dir;
        nameField.select(0, dot > 0 && !isDir ? dot : text.length);
        check();
        Sounds.play("tick");
    }
    function check(): void {
        const t = nameField.text;
        if (editing === "")
            return;
        let f = t === "" ? "" : Files.nameFault(t);
        if (f === "" && t !== "" && t !== editWas && dir.has(t))
            f = "That name is taken here";
        if (f === "" && editing === "compress" && t !== "" && !/\.(zip|tar\.zst)$/i.test(t))
            f = "End it in .zip or .tar.zst";
        editFault = f;
    }
    function acceptEdit(): void {
        const t = nameField.text;
        check();
        if (t === "" || editFault !== "") {
            if (t === "")
                editFault = "A name is needed";
            return;
        }
        const kind = editing;
        const target = (path === "/" ? "" : path) + "/" + t;
        if (kind === "rename") {
            if (t !== editWas) {
                wantPath = target;
                Files.rename((path === "/" ? "" : path) + "/" + editWas, t);
            }
        } else if (kind === "newfile") {
            wantPath = target;
            Files.newFile(path, t);
        } else if (kind === "newdir") {
            wantPath = target;
            Files.mkdir(path, t);
        } else if (kind === "compress")
            Files.ops.compress(picked, target);
        endEdit();
        focusView();
    }
    function endEdit(): void {
        if (editing === "")
            return;
        editing = "";
        editFault = "";
    }

    // ---- keys -----------------------------------------------------------------
    function keys(event: var): void {
        used();
        const ctrl = event.modifiers & Qt.ControlModifier;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        const alt = event.modifiers & Qt.AltModifier;
        const k = event.key;
        event.accepted = true;
        if (!alt && !ctrl && (k === Qt.Key_Down || k === Qt.Key_Up))
            step(k === Qt.Key_Down ? 1 : -1, shift);
        else if (!alt && !ctrl && grid && (k === Qt.Key_Right || k === Qt.Key_Left))
            stepSide(k === Qt.Key_Right ? 1 : -1, shift);
        else if (!alt && (k === Qt.Key_PageDown || k === Qt.Key_PageUp)) {
            page(k === Qt.Key_PageDown ? 2 : -2);
            if (shift)
                selectRange(anchor, current);
        } else if (k === Qt.Key_Home || k === Qt.Key_End) {
            const a = anchor;
            jump(k === Qt.Key_Home ? 0 : count - 1);
            if (shift) {
                anchor = a;
                selectRange(anchor, current);
            }
        } else if (k === Qt.Key_Escape) {
            // backs out, one thing at a time; never closes the window
            if (actions.pending !== "")
                actions.pending = "";
            else if (ranging)
                ranging = false;
            else if (search !== "" || finding || inside)
                endSearch();
            else if (nChosen > 0)
                setChosen({});
        } else if (actions.key(event, pane)) {
            // (done)
        } else if (!actions.vim && !ctrl && !alt && event.text.length === 1 && event.text > " ") {
            // typing narrows the pane
            bar.typeSearch(event.text);
        } else
            event.accepted = false;
    }

    // the frame: lit along the top, and round it (the FocusEdge over it
    // all), while it is the pane keys go to
    Rectangle {
        anchors.fill: parent
        color: Colours.display
        border.color: Colours.displayEdge
        border.width: 1
    }
    Rectangle {
        width: parent.width
        height: Tokens.t(2)
        color: pane.lit ? Colours.coolant : "transparent"
    }
    // the pointer coming in makes it the pane keys go to (not in the file
    // picker: there is no other, and a name may be being typed under it)
    HoverFocus {
        enabled: !pane.picker
        when: !(pane.win.held ?? false)
        onEntered: pane.win.pointInto(pane)
        onHoveredChanged: if (!hovered)
            pane.win.pointOut(pane)
    }

    // ---- the path, and search (PathBar.qml) ---------------------------------
    property alias typing: bar.typing
    function typePath(): void {
        bar.typePath();
    }
    function submitPath(text: string): void {
        bar.submit(text);
    }
    PathBar {
        id: bar

        x: Tokens.t(8)
        y: Tokens.t(8)
        // (over the rows: why a path will not do hangs under it)
        z: 30
        width: parent.width - Tokens.t(16)
        height: implicitHeight
        pane: pane
    }

    // ---- column heads (the list) ------------------------------------------
    // (from the text size: "21 Dec 2025", or the whole of it, has to fit at any)
    readonly property real sizeW: Math.round(Tokens.font.small * 5)
    readonly property real timeW: Math.round(Tokens.font.small * (Config.files.fullDates ? 12 : 8))
    readonly property real whereW: inTrash || finding ? Math.round(width * 0.26) : 0
    Item {
        id: heads

        // (over the rows, so between their margins)
        x: Tokens.t(1) + pane.gapL
        y: bar.y + bar.height + Tokens.t(6)
        width: parent.width - Tokens.t(2) - pane.gapL - pane.gapR
        height: pane.grid ? 0 : Tokens.t(22)
        visible: !pane.grid
        Head {
            key: "name"
            label: "Name"
            width: parent.width - pane.whereW - pane.sizeW - pane.timeW
        }
        Head {
            visible: pane.whereW > 0
            key: ""
            label: pane.inTrash ? "Was in" : "In"
            x: parent.width - pane.whereW - pane.sizeW - pane.timeW
            width: pane.whereW
        }
        Head {
            key: "size"
            label: "Size"
            x: parent.width - pane.sizeW - pane.timeW
            width: pane.sizeW
            align: Text.AlignRight
        }
        Head {
            key: pane.inTrash ? "deleted" : "time"
            label: pane.inTrash ? "Trashed" : "Changed"
            x: parent.width - pane.timeW
            width: pane.timeW
            align: Text.AlignRight
        }
        Rectangle {
            anchors.bottom: parent.bottom
            x: -pane.gapL
            width: parent.width + pane.gapL + pane.gapR
            height: 1
            color: Colours.displayEdge
        }
    }

    component Head: Item {
        id: head

        required property string key
        required property string label
        property int align: Text.AlignLeft

        height: parent.height
        Txt {
            anchors.fill: parent
            anchors.leftMargin: Tokens.t(8)
            anchors.rightMargin: Tokens.t(8)
            horizontalAlignment: head.align
            verticalAlignment: Text.AlignVCenter
            label: true
            font.pixelSize: Tokens.font.tiny
            elide: Text.ElideRight
            text: head.label + (head.key !== "" && pane.sortBy === head.key ? (pane.reversed ? " ▼" : " ▲") : "")
            color: head.key !== "" && pane.sortBy === head.key ? Colours.coolant : hm.containsMouse ? Colours.bright : Colours.displayLabel
        }
        MouseArea {
            id: hm

            anchors.fill: parent
            enabled: head.key !== "" && !pane.finding
            hoverEnabled: true
            onClicked: pane.sortTo(head.key)
        }
    }

    // ---- the directory ---------------------------------------------------
    // a row's icon: the kind of file, with a link's mark over its corner
    component Glyph: Item {
        id: gl

        required property bool isDir
        required property string suffix
        required property bool isLink
        required property bool isBroken
        required property bool isSpecial
        property real px: 16

        width: icon.width
        height: icon.height

        Icon {
            id: icon

            size: gl.px
            fill: gl.isDir ? 1 : 0
            text: gl.isBroken ? "link_off" : gl.isSpecial ? "settings_input_component" : Files.glyph(gl.suffix, gl.isDir, false)
            color: gl.isBroken ? Colours.accent : gl.isDir ? Colours.hazard : Colours.displayLabel
        }
        Icon {
            visible: gl.isLink && !gl.isBroken
            x: parent.width - width * 0.55
            y: parent.height - height * 0.6
            size: Math.round(gl.px * 0.6)
            text: "link"
            color: Colours.coolant
        }
    }

    Item {
        id: stack

        x: Tokens.t(1)
        y: heads.y + heads.height
        width: parent.width - Tokens.t(2)
        height: parent.height - y - foot.height - Tokens.t(1)
        clip: true
        // (no `focus: pane.active`: the search field of the pane the keys were
        // not in makes it the active one as it is clicked, and a binding
        // here would take the keys off the field again. Whoever makes a
        // pane active says where in it the keys go: focusView().)
        Keys.onPressed: event => {
            mouseDrag.hear(event.key, true);
            pane.keys(event);
        }
        Keys.onReleased: event => {
            mouseDrag.hear(event.key, false);
            event.accepted = false;
        }
        onActiveFocusChanged: if (activeFocus)
            pane.activated()

        ListView {
            id: listView

            Coast {
                target: listView
            }

            anchors.fill: parent
            visible: !pane.grid
            model: pane.grid ? null : pane.finding ? found : dir
            boundsBehavior: Flickable.StopAtBounds
            // the mouse picks and drags files; a finger (and the wheel) scrolls
            acceptedButtons: Qt.NoButton
            reuseItems: true
            currentIndex: -1
            leftMargin: pane.gapL
            footer: Item {
                width: 1
                height: pane.gapUnder
            }
            T.ScrollBar.vertical: T.ScrollBar {
                width: Tokens.t(12)
                visible: size < 1
                contentItem: Rectangle {
                    implicitWidth: Tokens.t(6)
                    color: Colours.edgeStrong
                }
            }

            delegate: Item {
                id: row

                required property int index
                required property string name
                required property string path
                required property bool dir
                required property real size
                required property var time
                required property string suffix
                required property bool link
                required property string linkTarget
                required property bool broken
                required property bool hidden
                required property bool special
                required property string origin
                required property var deleted
                required property bool odd
                readonly property bool isChosen: pane.chosen[path] === true
                // what is dragged would go into it
                readonly property bool isAimed: drops.into === path
                // (or on its way to the trash)
                readonly property bool isCut: Files.clip.cut && Files.clip.paths.includes(path) || Files.leaving[path] !== undefined

                width: ListView.view.width - pane.gapL - pane.gapR
                height: pane.rowH

                // (a row put aside or gone never hears the pointer leave)
                ListView.onPooled: pane.hoverName(rowName, false)
                Component.onDestruction: pane.hoverName(rowName, false)

                HoverHandler {
                    id: rowHover

                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                }
                Rectangle {
                    anchors.fill: parent
                    color: row.isAimed ? Colours.alpha(Colours.coolant, 0.3) : row.isChosen ? Colours.alpha(Colours.coolant, 0.18) : rowHover.hovered ? Colours.surface1 : row.index % 2 ? Colours.alpha(Colours.surface0, 0.5) : "transparent"
                }
                Rectangle {
                    visible: row.isAimed || (row.index === pane.current && pane.active)
                    anchors.fill: parent
                    color: "transparent"
                    border.color: Colours.coolant
                    border.width: row.isAimed ? 2 : 1
                }
                Glyph {
                    x: Tokens.t(8)
                    anchors.verticalCenter: parent.verticalCenter
                    isDir: row.dir
                    suffix: row.suffix
                    isLink: row.link
                    isBroken: row.broken
                    isSpecial: row.special
                    opacity: row.isCut ? 0.4 : 1
                }
                Txt {
                    id: rowName

                    x: Tokens.t(34)
                    width: parent.width - x - pane.whereW - pane.sizeW - pane.timeW - Tokens.t(6)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.name.replace(/\n/g, "⏎") + (row.link && row.linkTarget !== "" ? "  →  " + row.linkTarget : "")
                    elide: Text.ElideMiddle
                    color: row.broken ? Colours.accent : row.hidden || row.odd ? Colours.displayLabel : Colours.displayText
                    font.pixelSize: Tokens.font.small
                    opacity: row.isCut ? 0.5 : 1

                    // the whole name, in the tip, when this one is cut short
                    HoverHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onHoveredChanged: pane.hoverName(rowName, hovered)
                    }
                }
                Txt {
                    visible: pane.whereW > 0
                    x: parent.width - pane.whereW - pane.sizeW - pane.timeW + Tokens.t(8)
                    width: pane.whereW - Tokens.t(12)
                    anchors.verticalCenter: parent.verticalCenter
                    // a result's folder from where the search started
                    text: pane.finding ? (row.origin === pane.path ? "." : row.origin.startsWith(pane.path + "/") ? row.origin.slice(pane.path.length + 1) : pane.shortDir(row.origin)) : pane.shortDir(row.origin)
                    elide: Text.ElideLeft
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.small
                }
                Txt {
                    x: parent.width - pane.sizeW - pane.timeW
                    width: pane.sizeW - Tokens.t(8)
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: row.dir || row.broken ? "—" : pane.size(row.size)
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.small
                }
                Txt {
                    x: parent.width - pane.timeW
                    width: pane.timeW - Tokens.t(8)
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: pane.when(pane.inTrash ? row.deleted : row.time)
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.small
                }
            }
        }

        GridView {
            id: gridView

            Coast {
                target: gridView
            }

            anchors.fill: parent
            visible: pane.grid
            model: pane.grid ? (pane.finding ? found : dir) : null
            boundsBehavior: Flickable.StopAtBounds
            acceptedButtons: Qt.NoButton
            reuseItems: true
            // (what is left over goes round the cells)
            cellWidth: Math.max(Tokens.t(40), Math.floor((width - pane.gapL - pane.gapR) / pane.cols))
            cellHeight: Tokens.t(52) + 2 * Tokens.font.tiny * 1.35
            leftMargin: pane.gapL
            footer: Item {
                width: 1
                height: pane.gapUnder
            }
            currentIndex: -1
            T.ScrollBar.vertical: T.ScrollBar {
                width: Tokens.t(12)
                visible: size < 1
                contentItem: Rectangle {
                    implicitWidth: Tokens.t(6)
                    color: Colours.edgeStrong
                }
            }

            delegate: Item {
                id: cell

                required property int index
                required property string name
                required property string path
                required property bool dir
                required property string suffix
                required property bool link
                required property bool broken
                required property bool hidden
                required property bool special
                readonly property bool isChosen: pane.chosen[path] === true
                readonly property bool isAimed: drops.into === path
                readonly property bool isCut: Files.clip.cut && Files.clip.paths.includes(path) || Files.leaving[path] !== undefined

                width: GridView.view.cellWidth
                height: GridView.view.cellHeight

                GridView.onPooled: pane.hoverName(cellName, false)
                Component.onDestruction: pane.hoverName(cellName, false)

                CutBox {
                    anchors.fill: parent
                    anchors.margins: pane.gapCell
                    tl: Tokens.t(5)
                    br: Tokens.t(5)
                    color: cell.isAimed ? Colours.alpha(Colours.coolant, 0.3) : cell.isChosen ? Colours.alpha(Colours.coolant, 0.18) : cellHover.hovered ? Colours.surface1 : "transparent"
                    borderColor: cell.isAimed || (cell.index === pane.current && pane.active) ? Colours.coolant : "transparent"

                    HoverHandler {
                        id: cellHover

                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    }
                }
                Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Tokens.t(10)
                    px: 34
                    isDir: cell.dir
                    suffix: cell.suffix
                    isLink: cell.link
                    isBroken: cell.broken
                    isSpecial: cell.special
                    opacity: cell.isCut ? 0.4 : 1
                }
                Txt {
                    id: cellName

                    x: Tokens.t(6)
                    y: Tokens.t(48)
                    width: parent.width - Tokens.t(12)
                    height: parent.height - y - Tokens.t(4)
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignTop
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: cell.name.replace(/\n/g, "⏎")
                    color: cell.broken ? Colours.accent : cell.hidden ? Colours.displayLabel : Colours.displayText
                    font.pixelSize: Tokens.font.tiny
                    opacity: cell.isCut ? 0.5 : 1

                    HoverHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onHoveredChanged: pane.hoverName(cellName, hovered)
                    }
                }
            }
        }

        // ---- the pointer: one set of handlers for all the rows ----------------
        // the mouse and the touchpad: press picks, a second press on the row
        // opens it, the right button (let go) opens the menu, the middle a
        // terminal
        TapHandler {
            id: mouseTap

            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            // where the press landed, and whether it was on a row already
            // picked (a plain click there narrows the pick as it is let go)
            property int downOn: -1
            property bool wasChosen: false
            property point downAt: Qt.point(0, 0)
            property int downMods: 0
            // the left button on the folder's own ground
            property bool bare: false
            // The row last pressed with the bare left button, and when: the
            // press after it on the same row opens it. At the press, as
            // everywhere: TapHandler's own double tap waits for the button to
            // be let go again, a tenth of a second for nothing.
            property string lastPath: ""
            property real lastAt: 0
            onPressedChanged: {
                if (!pressed)
                    return;
                const path = lastPath;
                lastPath = "";
                pane.activated();
                stack.forceActiveFocus();
                downAt = Qt.point(point.pressPosition.x, point.pressPosition.y);
                downMods = point.modifiers;
                const i = pane.indexAtPoint(downAt.x, downAt.y);
                downOn = i;
                const r = pane.rowAt(i);
                wasChosen = !!r && pane.chosen[r.path] === true;
                bare = !r && point.pressedButtons === Qt.LeftButton;
                if (point.pressedButtons !== Qt.LeftButton)
                    return;
                const m = downMods;
                if (!r) {
                    if (!(m & (Qt.ControlModifier | Qt.ShiftModifier)))
                        pane.setChosen({});
                    return;
                }
                if (m & Qt.ControlModifier) {
                    // the row the cursor was on (picked without being
                    // marked) is kept with the one added
                    if (pane.nChosen === 0 && pane.currentPath !== "" && pane.currentPath !== r.path)
                        pane.toggle(pane.currentPath);
                    pane.toggle(r.path);
                    pane.anchor = i;
                } else if (m & Qt.ShiftModifier)
                    pane.selectRange(pane.anchor, i);
                else {
                    if (!wasChosen && pane.picker)
                        pane.clickMark(r.path);
                    else if (!wasChosen)
                        pane.setChosen({});
                    pane.anchor = i;
                }
                // (a click is not heard: what it opens is)
                pane.current = i;
                pane.sync();
                if (m & (Qt.ControlModifier | Qt.ShiftModifier))
                    return;
                const now = Date.now();
                if (r.path !== path || now - lastAt >= Application.styleHints.mouseDoubleClickInterval) {
                    lastPath = r.path;
                    lastAt = now;
                    return;
                }
                // (the button's release is no tap on what comes up here; and
                // out of the event first: the picker's window may go)
                downOn = -1;
                Qt.callLater(() => {
                    if (pane.currentPath !== r.path)
                        return;
                    if (pane.inTrash)
                        Sounds.play("tick");
                    pane.actions.run(pane.inTrash ? "props" : "open", pane.actions.context(pane, false));
                });
            }
            onTapped: (eventPoint, button) => {
                const i = downOn;
                const r = pane.rowAt(i);
                if (button === Qt.RightButton)
                    pane.menuAt(i, downAt.x, downAt.y, false, false);
                else if (button === Qt.MiddleButton) {
                    if (r && r.dir && !pane.inTrash && !pane.picker)
                        Files.terminal(r.path);
                } else if (r && wasChosen && pane.nChosen > 1 && !(downMods & (Qt.ControlModifier | Qt.ShiftModifier))) {
                    if (pane.picker)
                        pane.clickMark(r.path);
                    else
                        pane.setChosen({});
                }
            }
            // a right button held past a long press is no tap: the menu
            // opens as the hold is noticed instead (its release then lands
            // on nothing, so it takes no row)
            onLongPressed: if (point.pressedButtons & Qt.RightButton)
                pane.menuAt(downOn, downAt.x, downAt.y, false, false)
        }
        // a pull with the mouse: what is picked, carried; from the folder's
        // own ground, the box
        DragHandler {
            id: mouseDrag

            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedButtons: Qt.LeftButton
            enabled: !pane.picker?.one
            target: null
            dragThreshold: Tokens.t(8)
            // Shift and Ctrl as they are held now: said by each movement, and
            // by the keys themselves with the pointer still. (By the time it
            // ends, the centroid has forgotten them.)
            property int mods: 0
            function hear(key: int, down: bool): void {
                const m = key === Qt.Key_Shift ? Qt.ShiftModifier : key === Qt.Key_Control ? Qt.ControlModifier : 0;
                if (active && m)
                    mods = down ? mods | m : mods & ~m;
            }
            onActiveChanged: {
                mouseTap.lastPath = "";
                if (active) {
                    if (mouseTap.bare) {
                        pane.startBox(mouseTap.downAt, centroid.position, (mouseTap.downMods & (Qt.ControlModifier | Qt.ShiftModifier)) !== 0);
                        return;
                    }
                    if (pane.picker || mouseTap.downOn < 0 || pane.inTrash || pane.picked.length === 0)
                        return;
                    ghost.paths = pane.picked;
                    ghost.place(centroid.position);
                    pane.dragOn = true;
                } else if (pane.boxOn)
                    pane.endBox();
                else if (pane.dragOn) {
                    ghost.Drag.drop();
                    pane.dragOn = false;
                }
            }
            onCentroidChanged: {
                if (active)
                    mods = centroid.modifiers;
                if (active && pane.boxOn)
                    pane.moveBox(centroid.position);
                if (pane.dragOn)
                    ghost.place(centroid.position);
            }
        }
        // a finger: it scrolls (the views take the movement); a tap moves
        // the cursor, or picks once anything is picked; a long press picks
        // the row and opens the menu
        // (on an item over the views: a handler on `stack` itself would
        // never see a touch the view under it has taken; this one only
        // watches, so the view still gets the finger to scroll with)
        Item {
            anchors.fill: parent
            z: 15

            // the finger's scroll, done here: the views take only the
            // wheel (a mouse press on them picks and drags files), so a
            // finger drag moves the list by hand and lets it coast after
            DragHandler {
                id: fingerScroll

                acceptedDevices: PointerDevice.TouchScreen
                target: null
                xAxis.enabled: false
                property real y0: 0
                property real speed: 0
                onActiveChanged: {
                    const v = pane.view;
                    if (active) {
                        v.cancelFlick();
                        y0 = v.contentY;
                        speed = 0;
                    } else if (Math.abs(speed) > 50)
                        v.flick(0, -speed);
                }
                onCentroidChanged: if (active)
                    speed = centroid.velocity.y
                onActiveTranslationChanged: {
                    if (!active)
                        return;
                    const v = pane.view;
                    v.contentY = Math.max(v.originY, Math.min(pane.scrollEnd, y0 - activeTranslation.y));
                }
            }
            TapHandler {
                acceptedDevices: PointerDevice.TouchScreen
                property point downAt: Qt.point(0, 0)
                onPressedChanged: if (pressed)
                    downAt = Qt.point(point.pressPosition.x, point.pressPosition.y)
                onTapped: {
                    pane.activated();
                    stack.forceActiveFocus();
                    const i = pane.indexAtPoint(downAt.x, downAt.y);
                    const r = pane.rowAt(i);
                    if (!r) {
                        pane.setChosen({});
                        return;
                    }
                    // the picker: a tap marks the row as a click does
                    const clicks = pane.picker && (pane.nChosen === 0 || pane.clickMarked);
                    if (clicks)
                        pane.clickMark(r.path);
                    else if (pane.nChosen > 0)
                        pane.toggle(r.path);
                    pane.current = i;
                    pane.anchor = i;
                    pane.sync();
                }
                onDoubleTapped: {
                    if (pane.rowAt(pane.indexAtPoint(downAt.x, downAt.y))) {
                        if (pane.inTrash)
                            Sounds.play("tick");
                        pane.setChosen({});
                        pane.actions.run(pane.inTrash ? "props" : "open", pane.actions.context(pane, false));
                    }
                }
                onLongPressed: pane.menuAt(pane.indexAtPoint(downAt.x, downAt.y), downAt.x, downAt.y, true, false)
            }
        }

        // two fingers across the touchpad: back, or forward
        SwipeNav {
            id: swipe

            anchors.fill: parent
            z: 16
            pane: pane
            view: pane.view
            on: Config.files.swipe && pane.editing === "" && !(pane.win?.menu?.visible ?? false)
        }

        // the box, over what it picks
        Rectangle {
            objectName: "filesBox"
            visible: pane.boxOn
            z: 14
            x: pane.box.x - pane.view.contentX
            y: pane.box.y + pane.view.originY - pane.view.contentY
            width: pane.box.width
            height: pane.box.height
            color: Colours.alpha(Colours.coolant, 0.12)
            border.color: Colours.coolant
            border.width: 1
        }

        // the name being typed: over its row for a rename, along the foot
        // of the list for something new
        SetField {
            id: nameField

            readonly property bool overRow: pane.editing === "rename"

            visible: pane.editing !== ""
            parent: overRow ? pane.view.contentItem : stack
            z: 20
            x: !overRow ? Tokens.t(120) : pane.grid ? Math.max(0, Math.min(gridView.width - pane.gapL - pane.gapR - width, (pane.current % pane.cols) * gridView.cellWidth - Tokens.t(20))) : Tokens.t(30)
            y: !overRow ? stack.height - height - (pane.editFault !== "" ? Tokens.t(26) : Tokens.t(4)) : pane.grid ? Math.floor(pane.current / pane.cols) * gridView.cellHeight + Tokens.t(46) : pane.current * pane.rowH + Math.round((pane.rowH - height) / 2)
            width: !overRow ? stack.width - x - Tokens.t(8) : pane.grid ? gridView.cellWidth + Tokens.t(40) : listView.width - pane.gapL - pane.gapR - x - pane.whereW - pane.sizeW - pane.timeW
            implicitHeight: Tokens.t(28)
            scratch: true
            hint: pane.editing === "newdir" ? "A name for the folder" : pane.editing === "newfile" ? "A name for the file" : pane.editing === "compress" ? "name.tar.zst or name.zip" : ""
            onTextEdited: pane.check()
            onActiveFocusChanged: if (!activeFocus && pane.editing !== "")
                pane.endEdit()
            Keys.onReturnPressed: pane.acceptEdit()
            Keys.onEnterPressed: pane.acceptEdit()
            Keys.onEscapePressed: {
                pane.endEdit();
                pane.focusView();
            }

            Rectangle {
                visible: pane.editFault !== ""
                anchors.fill: parent
                color: "transparent"
                border.width: 1
                border.color: Colours.accent
            }
            // the reason, under the field
            Rectangle {
                visible: pane.editFault !== ""
                y: parent.height
                width: editFaultTxt.implicitWidth + Tokens.t(16)
                height: editFaultTxt.implicitHeight + Tokens.t(6)
                color: Colours.crust
                border.width: 1
                border.color: Colours.accent

                Txt {
                    id: editFaultTxt

                    anchors.centerIn: parent
                    text: pane.editFault
                    color: Colours.accent
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }
        // The whole of a name cut short, under the pointer resting on it:
        // one tip for every row, moved to the name it is for. Never while a
        // button is down or a drag is out (it would sit over where they go),
        // over the rename field, with the menu up, or as the list scrolls.
        SetTip {
            id: nameTip

            // the name under the pointer (its Txt), or null
            property Txt over: null

            objectName: "filesNameTip"
            // not on Escape: that is the pane's, to back out one thing at
            // a time (a tip has no focus, so it does not see the key today:
            // this keeps it so)
            closePolicy: T.Popup.CloseOnPressOutsideParent | T.Popup.CloseOnReleaseOutsideParent
            want: over !== null && over.truncated && !mouseTap.pressed && !pane.dragOn && !pane.boxOn && pane.editing !== "rename" && !(pane.win?.menu?.visible ?? false) && !scrollQuiet.running
            text: over?.text ?? ""
        }
        // a scroll moves the rows under a pointer held still: the tip goes,
        // and waits for the list to rest before it comes up again
        Timer {
            id: scrollQuiet

            interval: 300
        }
        Connections {
            target: pane.view

            function onContentYChanged(): void {
                scrollQuiet.restart();
                drops.aim();
                if (pane.boxOn)
                    pane.moveBox(pane.boxAt);
            }
        }
        // Something held at the top or the bottom edge of a longer list, or
        // the box pulled there, scrolls it, faster the nearer the edge. In a
        // pane the drag began in, only once it has gone that way: a pull from
        // the last row on show is not one yet.
        FrameAnimation {
            id: edgeScroll

            readonly property real zone: Tokens.t(28)
            readonly property bool own: pane.dragOn || pane.boxOn
            readonly property real at: pane.boxOn ? pane.boxAt.y : drops.at.y
            readonly property real pull: {
                if (!drops.containsDrag && !pane.boxOn)
                    return 0;
                if (at < zone && (!own || at < mouseTap.downAt.y))
                    return Math.max(-1, (at - zone) / zone);
                if (at > stack.height - zone && (!own || at > mouseTap.downAt.y))
                    return Math.min(1, (at - stack.height + zone) / zone);
                return 0;
            }
            readonly property bool room: pull < 0 ? pane.view.contentY > pane.view.originY + 0.5 : pane.view.contentY < pane.scrollEnd - 0.5

            running: pull !== 0 && room
            onTriggered: pane.view.contentY = Math.max(pane.view.originY, Math.min(pane.scrollEnd, pane.view.contentY + pull * Tokens.t(900) * Math.min(frameTime, 0.05)))
        }

        // what the field at the foot is for
        Rectangle {
            visible: pane.editing !== "" && !nameField.overRow
            z: 19
            y: nameField.y - Tokens.t(4)
            width: parent.width
            height: parent.height - y
            color: Colours.crust
            border.width: 1
            border.color: Colours.coolant

            Txt {
                x: Tokens.t(10)
                y: Tokens.t(4)
                height: nameField.height
                verticalAlignment: Text.AlignVCenter
                label: true
                font.pixelSize: Tokens.font.tiny
                color: Colours.coolant
                text: pane.editing === "newdir" ? "New folder" : pane.editing === "newfile" ? "New file" : "Compress to"
            }
        }

        Column {
            anchors.centerIn: parent
            visible: centre.text !== ""
            spacing: Tokens.t(6)

            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: dir.status !== "ready" && dir.status !== "reading"
                text: dir.status === "denied" ? "lock" : "folder_off"
                size: 28
                color: Colours.hazard
            }
            Txt {
                id: centre

                anchors.horizontalCenter: parent.horizontalCenter
                label: true
                color: dir.status === "ready" || dir.status === "reading" ? Colours.displayLabel : Colours.hazard
                text: {
                    if (pane.finding)
                        return pane.count > 0 ? "" : pane.search === "" ? "Type a name to look for" : pane.searching ? "Searching" : "Nothing found";
                    if (dir.status === "reading")
                        return dir.seen > 0 ? "Reading · " + dir.seen : "Reading";
                    if (dir.status === "denied")
                        return "Not readable: permission denied";
                    if (dir.status === "missing")
                        return "No such folder";
                    if (dir.status === "notdir")
                        return "Not a folder";
                    if (dir.status === "error")
                        return "Cannot be read: " + dir.error;
                    if (pane.count > 0)
                        return "";
                    if (pane.search !== "")
                        return "Nothing matches";
                    if (pane.inTrash)
                        return "The trash is empty";
                    if (pane.picker && dir.total > 0)
                        return pane.picker.foldersOnly ? "No folders in it" : "Nothing to pick · " + dir.total + " not shown";
                    return dir.total > 0 ? "Empty but for " + dir.total + " hidden" : "Empty";
                }
            }
        }

        // What is dragged lands here. On a folder's row, of this pane's own
        // too: moved into it, or copied with Ctrl. Elsewhere, from the other
        // pane: copied into the folder shown, or moved with Shift.
        DropArea {
            id: drops

            // where the drag is over it, and what carries it (the ghost)
            property point at: Qt.point(0, 0)
            property var carrier: null
            // the folder it is on that would take it, or ""
            property string into: ""
            // on a folder that would not: one of those carried, one inside
            // them, or the one they are in already
            property bool refused: false
            readonly property bool fromOther: containsDrag && !!carrier && carrier.from !== pane

            objectName: "filesDrops"
            function aim(): void {
                if (!carrier)
                    return;
                const over = pane.rowAt(pane.indexAtPoint(at.x, at.y));
                const paths = carrier.paths;
                refused = !!over && (paths.some(p => over.path === p || over.path.startsWith(p + "/")) || (over.dir && paths.every(p => Files.dirOf(p) === over.path)));
                into = over && over.dir && !refused ? over.path : "";
                carrier.into = into;
            }
            function leave(): void {
                if (carrier)
                    carrier.into = "";
                carrier = null;
                into = "";
                refused = false;
            }

            anchors.fill: parent
            keys: ["crit-files"]
            onEntered: drag => {
                if (pane.inTrash) {
                    drag.accepted = false;
                    return;
                }
                carrier = drag.source;
                at = Qt.point(drag.x, drag.y);
                aim();
            }
            onPositionChanged: drag => {
                at = Qt.point(drag.x, drag.y);
                aim();
            }
            onExited: leave()
            onDropped: drop => {
                const src = drop.source;
                at = Qt.point(drop.x, drop.y);
                aim();
                const dest = into, no = refused;
                leave();
                if (!src || no || (dest === "" && (src.from === pane || pane.finding)))
                    return;
                Files.transfer(src.paths, dest || pane.path, dest !== "" ? !src.copy : src.move);
                // (a short click, not the stroke of something on rods)
                Sounds.play(Sounds.pick("files-drop", "tab"));
                drop.accept(Qt.CopyAction);
            }

            Rectangle {
                anchors.fill: parent
                visible: drops.fromOther && drops.into === "" && !drops.refused && !pane.finding
                color: Colours.alpha(Colours.coolant, 0.08)
                border.color: Colours.coolant
                border.width: 1
            }
        }
    }

    // what a drag carries: the picked paths, under the pointer, from when
    // the mouse has pulled far enough until the button is let go (the other
    // pane's and the places' DropAreas take it)
    property bool dragOn: false
    Item {
        id: ghost

        property var paths: []
        // Shift held as it is let go: move, where a drop would copy
        readonly property bool move: (mouseDrag.mods & Qt.ShiftModifier) !== 0
        // and Ctrl: copy, where a drop would move
        readonly property bool copy: (mouseDrag.mods & Qt.ControlModifier) !== 0
        // the folder's row it is over (set by the DropArea there), or ""
        property string into: ""
        readonly property Item from: pane
        // (beside the pointer: the row it is over is to be read)
        readonly property real off: Tokens.t(14)

        function place(p: point): void {
            x = stack.x + p.x + off;
            y = stack.y + p.y + off;
        }

        // (over the path bar too: a folder of the path takes it)
        z: 40
        width: Math.max(Tokens.t(200), ghostTxt.implicitWidth + Tokens.t(20))
        height: Tokens.t(26)
        visible: pane.dragOn
        Drag.active: pane.dragOn
        Drag.keys: ["crit-files"]
        Drag.hotSpot.x: -off
        Drag.hotSpot.y: -off

        CutBox {
            anchors.fill: parent
            tl: Tokens.t(5)
            br: Tokens.t(5)
            color: Colours.alpha(Colours.crust, 0.9)
            borderColor: Colours.coolant
        }
        Txt {
            id: ghostTxt

            readonly property string many: ghost.paths.length === 1 ? "1 item" : ghost.paths.length + " items"

            anchors.centerIn: parent
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.coolant
            text: ghost.into !== "" ? (ghost.copy ? "Copies " + many : "Moves " + many + " · Ctrl copies") : ghost.move ? "Moves " + many : many + " · Shift moves"
        }
    }

    // the search inside files, over the list and its heads
    FileHits {
        id: hits

        x: stack.x
        y: heads.y
        width: stack.width
        height: stack.y + stack.height - y
        z: 20
        visible: pane.inside
        on: pane.inside
        pane: pane
    }

    // ---- the foot: what is here, what is picked, the room left ---------------
    Item {
        id: foot

        anchors.bottom: parent.bottom
        x: Tokens.t(8)
        width: parent.width - Tokens.t(16)
        height: Tokens.t(24)

        Txt {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - room.width - Tokens.t(12)
            elide: Text.ElideRight
            label: true
            font.pixelSize: Tokens.font.tiny
            color: pane.ranging || pane.actions.pending !== "" ? Colours.coolant : Colours.displayLabel
            text: {
                const parts = [];
                if (pane.active && pane.actions.pending !== "")
                    parts.push(pane.actions.pending + "…");
                if (pane.ranging)
                    parts.push("range · Esc ends");
                if (pane.inside)
                    parts.push("inside files · Esc ends");
                else
                    parts.push(pane.finding ? pane.count + " found" + (pane.searching ? " · searching · Esc stops" : "") : pane.count + (pane.count === 1 ? " item" : " items"));
                if (pane.nChosen > 0) {
                    let s = pane.nChosen + " picked";
                    if (pane.sum.files > 0)
                        s += " · " + pane.size(pane.sum.bytes);
                    if (pane.sum.folders > 0)
                        s += " + " + pane.sum.folders + (pane.sum.folders === 1 ? " folder" : " folders");
                    parts.push(s);
                }
                if (pane.showHidden && !pane.inTrash)
                    parts.push("hidden shown");
                if (dir.working && dir.status === "ready")
                    parts.push("reading");
                return parts.join("  ·  ");
            }
        }
        Txt {
            id: room

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: !pane.inTrash && dir.spaceTotal > 0
            label: true
            font.pixelSize: Tokens.font.tiny
            color: dir.spaceTotal > 0 && dir.spaceFree / dir.spaceTotal < 0.05 ? Colours.hazard : Colours.displayLabel
            text: pane.size(dir.spaceFree) + " free of " + pane.size(dir.spaceTotal)
        }
    }

    // A press anywhere in the pane (beside the path, on a head, at the foot)
    // gives it the keys, whatever else that press does. This lies over it all
    // and only looks on: what is under it is pressed as if it were not here.
    Item {
        anchors.fill: parent
        z: 50

        PointHandler {
            enabled: !pane.picker
            acceptedButtons: Qt.AllButtons
            onActiveChanged: if (active) {
                pane.takeKeys();
                pane.used();
            }
        }
    }
    FocusEdge {
        z: 50
        on: pane.lit
        tone: Colours.displayCoolant
    }
}
