// modules/editor/FileTree.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Qt.labs.folderlistmodel
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.files
import qs.modules.settings
import "VimKeys.js" as VimKeys

// The editor's file tree: the project folder (Procedures.root) down the
// left, folders opened in place. Fuel handling's own ways with files
// (services/Files): its jobs rename, make, trash and delete, its clipboard
// copies and moves, and a drag carries the same `crit-files` it does, so
// files go between this tree and Fuel handling's panes either way.
//
// Each open folder is read and watched by a FolderListModel of its own
// (made while it is open, and only then); the rows are those, flattened
// with their depth, and the view's own list is brought up to them row by
// row when one changes, so the rows that stay keep their items, the view
// its place and the keys their file.
//
// A click puts the keys' row (the cyan frame) on a row; a double click, or
// a click with editor.treeSingleClick, opens a file or opens and shuts a
// folder, and a click on a folder's chevron does that either way. The keys
// at the head's right shut every folder at once and go up a folder, a
// click on the folder's name there types another (Ctrl+L), and one on the
// icon before the name picks another in the file picker. A right
// click, the Menu key or Shift+F10 opens the menu (TreeMenu.qml). Names
// longer than the tree is wide are cut off at its edge, and it scrolls
// sideways to them: two fingers, a wheel with Shift, or the bar under it.
//
// In a workspace (Procedures) each of its folders is a root, a row of its
// own that opens and shuts, the one worked in lit; the head has the
// workspace's name, a folder typed there is added to it, and its last key
// picks one. A root's own folder is not renamed, moved or deleted from
// here: the menu takes it out of the workspace.
//
// Keys: arrows (Right opens a folder, Left shuts it or goes to its
// parent), Enter opens a file or a folder, Space picks, F2 renames, Ctrl+N
// a new file and Ctrl+Shift+N a new folder (in the folder the keys are on),
// Delete to the trash and Shift+Delete for good (held), Ctrl+C/X/V,
// Ctrl+Shift+C copies the path, Ctrl+H dot files, Ctrl+L the path. The others
// go on to the editor.
//
// With editor.vim, Vim's keys besides (VimKeys.treeKeys; counts work): j k
// down and up, h shuts a folder or goes to its parent, l, Enter and o do
// what a double click does (a folder opens or shuts, a file opens), gg G
// the ends, Ctrl+D
// Ctrl+U half a page, Ctrl+F Ctrl+B a page, / finds a name (n N the next
// and the one before), a a new file, A a new folder, r renames, dd deletes
// (asking), D to the trash, yy copies, x cuts, p pastes, zo zc za open,
// shut or flip a folder, zM shuts them all, - and u up a folder, R reads
// it all again, . or gh the dot files, Space picks, q or Ctrl+W L back to
// the text, Ctrl+W J the vty.
FocusScope {
    id: tree

    required property Item pane
    property string root: Files.home
    // a workspace's folders, each a root; null for the one root
    property var roots: null
    readonly property bool many: roots !== null
    property bool showHidden: Config.editor.hidden
    // a click opens (editor.treeSingleClick); otherwise it picks the row and
    // a double click opens, as in Fuel handling
    readonly property bool singleClick: Config.editor.treeSingleClick
    readonly property var ignore: Config.editor.ignore
    // editor.treeFontSize at the text size, and the rest of a row (its
    // height, its icons, the steps of its depth) as much larger or smaller
    // than it is by default
    readonly property int namePx: Tokens.font.px(Math.max(6, Math.min(40, Config.editor.treeFontSize)))
    readonly property real grown: namePx / Tokens.font.small
    readonly property real rowHeight: Math.max(sized(26), named.implicitHeight + Tokens.t(6))
    function sized(n: real): real {
        return grown === 1 ? Tokens.t(n) : Math.round(Tokens.t(n) * grown);
    }
    function sizedIcon(n: real): int {
        return grown === 1 ? Tokens.ti(n) : Math.round(Tokens.ti(n) * grown);
    }
    // the folders open, as a set of paths
    property var expanded: ({})
    // the paths picked, as a set; `current` is the row the keys are on
    property var chosen: ({})
    property int current: 0
    // the file in the editor, lit in the tree
    property string active: ""
    // the files with unsaved edits, as a set
    property var dirty: ({})
    readonly property var picked: {
        const p = Object.keys(chosen);
        if (p.length > 0)
            return p;
        const r = rows[current];
        return r ? [r.path] : [];
    }
    // where a new file or folder goes: the folder the keys are on, or the
    // folder of the file they are on
    readonly property string here: {
        const r = rows[current];
        return !r ? root : r.dir ? r.path : r.path.slice(0, r.path.lastIndexOf("/")) || "/";
    }

    // the vim keys: what is being typed, and the name being looked for
    // (/, then n and N)
    property var vimKeys: ({
            keys: []
        })
    property string vimPending: ""
    property string seek: ""

    signal openFile(string path)
    // the editor's prompts: "rename", "newfile", "mkdir", "delete"
    signal ask(string what, var paths)

    // the rows themselves have the keys, not a field in the head
    readonly property bool listFocus: view.activeFocus
    // something is half typed here: a path, a name looked for, a vim command
    // (`focus`: it is so while the window is without the keys as well)
    readonly property bool typing: pathField.focus || seekField.focus || (view.focus && vimPending !== "")
    // (for the rig: a popup is not under the tree, so root.find misses it)
    readonly property alias menu: menu

    function focusView(): void {
        view.forceActiveFocus();
    }
    // The keys back to a field in the head, which hid as it lost them (what
    // was typed is still in it). False: it is neither of them.
    function resume(item: var): bool {
        if (item !== pathField && item !== seekField)
            return false;
        item.visible = true;
        item.forceActiveFocus();
        return true;
    }
    function url(p: string): string {
        return "file://" + p.split("/").map(encodeURIComponent).join("/");
    }
    function base(p: string): string {
        return p.slice(p.lastIndexOf("/") + 1);
    }

    // ---- the folders read ----------------------------------------------------
    // whether a path is one of the workspace's own folders, and if so says
    // that it is not to be renamed, moved or deleted
    function isRoot(path: string): bool {
        return many && roots.includes(path);
    }
    function kept(paths: var): bool {
        const top = paths.find(p => isRoot(p));
        if (top !== undefined)
            Toasts.show(base(top) + " is a folder of the workspace", "The menu takes it out of the workspace; the folder itself is left alone here", "workspaces", "info", 4000, Procedures.toastFrom);
        return top !== undefined;
    }
    // the root a path is under
    function rootOf(path: string): string {
        return (many ? roots : [root]).find(r => path === r || path.startsWith(r === "/" ? "/" : r + "/")) ?? "";
    }
    // the root (of a workspace, each one open), and every open folder whose
    // folders above are open too
    readonly property var dirs: {
        const out = many ? roots.filter(r => expanded[r] === true) : [root];
        const keys = Object.keys(expanded).filter(d => !out.includes(d) && out.some(r => d.startsWith(r === "/" ? "/" : r + "/"))).sort();
        for (const d of keys) {
            const up = d.slice(0, d.lastIndexOf("/")) || "/";
            if (out.includes(up))
                out.push(d);
        }
        return out;
    }
    // each read folder's FolderListModel, by its path. They are kept by
    // hand, not by an Instantiator over `dirs`: that made every one of them
    // again (and read every folder again, the tree empty meanwhile)
    // whenever a folder opened or a file did.
    property var models: ({})
    // counts the times the rows were made again (the lists reading `reading`
    // follow it)
    property int rev: 0
    // the rows as they are, [{name, path, dir, depth, open, suffix}]; the
    // view shows `rowModel`, which is brought up to them row by row
    property var rows: []
    readonly property bool reading: {
        const _ = rev;
        const m = models[root];
        return !many && (!m || m.status === FolderListModel.Loading);
    }
    // a path to show once its row is there
    property string revealing: ""
    // the row the keys are on, by its path: it stays on its file when rows
    // come and go above it
    property string currentPath: ""

    onCurrentChanged: currentPath = rows[current]?.path ?? ""
    onDirsChanged: readDirs()
    onExpandedChanged: bump()
    onIgnoreChanged: bump()
    Component.onCompleted: readDirs()

    // the rows made again, once, after whatever changed has settled
    function bump(): void {
        Qt.callLater(tree.rebuild);
    }
    // a model for each folder in `dirs` that has none, and the others' gone
    function readDirs(): void {
        const want = {};
        for (const d of dirs)
            want[d] = true;
        const m = Object.assign({}, models);
        let changed = false;
        for (const d in m) {
            if (!want[d]) {
                m[d].destroy();
                delete m[d];
                changed = true;
            }
        }
        for (const d of dirs) {
            if (!m[d]) {
                m[d] = folderMaker.createObject(tree, {
                    dir: d
                });
                changed = true;
            }
        }
        if (changed) {
            models = m;
            bump();
        }
    }
    function rebuild(): void {
        const out = [];
        const walk = (dir, depth) => {
            const m = models[dir];
            if (!m)
                return;
            for (let i = 0; i < m.count; i++) {
                const name = m.get(i, "fileName");
                if (ignore.includes(name))
                    continue;
                const path = m.get(i, "filePath");
                const isDir = m.get(i, "fileIsDir");
                const open = isDir && expanded[path] === true;
                out.push({
                    name: name,
                    path: path,
                    dir: isDir,
                    depth: depth,
                    open: open,
                    suffix: m.get(i, "fileSuffix").toLowerCase()
                });
                if (open && depth < 40)
                    walk(path, depth + 1);
            }
        };
        if (!many)
            walk(root, 0);
        for (const r of many ? roots : []) {
            const open = expanded[r] === true;
            out.push({
                name: base(r) || "/",
                path: r,
                dir: true,
                depth: 0,
                open: open,
                suffix: ""
            });
            if (open)
                walk(r, 1);
        }
        rev++;

        // the view's rows brought up to these: the ones that stay are left
        // alone (their items too, so nothing blinks and the view stays
        // where it was scrolled to), the gone taken out, the new put in
        const have = {};
        for (const r of out)
            have[r.path] = true;
        // (the rows already there: only those are looked for further down,
        // so a big folder opening is no scan per new row)
        const had = {};
        for (let i = rowModel.count - 1; i >= 0; i--) {
            const path = rowModel.get(i).path;
            if (!have[path])
                rowModel.remove(i);
            else
                had[path] = true;
        }
        for (let i = 0; i < out.length; i++) {
            const r = out[i];
            const old = i < rowModel.count ? rowModel.get(i) : null;
            if (old && old.path === r.path) {
                if (old.name !== r.name || old.dir !== r.dir || old.depth !== r.depth || old.open !== r.open || old.suffix !== r.suffix)
                    rowModel.set(i, r);
                continue;
            }
            // further down (the order changed): brought up
            let j = -1;
            for (let k = i + 1; had[r.path] && k < rowModel.count; k++)
                if (rowModel.get(k).path === r.path) {
                    j = k;
                    break;
                }
            if (j >= 0) {
                rowModel.move(j, i, 1);
                rowModel.set(i, r);
            } else
                rowModel.insert(i, r);
        }
        if (rowModel.count > out.length)
            rowModel.remove(out.length, rowModel.count - out.length);

        const was = currentPath;
        rows = out;
        // the keys stay on their file; one that went leaves them where it was
        const at = was === "" ? -1 : out.findIndex(r => r.path === was);
        if (at >= 0)
            current = at;
        else if (current >= out.length)
            current = Math.max(0, out.length - 1);
        currentPath = out[current]?.path ?? "";
        if (revealing !== "") {
            const i = out.findIndex(r => r.path === revealing);
            if (i >= 0) {
                revealing = "";
                setCurrent(i);
            }
        }
        // what was picked and is gone is no longer picked
        let dropped = false;
        const c = {};
        for (const p in chosen)
            if (have[p])
                c[p] = true;
            else
                dropped = true;
        if (dropped)
            chosen = c;
    }

    Component {
        id: folderMaker

        FolderListModel {
            property string dir

            folder: tree.url(dir)
            showHidden: tree.showHidden
            showDirsFirst: true
            showDotAndDotDot: false
            caseSensitive: false
            sortCaseSensitive: false
            // the folder's watcher: files made, gone, or renamed (a rename
            // keeps the count, and only says the rows' data changed)
            onCountChanged: tree.bump()
            onStatusChanged: tree.bump()
            onDataChanged: tree.bump()
            onModelReset: tree.bump()
        }
    }
    ListModel {
        id: rowModel
    }

    // (in a workspace the root moves with the file shown, and the rows stay)
    onRootChanged: if (!many)
        forget()
    onRootsChanged: bump()
    onManyChanged: forget()
    function forget(): void {
        chosen = {};
        current = 0;
        currentPath = "";
        revealing = "";
    }

    // the folders down to `path` opened, and its row made the current one
    function reveal(path: string): void {
        const top = path ? rootOf(path) : "";
        if (top === "" || top === path)
            return;
        const e = Object.assign({}, expanded);
        let opened = false;
        if (many && !e[top]) {
            e[top] = true;
            opened = true;
        }
        let d = path.slice(0, path.lastIndexOf("/"));
        while (d.length > top.length) {
            if (!e[d]) {
                e[d] = true;
                opened = true;
            }
            d = d.slice(0, d.lastIndexOf("/"));
        }
        // only when a folder has to open: every change of `expanded` has the
        // rows gone over again
        if (opened)
            expanded = e;
        const i = rows.findIndex(r => r.path === path);
        if (i >= 0 && !opened)
            setCurrent(i);
        else
            revealing = path;
    }
    function toggleDir(path: string): void {
        const e = Object.assign({}, expanded);
        if (e[path])
            delete e[path];
        else
            e[path] = true;
        expanded = e;
        Sounds.play(e[path] ? Sounds.pick("open-folder", "tick") : "tick");
    }
    // every folder shut, those inside others too: the keys go to the folder
    // at the top that their row was in, in view
    function foldAll(): void {
        const r = rows[current];
        if (r && many)
            revealing = rootOf(r.path);
        else if (r) {
            const top = root === "/" ? "/" : root + "/";
            revealing = top + r.path.slice(top.length).split("/")[0];
        }
        expanded = {};
    }
    function setCurrent(i: int): void {
        current = Math.max(0, Math.min(rows.length - 1, i));
        view.positionViewAtIndex(current, ListView.Contain);
        // and sideways, but only to a row whose name starts out of sight: a
        // long name's end is no reason to move the others about
        const starts = sized(14) * (rows[current]?.depth ?? 0);
        if (starts < view.contentX || starts > view.contentX + view.width - Tokens.t(90))
            view.contentX = Math.max(0, Math.min(starts, view.contentWidth - view.width));
    }

    // ---- as wide as its widest row ---------------------------------------------
    // where a name starts, and what is right of it: room for the dot of
    // unsaved edits
    function nameX(depth: int): real {
        return sized(14) * depth + sized(22) + Tokens.t(6) + glyphs.width;
    }
    readonly property real afterName: Tokens.t(21)
    // (a name is measured only if it could be the widest: in a face of one
    // width that is a few of them, however many rows there are)
    readonly property real widest: {
        fm.font;
        const letter = Math.max(fm.advanceWidth("W"), fm.advanceWidth("@"));
        let w = 0;
        for (const r of rows) {
            const x = nameX(r.depth);
            if (x + r.name.length * letter > w || !/^[ -~]*$/.test(r.name))
                w = Math.max(w, x + fm.advanceWidth(r.name));
        }
        return Math.ceil(w + afterName);
    }
    FontMetrics {
        id: fm

        font: named.font
    }
    // (a row's own name and glyph, for the face and the width)
    Txt {
        id: named

        visible: false
        text: "Ag"
        font.pixelSize: tree.namePx
    }
    Icon {
        id: glyphs

        visible: false
        text: "folder"
        size: tree.sizedIcon(15)
    }
    function toggle(p: string): void {
        const c = Object.assign({}, chosen);
        if (c[p])
            delete c[p];
        else
            c[p] = true;
        chosen = c;
    }
    function span(i: int): void {
        const c = Object.assign({}, chosen);
        for (let k = Math.min(i, current); k <= Math.max(i, current); k++)
            c[rows[k].path] = true;
        chosen = c;
    }
    function isDir(path: string): bool {
        return rows.find(r => r.path === path)?.dir === true;
    }
    // onto the clipboard, a line each; relative: to the project folder
    function copyPaths(paths: var, relative: bool): void {
        const text = paths.map(p => {
            const at = rootOf(p);
            const top = at === "/" ? "/" : at + "/";
            return relative && at !== "" && p.startsWith(top) ? p.slice(top.length) : p;
        }).join("\n");
        pane.copyText(text);
        Toasts.show(paths.length > 1 ? "Paths copied" : "Path copied", text.split("\n")[0] + (paths.length > 1 ? " · and " + (paths.length - 1) + " more" : ""), "link", "info", 2500, Procedures.toastFrom);
    }
    // The menu, at a place in `item`: for the row there (-1: the project
    // folder), and for all that is picked if the row is among it, as it is
    // then left picked; else the row alone is.
    function menuAt(i: int, item: Item, x: real, y: real): void {
        const r = rows[i] ?? null;
        if (!r)
            chosen = {};
        else if (!chosen[r.path]) {
            chosen = {};
            current = i;
        } else
            current = i;
        const p = item.mapToItem(tree, x, y);
        menu.show(r, r ? picked : [], p.x, p.y);
    }
    function openRow(r: var): void {
        if (!r)
            return;
        if (r.dir)
            toggleDir(r.path);
        else {
            Sounds.play("tick");
            openFile(r.path);
        }
    }
    function up(): void {
        if (root !== "/" && !many) {
            Procedures.root = root.slice(0, root.lastIndexOf("/")) || "/";
            Procedures.rootChosen = true;
        }
    }

    // ---- the vim keys ------------------------------------------------------------
    // a key through VimKeys.treeKeys: true when it was one of them (or the
    // start of one)
    function vimKey(e: var): bool {
        const name = VimKeys.keyName(Qt, e);
        if (name === "")
            return false;
        const r = VimKeys.treeKeys(vimKeys, name);
        vimPending = vimKeys.keys.join("");
        if (r === "more")
            return true;
        if (r === null)
            return false;
        return vimRun(r.command, r.count, r.had);
    }
    function vimRun(command: string, n: int, had: bool): bool {
        const r = rows[current];
        const page = Math.max(1, Math.floor(view.height / rowHeight) - 1);
        switch (command) {
        case "down":
            setCurrent(current + n);
            break;
        case "up":
            setCurrent(current - n);
            break;
        case "collapse":
            if (r?.dir && r.open)
                toggleDir(r.path);
            else
                toParent();
            break;
        case "open":
            // (as a double click: a folder opens or shuts, a file opens)
            openRow(r);
            break;
        case "into":
            if (r?.dir && r.open)
                setCurrent(current + 1);
            else
                openRow(r);
            break;
        case "first":
            setCurrent(had ? n - 1 : 0);
            break;
        case "last":
            setCurrent(had ? n - 1 : rows.length - 1);
            break;
        case "halfDown":
            setCurrent(current + Math.max(1, Math.floor(page / 2)));
            break;
        case "halfUp":
            setCurrent(current - Math.max(1, Math.floor(page / 2)));
            break;
        case "pageDown":
            setCurrent(current + page);
            break;
        case "pageUp":
            setCurrent(current - page);
            break;
        case "filter":
            seekField.text = "";
            seekField.from = current;
            seekField.visible = true;
            seekField.forceActiveFocus();
            break;
        case "next":
        case "previous":
            if (seek === "")
                return true;
            for (let k = 0; k < n; k++)
                seekFrom(command === "next" ? current + 1 : current - 1, command === "previous");
            break;
        case "newFile":
            ask("newfile", [here]);
            break;
        case "newFolder":
            ask("mkdir", [here]);
            break;
        case "rename":
            if (picked.length === 1 && !kept(picked))
                ask("rename", picked);
            break;
        case "delete":
            if (picked.length > 0 && !kept(picked))
                ask("delete", picked);
            break;
        case "trash":
            if (picked.length > 0 && !kept(picked))
                Files.trash(picked);
            break;
        case "copy":
        case "cut":
            if (picked.length > 0 && !(command === "cut" && kept(picked))) {
                Files.copy(picked, command === "cut");
                Sounds.play("tick");
            }
            break;
        case "paste":
            Files.paste(here);
            break;
        case "fold":
            if (r?.dir && r.open)
                toggleDir(r.path);
            else if (r && r.depth > 0) {
                toParent();
                const p = rows[current];
                if (p?.dir && p.open)
                    toggleDir(p.path);
            }
            break;
        case "unfold":
            if (r?.dir && !r.open)
                toggleDir(r.path);
            break;
        case "toggleFold":
            if (r?.dir)
                toggleDir(r.path);
            break;
        case "foldAll":
            foldAll();
            Sounds.play("tick");
            break;
        case "parent":
            up();
            break;
        case "refresh":
            refresh();
            break;
        case "text":
            if (pane.buffer || pane.term)
                pane.focusEditor();
            break;
        case "term":
            pane.vimAction(pane.buffer, "focusTerm", null);
            break;
        case "hidden":
            showHidden = !showHidden;
            Sounds.play("tick");
            break;
        case "choose":
            if (r) {
                toggle(r.path);
                setCurrent(current + 1);
            }
            break;
        case "escape":
            if (Object.keys(chosen).length > 0)
                chosen = {};
            else if (seek !== "")
                seek = "";
            else
                return false;
            break;
        }
        return true;
    }
    function toParent(): void {
        const r = rows[current];
        if (r && r.depth > 0) {
            const up = r.path.slice(0, r.path.lastIndexOf("/"));
            setCurrent(rows.findIndex(x => x.path === up));
        }
    }
    // the next row from i (back: the one before) whose name has `seek` in
    // it, round the ends; false when none has
    function seekFrom(i: int, back: bool): bool {
        const q = seek.toLowerCase();
        const n = rows.length;
        for (let k = 0; k < n; k++) {
            const at = ((back ? i - k : i + k) % n + n) % n;
            if (rows[at].name.toLowerCase().includes(q)) {
                setCurrent(at);
                return true;
            }
        }
        return false;
    }
    // every open folder read again
    function refresh(): void {
        for (const d in models)
            models[d].destroy();
        models = {};
        readDirs();
        Sounds.play("tick");
    }

    function keys(e: var): bool {
        // the menu, at the keys' row (ahead of Vim, which takes every key)
        if (e.key === Qt.Key_Menu || e.key === Qt.Key_F10 && e.modifiers === Qt.ShiftModifier) {
            const on = view.itemAtIndex(current);
            menuAt(on ? current : -1, on ?? view, Tokens.t(40), on ? on.height : 0);
            return true;
        }
        if (Config.editor.vim && vimKey(e))
            return true;
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        const alt = (e.modifiers & Qt.AltModifier) !== 0;
        const k = e.key;
        const r = rows[current];
        if (alt)
            return false;
        if (k === Qt.Key_Down || k === Qt.Key_Up) {
            const was = current;
            setCurrent(current + (k === Qt.Key_Down ? 1 : -1));
            if (shift && rows[was]) {
                const c = Object.assign({}, chosen);
                c[rows[was].path] = true;
                c[rows[current].path] = true;
                chosen = c;
            }
        } else if (k === Qt.Key_PageDown && !ctrl)
            setCurrent(current + Math.max(1, Math.floor(view.height / rowHeight) - 1));
        else if (k === Qt.Key_PageUp && !ctrl)
            setCurrent(current - Math.max(1, Math.floor(view.height / rowHeight) - 1));
        else if (k === Qt.Key_Home && !ctrl)
            setCurrent(0);
        else if (k === Qt.Key_End && !ctrl)
            setCurrent(rows.length - 1);
        else if (k === Qt.Key_Right && !ctrl) {
            if (r?.dir && !r.open)
                toggleDir(r.path);
            else if (r?.dir)
                setCurrent(current + 1);
        } else if (k === Qt.Key_Left && !ctrl) {
            if (r?.dir && r.open)
                toggleDir(r.path);
            else if (r && r.depth > 0) {
                const up = r.path.slice(0, r.path.lastIndexOf("/"));
                setCurrent(rows.findIndex(x => x.path === up));
            }
        } else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !ctrl)
            openRow(r);
        else if (k === Qt.Key_Space && !ctrl && r) {
            toggle(r.path);
            setCurrent(current + 1);
        } else if (k === Qt.Key_F2 && picked.length === 1) {
            if (!kept(picked))
                ask("rename", picked);
        } else if (ctrl && shift && k === Qt.Key_N)
            ask("mkdir", [here]);
        else if (ctrl && k === Qt.Key_N)
            ask("newfile", [here]);
        else if (k === Qt.Key_Delete && picked.length > 0) {
            if (kept(picked))
                return true;
            if (shift)
                ask("delete", picked);
            else
                Files.trash(picked);
        } else if (ctrl && !shift && (k === Qt.Key_C || k === Qt.Key_X) && picked.length > 0) {
            if (k === Qt.Key_X && kept(picked))
                return true;
            Files.copy(picked, k === Qt.Key_X);
            Sounds.play("tick");
        } else if (ctrl && shift && k === Qt.Key_C && picked.length > 0)
            copyPaths(picked, false);
        else if (ctrl && !shift && k === Qt.Key_V)
            Files.paste(here);
        else if (ctrl && !shift && k === Qt.Key_H) {
            showHidden = !showHidden;
            Sounds.play("tick");
        } else if (ctrl && !shift && k === Qt.Key_L) {
            typePath();
        } else if (k === Qt.Key_Escape && Object.keys(chosen).length > 0)
            chosen = {};
        else
            return false;
        return true;
    }

    // ---- the head: the folder's name, up a level ---------------------------
    // the name a field, with the whole path in it to type over
    function typePath(): void {
        pathField.fault = "";
        completer.reset();
        pathField.text = many ? "" : Procedures.tilde(root);
        pathField.visible = true;
        pathField.forceActiveFocus();
        pathField.selectAll();
    }
    // a path as typed: ~, from the project folder without a / before it, and
    // its . and .. gone through
    function typed(text: string): string {
        let p = Procedures.expand(text);
        if (!p.startsWith("/"))
            p = (root === "/" ? "" : root) + "/" + p;
        const out = [];
        for (const part of p.split("/")) {
            if (part === "..")
                out.pop();
            else if (part !== "" && part !== ".")
                out.push(part);
        }
        return "/" + out.join("/");
    }
    Item {
        id: head

        // (what is under the path typed lies over the rows)
        z: 1
        width: parent.width
        height: Math.max(Tokens.t(30), rootName.implicitHeight + Tokens.t(8))

        Icon {
            id: rootGlyph

            x: Tokens.t(6)
            anchors.verticalCenter: parent.verticalCenter
            text: tree.many ? "workspaces" : "folder_open"
            fill: 1
            size: tree.sizedIcon(15)
            // (the tree stands on the glass: the glass's own colours, which
            // read on it in a light scheme too, where the plate's are dark)
            color: rootPick.containsMouse ? Colours.displayBright : tree.many ? Colours.displayCoolant : Colours.displayHazard
        }
        // the icon is a key: the file picker asks which folder the tree is
        // to show (the name beside it is typed over, as it was)
        MouseArea {
            id: rootPick

            // (for the rig)
            readonly property alias tip: pickTip

            objectName: "treeRootPick"
            width: rootGlyph.x + rootGlyph.width + Tokens.t(3)
            height: parent.height
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Sounds.play("tick");
                if (tree.many)
                    tree.pane.pickFolder();
                else
                    tree.pane.pickOpen(true, tree.root);
            }

            SetTip {
                id: pickTip

                // (outside the zoom, as the menus: EditorPane)
                scale: Zoom.factor("editor")
                transformOrigin: Item.TopLeft
                want: rootPick.containsMouse
                text: tree.many ? "Click to pick a folder to add" : "Click to pick another folder"
            }
        }
        Txt {
            id: rootName

            visible: !pathField.visible && !seekField.visible
            anchors.left: rootGlyph.right
            anchors.leftMargin: Tokens.t(6)
            anchors.right: foldKey.left
            anchors.rightMargin: Tokens.t(6)
            anchors.verticalCenter: parent.verticalCenter
            text: tree.many ? Procedures.workspaceName : tree.root === "/" ? "/" : tree.base(tree.root)
            elide: Text.ElideMiddle
            font.pixelSize: tree.namePx
            font.weight: Font.Bold
            color: Colours.displayBright
        }
        MouseArea {
            id: rootHit

            objectName: "treeRoot"
            anchors.left: rootPick.right
            anchors.right: foldKey.left
            height: parent.height
            visible: rootName.visible
            hoverEnabled: true
            cursorShape: Qt.IBeamCursor
            onClicked: {
                Sounds.play("tick");
                tree.typePath();
            }

            SetTip {
                // (outside the zoom, as the menus: EditorPane)
                scale: Zoom.factor("editor")
                transformOrigin: Item.TopLeft
                want: rootHit.containsMouse
                text: tree.many ? Procedures.tilde(Procedures.workspace) + "\nClick to type a folder to add (Ctrl+L)" : Procedures.tilde(tree.root) + "\nClick to type another folder (Ctrl+L)"
            }
        }
        // (over the keys beside it: a path is long, and the tree narrow)
        SetField {
            id: pathField

            // why the path typed will not do
            property string fault: ""

            objectName: "treePath"
            visible: false
            z: 1
            anchors.left: rootGlyph.right
            anchors.leftMargin: Tokens.t(6)
            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(4)
            anchors.verticalCenter: parent.verticalCenter
            scratch: true
            hint: tree.many ? "A folder to add · Tab completes" : "A folder · Tab completes"
            function go(): void {
                if (text.trim() === "") {
                    leave();
                    return;
                }
                const p = tree.typed(text);
                // one that isn't there stays in the field, to be put right
                if (!CodeFiles.probe(p).exists) {
                    fault = "No such folder";
                    return;
                }
                leave();
                if (tree.many && CodeFiles.probe(p).dir)
                    tree.pane.addFolder(p);
                else if (p !== tree.root)
                    Procedures.open(p, -1, 0);
            }
            function leave(): void {
                visible = false;
                tree.focusView();
            }

            onActiveFocusChanged: if (!activeFocus)
                visible = false
            onTextEdited: {
                fault = "";
                completer.reset();
            }
            Keys.onReturnPressed: go()
            Keys.onEnterPressed: go()
            Keys.onTabPressed: {
                fault = "";
                completer.next();
            }
            Keys.onEscapePressed: leave()

            PathCompleter {
                id: completer

                field: pathField
            }
            Rectangle {
                visible: pathField.fault !== ""
                anchors.fill: parent
                color: "transparent"
                border.width: 1
                border.color: Colours.accent
            }
        }
        // (over the rows)
        Rectangle {
            objectName: "treePathFault"
            visible: pathField.visible && pathField.fault !== ""
            x: pathField.x
            y: head.height
            width: faultText.implicitWidth + Tokens.t(16)
            height: faultText.implicitHeight + Tokens.t(8)
            color: Colours.crust
            border.width: 1
            border.color: Colours.accent

            Txt {
                id: faultText

                anchors.centerIn: parent
                text: pathField.fault
                color: Colours.accent
                font.pixelSize: Tokens.font.tiny
            }
        }
        // the vim keys' /: a name to find, found as it is typed
        SetField {
            id: seekField

            // the row the search started from (Escape goes back to it)
            property int from: 0

            objectName: "treeSeek"
            visible: false
            anchors.left: rootGlyph.right
            anchors.leftMargin: Tokens.t(6)
            anchors.right: foldKey.left
            anchors.rightMargin: Tokens.t(6)
            anchors.verticalCenter: parent.verticalCenter
            scratch: true
            hint: "/ a name"
            onTextChanged: if (visible) {
                tree.seek = text;
                if (text !== "" && !tree.seekFrom(from, false))
                    tree.setCurrent(from);
            }
            onActiveFocusChanged: if (!activeFocus)
                visible = false
            Keys.onReturnPressed: {
                visible = false;
                tree.focusView();
            }
            Keys.onEnterPressed: {
                visible = false;
                tree.focusView();
            }
            Keys.onEscapePressed: {
                tree.seek = "";
                tree.setCurrent(from);
                visible = false;
                tree.focusView();
            }
        }
        Txt {
            anchors.right: foldKey.left
            anchors.rightMargin: Tokens.t(6)
            anchors.verticalCenter: parent.verticalCenter
            visible: tree.vimPending !== ""
            text: tree.vimPending
            color: Colours.displayHazard
            font.pixelSize: Tokens.font.tiny
        }
        SetButton {
            id: foldKey

            objectName: "treeFoldAll"
            anchors.right: upKey.left
            anchors.rightMargin: Tokens.t(4)
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: Tokens.t(30)
            glyph: "unfold_less"
            text: ""
            tip: "Collapse all folders" + (Config.editor.vim ? " (zM)" : "")
            enabled: tree.rows.some(r => r.open)
            onClicked: {
                tree.foldAll();
                tree.focusView();
            }
        }
        SetButton {
            id: upKey

            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(4)
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: Tokens.t(30)
            objectName: "treeUp"
            glyph: tree.many ? "create_new_folder" : "arrow_upward"
            text: ""
            tip: tree.many ? "Add a folder to the workspace" : "Up a folder"
            enabled: tree.many || tree.root !== "/"
            onClicked: {
                if (tree.many) {
                    tree.pane.pickFolder();
                    return;
                }
                tree.up();
                tree.focusView();
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.displayEdge
        }
    }

    // ---- the rows ------------------------------------------------------------
    // a drag: the picked paths, under the pointer, from when a row's drag
    // starts until the button is let go (FilePane's way, its keys too)
    property bool dragOn: false

    ListView {
        id: view

        objectName: "treeView"
        y: head.height
        width: parent.width
        // (over the bar that scrolls it sideways, while there is one)
        height: parent.height - y - (sideways ? sideBar.height : 0)
        clip: true
        model: rowModel
        boundsBehavior: Flickable.StopAtBounds

        readonly property bool sideways: contentWidth > width

        contentWidth: Math.max(width, tree.widest)
        flickableDirection: sideways ? Flickable.HorizontalAndVerticalFlick : Flickable.VerticalFlick
        // (a list keeps itself within its ends down its length only)
        onContentWidthChanged: contentX = Math.max(0, Math.min(contentX, contentWidth - width))
        onWidthChanged: contentX = Math.max(0, Math.min(contentX, contentWidth - width))
        currentIndex: tree.current
        highlightFollowsCurrentItem: false
        Keys.onPressed: event => {
            if (tree.keys(event) || tree.pane.commonKeys(event))
                event.accepted = true;
        }
        T.ScrollBar.vertical: T.ScrollBar {
            visible: size < 1
            width: Tokens.t(6)
            contentItem: Rectangle {
                implicitWidth: Tokens.t(6)
                color: Colours.edgeStrong
            }
        }
        T.ScrollBar.horizontal: T.ScrollBar {
            id: sideBar

            objectName: "treeSideBar"
            parent: tree
            y: tree.height - height
            width: view.width
            height: Tokens.t(6)
            visible: view.sideways
            contentItem: Rectangle {
                implicitHeight: Tokens.t(6)
                color: Colours.edgeStrong
            }
        }

        Coast {
            target: view
            // a wheel with Shift goes sideways
            mouseWheel: w => {
                if (!view.sideways || !(w.modifiers & Qt.ShiftModifier) || w.angleDelta.y === 0)
                    return false;
                view.contentX = Math.max(0, Math.min(view.contentWidth - view.width, view.contentX - w.angleDelta.y / 120 * Tokens.t(60)));
                return true;
            }
        }

        delegate: Item {
            id: row

            required property int index
            required property string name
            required property string path
            required property bool dir
            required property int depth
            required property bool open
            required property string suffix
            readonly property bool isChosen: tree.chosen[path] === true
            readonly property bool isActive: path === tree.active
            readonly property bool isCut: Files.clip.cut && Files.clip.paths.includes(path)
            readonly property bool isCurrent: index === tree.current
            // a workspace's folder, and the one worked in
            readonly property bool isTop: tree.many && depth === 0
            readonly property bool isWorked: isTop && path === tree.root

            width: view.contentWidth
            height: tree.rowHeight

            Rectangle {
                anchors.fill: parent
                color: row.isChosen ? Colours.alpha(Colours.displayCoolant, 0.2) : row.isActive ? Colours.alpha(Colours.displayCoolant, 0.1) : hit.containsMouse ? Colours.displayGrid : "transparent"
            }
            // the row the keys are on (a click's too): the selector, dimmer
            // while the keys are elsewhere
            Rectangle {
                objectName: "selector"
                visible: row.isCurrent
                anchors.fill: parent
                color: "transparent"
                border.color: view.activeFocus ? Colours.coolant : Colours.alpha(Colours.coolant, 0.4)
                border.width: 1
            }
            // the depth, as faint guides
            Repeater {
                model: row.depth

                Rectangle {
                    required property int index

                    x: tree.sized(14) * index + tree.sized(13)
                    width: 1
                    height: row.height
                    color: Colours.alpha(Colours.displayEdge, 0.8)
                }
            }
            Icon {
                id: chevron

                x: tree.sized(14) * row.depth + tree.sized(4)
                anchors.verticalCenter: parent.verticalCenter
                visible: row.dir
                text: row.open ? "expand_more" : "chevron_right"
                size: tree.sizedIcon(14)
                color: Colours.displayLabel
            }
            Icon {
                id: glyph

                x: tree.sized(14) * row.depth + tree.sized(22)
                anchors.verticalCenter: parent.verticalCenter
                text: Files.glyph(row.suffix, row.dir, row.open)
                fill: row.dir ? 1 : 0
                size: tree.sizedIcon(15)
                color: row.isWorked ? Colours.displayCoolant : row.dir ? Colours.displayHazard : row.isActive ? Colours.displayCoolant : Colours.displayLabel
                opacity: row.isCut ? 0.4 : 1
            }
            Txt {
                id: label

                x: tree.nameX(row.depth)
                // (never under the dot, which stays in view)
                width: dot.width > 0 ? Math.max(0, Math.min(implicitWidth, dot.x - Tokens.t(4) - x)) : implicitWidth
                anchors.verticalCenter: parent.verticalCenter
                text: row.name
                elide: Text.ElideRight
                font.pixelSize: tree.namePx
                font.weight: row.isTop ? Font.Bold : Font.Normal
                color: tree.seek !== "" && row.name.toLowerCase().includes(tree.seek.toLowerCase()) ? Colours.displayUranium : row.isActive ? Colours.displayBright : row.name.startsWith(".") ? Colours.displayLabel : Colours.displayText
                opacity: row.isCut ? 0.5 : 1
            }
            // unsaved in the editor: at the tree's edge, however far it is
            // scrolled sideways
            Rectangle {
                id: dot

                x: view.contentX + view.width - Tokens.t(10) - width
                anchors.verticalCenter: parent.verticalCenter
                width: tree.dirty[row.path] ? Tokens.t(7) : 0
                height: width
                radius: width / 2
                color: Colours.displayPeach
            }

            MouseArea {
                id: hit

                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                drag.target: ghost
                drag.threshold: Tokens.t(8)
                onPressed: mouse => {
                    view.forceActiveFocus();
                    if (mouse.button === Qt.MiddleButton)
                        return;
                    // (the menu says what it is for: no drag, no marking)
                    if (mouse.button === Qt.RightButton) {
                        ghost.paths = [];
                        return;
                    }
                    if (mouse.modifiers & Qt.ControlModifier)
                        tree.toggle(row.path);
                    else if (mouse.modifiers & Qt.ShiftModifier)
                        tree.span(row.index);
                    else if (!tree.chosen[row.path])
                        tree.chosen = {};
                    // (with Ctrl or Shift rows are marked, the cursor there or
                    // not; one that opens at a click sounds as it opens)
                    if ((mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) || (!tree.singleClick && tree.current !== row.index && !(row.dir && mouse.x < glyph.x)))
                        Sounds.play("tick");
                    tree.current = row.index;
                    const p = mapToItem(tree, mouse.x, mouse.y);
                    ghost.x = p.x - ghost.width / 2;
                    ghost.y = p.y - ghost.height / 2;
                    ghost.paths = tree.picked.filter(p => !tree.isRoot(p));
                }
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        Sounds.play("tick");
                        tree.menuAt(row.index, hit, mouse.x, mouse.y);
                        return;
                    }
                    if (mouse.button === Qt.MiddleButton) {
                        if (row.dir)
                            Files.terminal(row.path);
                        return;
                    }
                    if (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))
                        return;
                    // a folder's chevron opens and shuts it either way
                    if (row.dir && mouse.x < glyph.x)
                        tree.toggleDir(row.path);
                    else if (tree.singleClick)
                        tree.openRow(row);
                }
                // (with a handler here the second click of a double one
                // isn't a click: a folder doesn't open and shut again)
                onDoubleClicked: mouse => {
                    if (mouse.button !== Qt.LeftButton || (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                        return;
                    if (!tree.singleClick && !(row.dir && mouse.x < glyph.x))
                        tree.openRow(row);
                }
                drag.onActiveChanged: if (drag.active && ghost.paths.length > 0)
                    tree.dragOn = true
                onReleased: mouse => {
                    if (!tree.dragOn)
                        return;
                    ghost.move = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                    ghost.Drag.drop();
                    tree.dragOn = false;
                }
            }
            // a drop on a folder: into it
            DropArea {
                anchors.fill: parent
                enabled: row.dir
                keys: ["crit-files"]
                onEntered: drag => {
                    if ((drag.source?.paths ?? []).includes(row.path))
                        drag.accepted = false;
                }
                onDropped: drop => {
                    const src = drop.source;
                    if (!src)
                        return;
                    Files.transfer(src.paths, row.path, src.move);
                    Sounds.play("drop");
                    drop.accept(Qt.CopyAction);
                }
                Rectangle {
                    anchors.fill: parent
                    visible: parent.containsDrag
                    color: Colours.alpha(Colours.coolant, 0.08)
                    border.color: Colours.coolant
                    border.width: 1
                }
            }
        }

        // from elsewhere (Fuel handling) onto the empty part: the root
        DropArea {
            y: view.contentHeight - view.contentY
            width: view.width
            height: Math.max(0, view.height - y)
            // (a workspace has no one folder they would go to)
            enabled: !tree.many
            keys: ["crit-files"]
            onEntered: drag => {
                if (drag.source?.from === tree)
                    drag.accepted = false;
            }
            onDropped: drop => {
                const src = drop.source;
                if (!src || src.from === tree)
                    return;
                Files.transfer(src.paths, tree.root, src.move);
                Sounds.play("drop");
                drop.accept(Qt.CopyAction);
            }

            // the menu for the project folder
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onPressed: view.forceActiveFocus()
                onClicked: mouse => {
                    Sounds.play("tick");
                    tree.menuAt(-1, this, mouse.x, mouse.y);
                }
            }
        }

        Txt {
            anchors.centerIn: parent
            visible: tree.rows.length === 0 && !tree.many
            label: true
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
            text: tree.reading ? "Reading" : "Empty"
        }
        // a workspace with nothing in it yet
        Column {
            anchors.centerIn: parent
            visible: tree.many && tree.roots.length === 0
            spacing: Tokens.t(10)

            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                label: true
                color: Colours.displayLabel
                font.pixelSize: Tokens.font.tiny
                text: "No folders yet"
            }
            SetButton {
                objectName: "treeAddFolder"
                anchors.horizontalCenter: parent.horizontalCenter
                glyph: "create_new_folder"
                text: "Add a folder"
                onClicked: tree.pane.pickFolder()
            }
        }
    }

    TreeMenu {
        id: menu

        tree: tree
        pane: tree.pane
    }

    Item {
        id: ghost

        property var paths: []
        property bool move: false
        readonly property Item from: tree

        z: 10
        width: Tokens.t(200)
        height: Tokens.t(26)
        visible: tree.dragOn
        Drag.active: tree.dragOn
        Drag.keys: ["crit-files"]
        Drag.hotSpot.x: width / 2
        Drag.hotSpot.y: height / 2

        CutBox {
            anchors.fill: parent
            tl: Tokens.t(5)
            br: Tokens.t(5)
            color: Colours.alpha(Colours.crust, 0.9)
            borderColor: Colours.coolant
        }
        Txt {
            anchors.centerIn: parent
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.coolant
            text: (ghost.paths.length === 1 ? "1 item" : ghost.paths.length + " items") + " · Shift moves"
        }
    }
}
