// services/Files.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// FUEL HANDLING: the shell's own file manager (modules/files). This holds
// what outlives the window: where it opens, the places down its side, the
// clipboard of files, and the jobs (copy, move, trash, delete) that run on
// them one after another.
//
// Files are copied, moved, trashed and deleted by the plugin's FileOps, not
// by a shell: nothing is overwritten without asking, and the trash is the
// freedesktop.org one, so the desktop's trash can give things back too.
//
// openFolder() is what the rest of the shell calls to show a directory:
// the window here, xdg-open, or the first file manager among the
// desktop's applications for folders, as files.folders says.
//   crit-shell ipc call files toggle | open [dir] | close
// The editor's own process (editor.ownProcess) loads this too, for its
// tree's jobs (asked about, cancelled and undone in its own window:
// ClashPrompt, JobStrip) and its clipboard: what the window keeps (files.json) and the
// IPC target are the core's alone.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    property bool windowOpen: false
    // the window's pane while it is up (modules/files/FilesPane)
    property var pane: null
    // where the left pane goes when the window opens (then cleared)
    property string startPath: ""
    // and the path in it its cursor lands on ("" for none)
    property string startOn: ""

    // the files cut or copied: { paths: [...], cut: bool }
    property var clip: ({
            paths: [],
            cut: false
        })

    // The home folders (the XDG user dirs that are there) and the GTK
    // bookmarks: [{ name, path, icon }], read as a window with places opens
    readonly property var xdg: homeDirs.filter(d => homeThere[d.path] === true)
    property var bookmarks: []

    // A folder, where files.folders says. "auto" asks which applications
    // open folders each time (`gio mime`, the mimeapps.list everything on
    // the desktop reads; a few ms), since the default can change under us.
    function openFolder(p: string): void {
        openAt(p, "");
    }
    // the folder a file (or a folder) is in, opened the same way; the
    // shell's own puts the cursor on it
    function reveal(path: string): void {
        openAt(dirOf(path), path);
    }
    function openAt(p: string, on: string): void {
        if (!p)
            return;
        const how = Config.files?.folders ?? "auto";
        if (how === "shell") {
            startOn = on;
            show(p);
        } else if (how === "system") {
            Quickshell.execDetached(["xdg-open", p]);
        } else {
            foldersAsked = foldersAsked.concat([
                {
                    dir: p,
                    on: on
                }
            ]);
            if (!folderApps.running)
                folderApps.running = true;
        }
    }
    // the folders waiting to be told which application opens them: [{dir,
    // on: what in it the cursor goes to}]
    property var foldersAsked: []

    // The applications `gio mime TYPE` names in what it printed, desktop
    // ids, the default first: "Default application for “text/plain”:
    // org.x.desktop", then lists of registered and recommended ones, one
    // id a line.
    function appsIn(text: string): var {
        const out = [];
        let def = "";
        for (const line of text.split("\n")) {
            const d = line.match(/^Default application.*:\s*(\S+\.desktop)\s*$/);
            if (d)
                def = d[1];
            const m = line.match(/^\s+(\S+\.desktop)\s*$/);
            if (m && !out.includes(m[1]))
                out.push(m[1]);
        }
        return {
            def: def,
            ids: def === "" ? out : [def].concat(out.filter(id => id !== def))
        };
    }
    // The first of those that is a file manager by its own word (the
    // Categories of its desktop entry), or null: an editor, a terminal or
    // a disk usage tool opens folders too, and shows no files.
    function fileManagerOf(ids: var): var {
        for (const id of ids) {
            const e = DesktopEntries.byId(id.replace(/\.desktop$/, ""));
            if (e && [...e.categories].includes("FileManager"))
                return e;
        }
        return null;
    }
    // `what` (a path, a link) handed to an application, started in `dir`
    function launch(e: var, what: string, dir: string): void {
        // the entry's command is its Exec line without the %f, %U codes
        let cmd = [...e.command, what];
        if (e.runInTerminal)
            cmd = [...(Config.launcher.terminal.length > 0 ? Config.launcher.terminal : ["xdg-terminal-exec"]), ...cmd];
        Quickshell.execDetached({
            command: cmd,
            workingDirectory: dir
        });
    }
    Process {
        id: folderApps

        // (through sh, which is always there to say so when gio is not)
        // (one asked for as the last answer was being read)
        onRunningChanged: if (!running && root.foldersAsked.length > 0)
            Qt.callLater(() => running = true)
        command: ["sh", "-c", "LC_ALL=C exec gio mime inode/directory 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const e = root.fileManagerOf(root.appsIn(text).ids);
                const asked = root.foldersAsked;
                root.foldersAsked = [];
                for (const a of asked) {
                    if (e) {
                        root.launch(e, a.dir, a.dir);
                    } else {
                        root.startOn = a.on;
                        root.show(a.dir);
                    }
                }
            }
        }
    }
    // A link clicked (components/Markdown.qml), or OPEN on its menu: a web
    // page where links.open says (Links); a folder where files.folders says; a path the
    // desktop's application for it (or the editor's, with editor.openText:
    // open), and a text file given a line the shell's own editor at that
    // line. Any other link goes nowhere.
    function follow(link: string): void {
        if (Links.web(link)) {
            Links.follow(link);
            return;
        }
        const to = PathLinks.target(link);
        if (!to.path)
            return;
        if (to.dir)
            openFolder(to.path);
        else if (to.line > 0 && to.text && Config.editor.enabled)
            Procedures.reveal(to.path, to.line);
        else
            open(to.path);
    }
    function show(p: string): void {
        startPath = p ? p.replace(/^file:\/\//, "") : "";
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("files", false);
        readPlaces();
    }

    // (reload() alone only lets go of what was read: the text asked for is
    // what reads it)
    function readPlaces(): void {
        dirsFile.reload();
        dirsFile.text();
        marksFile.reload();
        marksFile.text();
    }

    // The usual home folders: [the key in user-dirs.dirs, the name where that
    // file has none, icon]
    readonly property var homeKinds: [["DESKTOP", "Desktop", "desktop_windows"], ["DOCUMENTS", "Documents", "description"], ["DOWNLOAD", "Downloads", "download"], ["MUSIC", "Music", "music_note"], ["PICTURES", "Pictures", "image"], ["VIDEOS", "Videos", "movie"], ["TEMPLATES", "Templates", "note_stack"], ["PUBLICSHARE", "Public", "share"]]
    property var homeDirs: []
    // which of them are there, by path, and those being looked at, by ticket
    // (off the GUI thread: one may be on a mount that has stopped answering)
    property var homeThere: ({})
    property var homeAsked: ({})
    // ~/.config/user-dirs.dirs: XDG_MUSIC_DIR="$HOME/Music"; one that is the
    // home itself is one its owner does without
    function parseDirs(text: string): void {
        const said = {};
        for (const line of text.split("\n")) {
            const m = line.match(/^\s*XDG_([A-Z]+)_DIR="(.*)"\s*$/);
            if (m)
                said[m[1]] = m[2].replace(/^\$HOME(?=\/|$)/, home).replace(/\\(.)/g, "$1").replace(/(.)\/+$/, "$1");
        }
        const out = [];
        for (const [key, name, icon] of homeKinds) {
            const p = said[key] ?? home + "/" + name;
            if (p.startsWith("/") && p !== "/" && p !== home && !out.some(d => d.path === p))
                out.push({
                    name: base(p),
                    path: p,
                    icon: icon
                });
        }
        homeDirs = out;
        const asked = {};
        for (const d of out)
            asked[ops.describe(d.path)] = d.path;
        homeAsked = asked;
    }
    Connections {
        target: ops

        function onDescribed(ticket: int, facts: var): void {
            const p = root.homeAsked[ticket];
            if (p === undefined)
                return;
            delete root.homeAsked[ticket];
            const there = facts.dir === true && !facts.error;
            if ((root.homeThere[p] === true) !== there)
                root.homeThere = Object.assign({}, root.homeThere, {
                    [p]: there
                });
        }
    }
    // ~/.config/gtk-3.0/bookmarks: "file:///path/with%20space Label"; only
    // local ones (an sftp:// bookmark is the desktop file manager's)
    function parseMarks(text: string): void {
        const out = [];
        for (const line of text.split("\n")) {
            const m = line.trim().match(/^file:\/\/(\S+)(?:\s+(.*))?$/);
            if (!m)
                continue;
            let p = m[1];
            try {
                p = decodeURIComponent(p);
            } catch (e) {}
            out.push({
                name: m[2] || p.slice(p.lastIndexOf("/") + 1) || "/",
                path: p,
                icon: "bookmark"
            });
        }
        bookmarks = out;
    }

    // a folder into the GTK bookmarks (the "Marked" places), or out of them
    function mark(p: string): void {
        if (!p || bookmarks.some(b => b.path === p))
            return;
        // (as it is now: another program may have put some in since)
        marksFile.reload();
        const lines = marksFile.text().split("\n").filter(l => l.trim() !== "");
        lines.push("file://" + p.split("/").map(encodeURIComponent).join("/"));
        marksFile.setText(lines.join("\n") + "\n");
        parseMarks(lines.join("\n"));
    }
    function unmark(p: string): void {
        const enc = "file://" + p.split("/").map(encodeURIComponent).join("/");
        marksFile.reload();
        const lines = marksFile.text().split("\n").filter(l => l.trim() !== "" && l.trim().split(/\s+/)[0] !== enc && l.trim().split(/\s+/)[0] !== "file://" + p);
        marksFile.setText(lines.join("\n") + (lines.length > 0 ? "\n" : ""));
        parseMarks(lines.join("\n"));
    }

    // ---- jobs ------------------------------------------------------------
    // The jobs are FileOps's (plugin/src/fileops.h): on a thread of their
    // own, counted, cancellable, asking before a name that is taken is
    // touched, and saying what failed item by item. The functions here keep
    // the shapes the editor's tree calls them by.

    // a job ended: its words, the job as the coreutils would have been
    // called (["mv", "-T", "--", from, to]) and its exit status (the editor
    // follows its open files through renames and moves)
    signal finished(string words, var cmd, int code)
    // a job put things at these paths (a paste, a new folder, a rename): the
    // pane showing their folder puts its cursor on the first
    signal placed(var paths)
    // a volume with no trash refused these: the window offers to delete
    // them for good instead. `id` is the job's
    signal trashRefused(var paths, int id)

    // what is on its way to the trash or being deleted, each path with its
    // job: drawn faint, and never what the file picker hands over
    property var leaving: ({})
    // a path, or a folder it is in (looked up by name, the path and then each
    // folder over it: thousands may be leaving, and thousands asked about)
    function isLeaving(path: string): bool {
        const all = leaving;
        for (let end = path.length; end > 0; end = path.lastIndexOf("/", end - 1))
            if (all[path.slice(0, end)] !== undefined)
                return true;
        return false;
    }
    function leave(paths: var, id: int): int {
        const now = Object.assign({}, leaving);
        for (const p of paths)
            now[p] = id;
        leaving = now;
        return id;
    }

    readonly property alias ops: ops
    // the job running, as words for a status line, or ""
    readonly property string busy: ops.active.words ?? ""
    // the paste whose cut items leave the clipboard as they move
    property int cutJob: 0
    // only this trash directory is emptied by emptyTrash() ("" for every
    // one, which is what the window means by it)
    property string trashScope: ""

    function base(p: string): string {
        return p.slice(p.lastIndexOf("/") + 1);
    }
    function dirOf(p: string): string {
        return p.slice(0, p.lastIndexOf("/")) || "/";
    }

    // a size in bytes, for a readout
    function size(n: real): string {
        return Format.size(n);
    }

    function copy(paths: var, cut: bool): void {
        clip = {
            paths: paths.slice(),
            cut: cut
        };
    }
    function paste(dest: string): void {
        if (clip.paths.length === 0)
            return;
        const id = transfer(clip.paths, dest, clip.cut);
        // what was cut stays cut until it has moved: a paste that fails
        // leaves it on the clipboard
        if (clip.cut)
            cutJob = id;
    }
    // copy (or move) paths into dest. A name taken there is asked about; a
    // copy into the folder a thing is already in is kept beside it as
    // "name (2)"; a move there does nothing.
    function transfer(paths: var, dest: string, move: bool): int {
        if (!dest || paths.length === 0)
            return 0;
        return move ? ops.move(paths, dest) : ops.copy(paths, dest);
    }
    // why a name will not do, or "" (the panes check as it is typed)
    function nameFault(name: string): string {
        if (name === "")
            return "A name is needed";
        if (name.includes("/"))
            return "A name cannot hold a /";
        if (name === "." || name === "..")
            return "That name is the folder itself";
        // UTF-8 bytes: the limit is 255 of them
        if (unescape(encodeURIComponent(name)).length > 255)
            return "Too long: 255 bytes at most";
        return "";
    }
    function rename(path: string, name: string): void {
        if (nameFault(name) !== "" || name === base(path))
            return;
        ops.rename(path, path.slice(0, path.lastIndexOf("/") + 1) + name);
    }
    function mkdir(dir: string, name: string): void {
        if (nameFault(name) === "")
            ops.mkdir(dir.replace(/\/$/, "") + "/" + name);
    }
    function newFile(dir: string, name: string): void {
        if (nameFault(name) === "")
            ops.touch(dir.replace(/\/$/, "") + "/" + name);
    }
    function trash(paths: var): int {
        return leave(paths, ops.trash(paths));
    }
    // for good: the pane asks for a hold first
    function remove(paths: var): void {
        leave(paths, ops.remove(paths));
    }
    // files in a trash: back where they were, or gone for good
    function restore(trashFiles: var): void {
        ops.restore(trashFiles);
    }
    function purge(trashFiles: var): void {
        ops.purge(trashFiles);
    }
    function emptyTrash(): void {
        ops.emptyTrash(trashScope);
    }
    function undo(): int {
        return ops.undo();
    }

    FileOps {
        id: ops

        // (a job cancelled before its turn never says it ended)
        onActiveChanged: if (active.id === undefined && pending === 0 && Object.keys(root.leaving).length > 0)
            root.leaving = {}
        onFinished: (id, kind, words, cmd, code, failures, result) => {
            if (id === root.cutJob) {
                root.cutJob = 0;
                const moved = result.from ?? [];
                const left = root.clip.paths.filter(p => !moved.includes(p));
                root.clip = {
                    paths: left,
                    cut: left.length > 0
                };
            }
            const staying = {};
            for (const p in root.leaving)
                if (root.leaving[p] !== id)
                    staying[p] = root.leaving[p];
            root.leaving = staying;
            // one toast a job, naming the first thing that failed; the rest
            // are in the window's job list (the editor's own process has
            // none, and its jobs are not in the window's)
            const from = "app:" + (Role.app ? Role.name : "files");
            if (failures.length > 0) {
                const f = failures[0];
                const more = failures.length - 1 + (result.moreFailures ?? 0);
                Toasts.show(words + ": " + (failures.length + (result.moreFailures ?? 0)) + " failed", root.base(f.path) + ": " + f.error + (more > 0 ? " · and " + more + " more" + (Role.app ? "" : ", in the job list") : ""), "error", "error", -1, from);
            } else if (code === 130)
                Toasts.show(words + ": cancelled", "Nothing half-done was left behind.", "cancel", "info", -1, from);
            if ((result.noTrash ?? []).length > 0)
                root.trashRefused(result.noTrash, id);
            if (["copy", "move", "mkdir", "touch", "rename", "unmove", "restore", "extract", "compress"].includes(kind) && (result.to ?? []).length > 0)
                root.placed(result.to);
            root.finished(words, cmd, code);
        }
    }

    // what a job moved, from `finished`: [[from, to], ...]
    function moves(cmd: var): var {
        if (!cmd || cmd[0] !== "mv")
            return [];
        const args = Array.from(cmd);
        const at = args.indexOf("--");
        const t = args.indexOf("-t");
        if (t >= 0)
            return args.slice(at + 1).map(p => [p, args[t + 1] + "/" + base(p)]);
        return args.includes("-T") ? [[args[at + 1], args[at + 2]]] : [];
    }

    //@ if env("CRITICALITY_ROLE") !== "app"
    // ---- what the window remembers -----------------------------------------
    // Hidden files, list or grid, the sort and the folder of each pane, the
    // terminal's height, the last folders visited and the places' width
    // (`side`, in design px; 0 as it comes), kept in
    // $XDG_STATE_HOME/criticality/files.json. For all folders, not each.
    // And the station, once it has been changed.
    property var view: ({
            panes: [
                {},
                {}
            ],
            recent: [],
            side: 0,
            station: null
        })
    readonly property int recentMost: Math.max(0, Math.min(20, Config.files?.recent ?? 8))
    function remember(side: int, what: var): void {
        const v = Object.assign({}, view, {
            panes: [Object.assign({}, view.panes?.[0] ?? {}), Object.assign({}, view.panes?.[1] ?? {})],
            recent: (view.recent ?? []).slice()
        });
        Object.assign(v.panes[side], what);
        if (what.path && what.path !== "trash:" && what.path !== home)
            v.recent = [what.path].concat(v.recent.filter(p => p !== what.path)).slice(0, recentMost);
        keep(v);
    }
    function keep(v: var): void {
        if (JSON.stringify(v) === JSON.stringify(view))
            return;
        view = v;
        viewFile.save(v);
    }
    function keepSide(width: real): void {
        keep(Object.assign({}, view, {
            side: width
        }));
    }

    // ---- the station ---------------------------------------------------------
    // The places at the head of the side bar (FilesPlaces.qml): home, root,
    // the trash and the home folders (`xdg`), until it is changed
    // (StationEditor.qml, or a place's own menu); from then on the list kept,
    // [{ path, name }], in its order.
    readonly property var usualPlaces: [
        {
            name: "Home",
            path: home,
            icon: "home"
        },
        {
            name: "Root",
            path: "/",
            icon: "storage"
        },
        {
            name: "Spent fuel",
            path: "trash:",
            icon: "delete"
        }
    ].concat(xdg)
    readonly property bool stationOwn: Array.isArray(view.station)
    readonly property var station: !stationOwn ? usualPlaces : view.station.map(p => ({
                name: p.name || placeName(p.path),
                path: p.path,
                icon: usualPlaces.find(u => u.path === p.path)?.icon ?? "folder"
            }))
    // what a place is called before anyone names it
    function placeName(path: string): string {
        return usualPlaces.find(u => u.path === path)?.name ?? (base(path) || "/");
    }
    function inStation(path: string): bool {
        return station.some(p => p.path === path);
    }
    // null: the usual places again
    function setStation(list: var): void {
        const seen = [];
        keep(Object.assign({}, view, {
            // (a name that is the place's own is not kept: a folder's
            // name for itself may change)
            station: list === null ? null : list.filter(p => !seen.includes(p.path) && seen.push(p.path)).map(p => ({
                        path: p.path,
                        name: p.name === placeName(p.path) ? "" : p.name ?? ""
                    }))
        }));
    }
    function addToStation(path: string): void {
        if (path !== "" && !inStation(path))
            setStation(station.concat([
                {
                    path: path,
                    name: ""
                }
            ]));
    }
    // These places of it in this order, in the rows they had between them
    // (the rest stay where they are: the file picker shows it without the
    // trash, and a place carried there goes past it).
    function orderStation(paths: var): void {
        const moved = paths.map(p => station.find(s => s.path === p)).filter(p => p);
        const slots = moved.map(p => p.path);
        let n = 0;
        const out = station.map(p => slots.includes(p.path) ? moved[n++] : p);
        if (out.some((p, i) => p.path !== station[i].path))
            setStation(out);
    }
    function removeFromStation(path: string): void {
        setStation(station.filter(p => p.path !== path));
    }
    function forgetRecent(path: string): void {
        keep(Object.assign({}, view, {
            recent: (view.recent ?? []).filter(p => p !== path)
        }));
    }
    // (the shell's own: read at the start only, so an open pane doesn't
    // jump; written half a second after the last change)
    StateFile {
        id: viewFile

        name: "files.json"
        tag: "files"
        follow: false
        delay: 500
        onTaken: value => {
            const j = value;
            if (j && Array.isArray(j.panes))
                root.view = {
                    panes: [j.panes[0] ?? {}, j.panes[1] ?? {}],
                    recent: Array.isArray(j.recent) ? j.recent.filter(p => typeof p === "string").slice(0, 20) : [],
                    side: Number(j.side) > 0 ? Number(j.side) : 0,
                    station: Array.isArray(j.station) ? j.station.filter(p => typeof p?.path === "string" && /^(\/|trash:$)/.test(p.path)) : null
                };
        }
    }
    //@ endif

    // One of the settings (`files.<key>`) set from the window itself: live at
    // once, and kept in shell.json.
    function option(key: string, value: var): void {
        Config.files[key] = value;
        const why = ShellJson.put("files." + key, value);
        if (why)
            Toasts.show("Setting not kept", why, "error", "error", -1, "app:files");
    }

    // a file: the editor, for a text file when editor.openText is on;
    // otherwise (and for anything else) the desktop's own app. What it is
    // is found out off the GUI thread (FileOps.describe reads its first
    // bytes), so a file on a mount that has stopped answering holds up
    // nothing. `heard`: it was a click or Enter on it, and it sounds as it
    // is handed over (one that is gone does not).
    property var opening: ({})
    function open(path: string, heard = false): void {
        // (the editor's own kind of file, which nothing else opens)
        if (Config.editor?.enabled && Procedures.isWorkspace(path)) {
            Procedures.show(path);
            opened({
                heard: heard
            });
            return;
        }
        const o = Object.assign({}, opening);
        o[ops.describe(path)] = {
            path: path,
            heard: heard
        };
        opening = o;
    }
    function opened(f: var): void {
        if (f.heard)
            Sounds.play(Sounds.pick("open-file", "tick"));
    }
    Connections {
        target: ops

        function onDescribed(ticket: int, facts: var): void {
            const f = root.opening[ticket];
            if (f === undefined)
                return;
            const o = Object.assign({}, root.opening);
            delete o[ticket];
            root.opening = o;
            if (facts.text === true && !facts.dir && (Config.editor?.enabled ?? false) && (Config.editor?.openText ?? false)) {
                Procedures.show(f.path);
                root.opened(f);
            } else if (facts.error || facts.dir || !facts.mime) {
                Quickshell.execDetached(["xdg-open", f.path]);
                if (!facts.error && !facts.broken)
                    root.opened(f);
            } else {
                root.handing = root.handing.concat([Object.assign({
                        mime: facts.mime
                    }, f)]);
                handApp.next();
            }
        }
    }
    // A file on its way to the desktop's application for its kind. xdg-open
    // would do, but it is a shell script of many small programs: a third of a
    // second before the application is so much as started, where asking `gio
    // mime` and starting it from here is a few hundredths. What this can't
    // be sure to start right (no default, no such entry, a command that
    // doesn't end in the file) is xdg-open's all the same.
    property var handing: []
    Process {
        id: handApp

        property var file: null

        function next(): void {
            if (running || file || root.handing.length === 0)
                return;
            file = root.handing[0];
            root.handing = root.handing.slice(1);
            command = ["sh", "-c", "LC_ALL=C exec gio mime \"$1\" 2>/dev/null", "sh", file.mime];
            running = true;
        }
        onRunningChanged: if (!running)
            Qt.callLater(next)
        stdout: StdioCollector {
            onStreamFinished: {
                const f = handApp.file;
                handApp.file = null;
                const e = DesktopEntries.byId(root.appsIn(text).def.replace(/\.desktop$/, ""));
                if (e && /\s%[fFuU]\s*$/.test(e.execString))
                    root.launch(e, f.path, root.dirOf(f.path));
                else
                    Quickshell.execDetached(["xdg-open", f.path]);
                root.opened(f);
                // (this or the process's end is the last of the two)
                Qt.callLater(handApp.next);
            }
        }
    }
    // a Material Symbols glyph for a file, from what its name ends in
    // (FilePane's table; the editor's tree shares it)
    function glyph(suffix: string, dir: bool, open: bool): string {
        if (dir)
            return open ? "folder_open" : "folder";
        const s = suffix;
        if (["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "tif", "tiff", "avif", "heic", "ico"].includes(s))
            return "image";
        if (["mp4", "mkv", "webm", "mov", "avi", "m4v"].includes(s))
            return "movie";
        if (["mp3", "flac", "ogg", "opus", "wav", "m4a", "aac"].includes(s))
            return "music_note";
        if (["zip", "tar", "gz", "xz", "zst", "bz2", "7z", "rar", "tgz"].includes(s))
            return "folder_zip";
        if (["pdf", "epub", "djvu"].includes(s))
            return "picture_as_pdf";
        if (["nix", "qml", "js", "ts", "py", "c", "cpp", "h", "hpp", "rs", "go", "sh", "lua", "java", "json", "toml", "yaml", "yml", "html", "css", "xml", "cmake", "mjs"].includes(s))
            return "code";
        if (["txt", "md", "org", "rst", "log", "conf", "ini", "csv"].includes(s))
            return "article";
        if (["iso", "img", "qcow2"].includes(s))
            return "album";
        if (["desktop", "appimage", "exe"].includes(s))
            return "terminal";
        return "draft";
    }
    // the terminal the launcher uses (launcher.terminal), started in dir
    function terminal(dir: string): void {
        const t = Config.launcher.terminal;
        Quickshell.execDetached({
            command: t.length > 0 ? [...t] : ["xdg-terminal-exec"],
            workingDirectory: dir
        });
    }

    FileView {
        id: dirsFile

        path: (Quickshell.env("XDG_CONFIG_HOME") || root.home + "/.config") + "/user-dirs.dirs"
        printErrors: false
        preload: false
        onLoaded: root.parseDirs(text())
        onLoadFailed: root.parseDirs("")
    }
    FileView {
        id: marksFile

        path: (Quickshell.env("XDG_CONFIG_HOME") || root.home + "/.config") + "/gtk-3.0/bookmarks"
        printErrors: false
        preload: false
        // (mark() writes back what it reads: never a text not read yet)
        blockAllReads: true
        onLoaded: root.parseMarks(text())
        onLoadFailed: root.bookmarks = []
    }

    //@ if env("CRITICALITY_ROLE") !== "app"
    IpcHandler {
        target: "files"

        // the Fuel handling file manager
        function toggle(): void {
            if (root.windowOpen)
                Windows.summon("files", true);
            else
                root.show("");
        }
        function close(): void {
            root.windowOpen = false;
        }
        // open it, on that directory ("" as it opens by itself)
        function open(path: string): void {
            root.show(path);
        }
    }
    //@ endif
}
