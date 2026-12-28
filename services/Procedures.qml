// services/Procedures.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Criticality
import qs.config

// PROCEDURES: the text editor (modules/editor). This holds what outlives
// the editor's hosts: whether its window is open, which host holds the
// editor (`seat`), the project folder the tree and the vty are on, the
// language servers (one LanguagePool for every buffer) and the session
// kept between runs.
//
// There is one editor, made the first time it is wanted (EditorDepot) and
// kept until the shell ends: closing its window parks it, so the open
// files, their undo, the tree and the vty's shell are all still there when
// it comes back. Whichever host is showing it (the window, or the bench out
// of the assistant plate) holds it as its `seat`.
//
// The bench (modules/editor/EditorBench.qml) is the editor slid out from
// under the assistant plate's free edge, as wide as the screen leaves it:
// the plate's editor key, `editor bench` or
// criticality:editorBench bring it out (with the plate, if that was away). Opening the bench takes the
// editor from the window and TAKE in the window takes it back; whichever
// has it not shows a placard. The assistant's own window has the same
// panel beside its conversation (AssistantWindow, Assistant.windowBench):
// the same key, and the same request while that window is where the
// assistant is. Of all the hosts, the last one opened holds the editor.
//
// With editor.ownProcess on as the shell starts, the editor is a process
// of its own (`apart`; apps/editor/shell.qml, docs/dev/app-processes.md),
// and all of the above but the bench is there: both load this file. The
// core's half then makes no editor and writes none of its files. It keeps
// the way in (the IPC target, the shortcuts, show(), open(), reveal()),
// passes each request on, and has a copy of what the editor says of its
// open files. One editor still: a bench can't show another process's, so
// what brings the bench out opens the window instead.
//
// open() asks the editor for a file or a folder; show() does that in the
// window. A folder becomes the project folder; a file outside the project
// folder moves it to the file's own project (the nearest folder above it
// with a .git, a flake.nix, ...), and so does a file in a project inside
// a root that isn't one itself and wasn't picked (home, at the start).
//
// A workspace is several folders as one project (`workspace`, a file
// NAME.procedure, services/WorkspaceFile): the tree has each of `folders`
// as a root, and `root` is then the one worked in, which the search, git
// and the vty go by: the one the file shown is in, or the one picked.
// Opening such a file, by any of the ways a file is opened, opens it.
//   crit-shell ipc call editor toggle | open [path] | openAt <path> <line>
//                              | close | bench [path] | unsaved
Singleton {
    id: proc

    readonly property string home: Quickshell.env("HOME")
    // The editor is another process's, and this is the core's half. Settled
    // as the shell starts, not followed: the editor of this run stays where
    // it is, so its files never have two writers.
    property bool apart: false
    Component.onCompleted: apart = Role.core && Config.editor.ownProcess
    // the window is wanted
    property bool windowOpen: false
    // the editor has been wanted at all (it is made then, and kept)
    property bool started: false
    // the host item holding the editor, or null (parked); shown again, the
    // trust lines NOT NOW put away come back
    property Item seat: null
    onSeatChanged: if (seat)
        EditorTrust.opened()
    // (read here so the trusted folders reach FolderTrust as the editor's
    // service starts, before any server is asked for)
    readonly property var trustedFolders: EditorTrust.folders
    // the window's own seat, while the window is up
    property Item windowSeat: null
    // the assistant window's seat beside its conversation, while that
    // window is up
    property Item assistantSeat: null
    // where a toast of the editor's says it came from: the app, unless the
    // editor is on a bench, which a click must not take it away from
    readonly property string toastFrom: seat && seat !== windowSeat ? "" : "app:editor"
    // the editor itself, once it is made (EditorDepot)
    property Item pane: null
    // the code's face (editor.font): the one named, else Tokens.font.fixed,
    // the panel font when its letters are all one width and the system's
    // monospace when not, as the terminal does. The text, its gutter, the
    // completions, the find and replace fields, the vim line and a tab of
    // nvim or Vim are all in it.
    readonly property string face: Config.editor.font !== "" ? Config.editor.font : Tokens.font.fixed
    // the project folder: the tree's root and where the vty starts
    property string root: ""
    // the root was picked (a folder opened, the tree's UP), not found from
    // a file: a file inside it doesn't move it
    property bool rootChosen: false
    // the workspace open: its file ("" none), and its folders
    property string workspace: ""
    property var folders: []
    // the folder of it the vty is in: the one last picked, not the one of
    // the file shown (a shell sent to and fro with the tabs is no help)
    property string vtyRoot: ""
    readonly property string workspaceName: workspace === "" ? "" : workspace.slice(workspace.lastIndexOf("/") + 1, -book.ending.length)
    // a workspace was opened (the editor brings its tree out)
    signal workspaceOpened
    // written by the editor: how many buffers have unsaved edits, and
    // [{path, modified}] for every open one
    property int unsaved: 0
    property var openFiles: []
    // the editor is up and takes openRequested; until then requests wait
    property bool paneReady: false
    property var pending: []

    readonly property alias servers: pool
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/criticality"
    // where the buffers' recovery copies go ("" keeps none)
    readonly property string backupDir: Config.editor.recovery ? stateDir + "/procedures" : ""
    // markers of a project folder, nearest first
    readonly property var markers: [".git", "flake.nix", "CMakeLists.txt", "Cargo.toml", "go.mod", "package.json", "pyproject.toml", "meson.build", "Makefile"]

    // the editor opens this (0-based line, -1 for none)
    signal openRequested(string path, int line, int column)

    // "~/x" and file:// URLs to plain paths; no trailing slash
    function expand(p: string): string {
        p = (p ?? "").trim().replace(/^file:\/\//, "").replace(/^~(?=\/|$)/, home);
        if (p.length > 1)
            p = p.replace(/\/+$/, "");
        return p;
    }
    function dirOf(p: string): string {
        return p.slice(0, p.lastIndexOf("/")) || "/";
    }
    function inside(p: string, dir: string): bool {
        return dir !== "" && (p === dir || p.startsWith(dir === "/" ? "/" : dir + "/"));
    }
    // with nothing else to go on: editor.directory, else home
    function startDir(): string {
        return expand(Config.editor.directory) || home;
    }
    // the path, shortened for a readout: ~ for home
    function tilde(p: string): string {
        return p === home ? "~" : p.startsWith(home + "/") ? "~" + p.slice(home.length) : p;
    }

    // a file to open in the editor rather than the desktop's app: a text
    // file, with editor.openText on
    function takes(path: string): bool {
        if (!Config.editor.enabled)
            return false;
        if (book.names(path))
            return CodeFiles.probe(expand(path)).exists === true;
        if (!Config.editor.openText)
            return false;
        const info = CodeFiles.probe(expand(path));
        return info.exists === true && !info.dir && info.text === true;
    }

    //@ if env("CRITICALITY_ROLE") !== "app"
    // a file at a line (from 1), where the editor is: on the bench or
    // beside the assistant's conversation if it is there, else in its
    // window (a link in the assistant's reply: Markdown.qml)
    function reveal(path: string, line: int): void {
        if (!Config.editor.enabled)
            return;
        if (!seat || seat === windowSeat) {
            Windows.summon("editor", false);
            if (windowSeat && seat !== windowSeat)
                claim(windowSeat);
        }
        open(path, Math.max(0, line - 1), 0);
    }

    // the window, with a file or folder in it if given
    function show(path: string): void {
        if (!Config.editor.enabled)
            return;
        started = true;
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("editor", false);
        if (windowSeat && seat !== windowSeat)
            claim(windowSeat);
        if (path)
            open(path, -1, 0);
    }
    function toggle(): void {
        if (windowOpen)
            Windows.summon("editor", true);
        else
            show("");
    }
    function close(): void {
        windowOpen = false;
    }
    //@ endif

    // a repository in the git console, where one held is looked over and
    // trusted. (An app's process has no console: the core is asked.)
    function showGit(path: string): void {
        if (Role.app)
            CoreLink.tell("git", {
                path: path
            });
        else
            gitWanted(path);
    }
    signal gitWanted(string path)

    // a file (at a line, 0-based) or a folder, in whichever host has the
    // editor; it is made if need be
    function open(path: string, line: int, column: int): void {
        if (!Config.editor.enabled)
            return;
        started = true;
        path = expand(path);
        if (!path)
            return;
        if (apart) {
            // (it waits until the editor's process is up)
            tell("open", {
                path: path,
                line: line ?? -1,
                column: column ?? 0
            });
            return;
        }
        if (!paneReady) {
            pending = pending.concat([
                {
                    path: path,
                    line: line ?? -1,
                    column: column ?? 0
                }
            ]);
            return;
        }
        const info = CodeFiles.probe(path);
        // (one that can't be read as a workspace opens as the text it is)
        if (!info.dir && book.names(path) && openWorkspace(path))
            return;
        if (info.dir) {
            // (one of the workspace's own is worked in; any other is a
            // project by itself, and the workspace is left)
            if (!folders.includes(path))
                leaveWorkspace();
            workIn(path);
        } else if (workspace !== "") {
            follow(path);
        } else if (!inside(path, root)) {
            root = CodeFiles.projectRoot(path, markers) || dirOf(path);
            rootChosen = false;
        } else if (!rootChosen) {
            // a project deeper in a root that is no project (home)
            const project = CodeFiles.projectRoot(path, markers);
            if (project && project !== root && CodeFiles.projectRoot(root, markers) !== root)
                root = project;
        }
        openRequested(path, line ?? -1, column ?? 0);
    }
    // the requests made before the editor was up (EditorDepot, once it is)
    function drain(): void {
        const wait = pending;
        pending = [];
        for (const r of wait)
            open(r.path, r.line, r.column);
    }

    // ---- the workspace ---------------------------------------------------
    WorkspaceFile {
        id: book
    }
    function isWorkspace(path: string): bool {
        return book.names(path);
    }
    function refuse(what: string, why: string): void {
        Toasts.show(what, why, "workspaces", "warn", -1, Procedures.toastFrom);
    }
    // the file's folders in the tree; false (and why, in a toast) for a
    // file that is no workspace
    function openWorkspace(path: string): bool {
        const w = book.read(path);
        if (w.error) {
            refuse("Can't open " + path.slice(path.lastIndexOf("/") + 1) + " as a workspace", w.error);
            return false;
        }
        workspace = path;
        folders = w.folders;
        settleRoot();
        if (w.left.length > 0)
            refuse("Not every folder is shown", w.left.map(tilde).join(", ") + (w.left.length > 1 ? " are" : " is") + " in, or around, another folder of the workspace");
        workspaceOpened();
        return true;
    }
    // the folder worked in is one of the workspace's; with none in it yet,
    // the one its file is in
    function settleRoot(): void {
        const at = (pane?.term ?? pane?.buffer)?.path ?? "";
        const was = vtyRoot;
        workIn(folderOf(at) || (folders.includes(root) ? root : folders[0] ?? dirOf(workspace)));
        // (a folder added or taken out is no reason to move the vty)
        if (folders.includes(was))
            vtyRoot = was;
    }
    // this folder, picked
    function workIn(folder: string): void {
        vtyRoot = folder;
        root = folder;
        rootChosen = true;
    }
    // the workspace's folder that a file is in, "" for none
    function folderOf(path: string): string {
        return path === "" ? "" : folders.find(f => inside(path, f)) ?? "";
    }
    // the file shown is another one: its folder is the one worked in
    function follow(path: string): void {
        const f = folderOf(path);
        if (f !== "")
            root = f;
    }
    // a blank one, made and opened (`replace`: over a file of that name)
    function newWorkspace(path: string, replace: bool): void {
        if (!book.names(path)) {
            path += book.ending;
            replace = false;
        }
        const name = path.slice(path.lastIndexOf("/") + 1);
        if (!replace && CodeFiles.probe(path).exists) {
            refuse("Can't make " + name, "There is one there: open it instead");
            return;
        }
        const why = book.write(path, {
            folders: []
        });
        if (why !== "")
            refuse("Can't make " + name, why);
        else
            openWorkspace(path);
    }
    // its folders changed, in the file as it is now (it may have been
    // edited since it was opened): `change` is given the entries and gives
    // back the new ones
    function changeFolders(change: var): bool {
        const w = book.read(workspace);
        const why = w.error || book.write(workspace, Object.assign(w.data, {
            folders: change(w.data.folders)
        }));
        if (why) {
            refuse("Can't change " + workspaceName, why);
            return false;
        }
        folders = book.read(workspace).folders ?? [];
        settleRoot();
        return true;
    }
    function addFolder(path: string): bool {
        path = expand(path);
        if (workspace === "" || !CodeFiles.probe(path).dir)
            return false;
        const by = book.meets(path, folders);
        if (by !== "") {
            refuse("Can't add " + tilde(path), by === path ? "It is in the workspace already" : tilde(by) + (inside(path, by) ? ", which it is in, is in the workspace" : ", in the workspace, is inside it"));
            return false;
        }
        if (folders.length >= book.most) {
            refuse("Can't add " + tilde(path), "A workspace has " + book.most + " folders at most");
            return false;
        }
        return changeFolders(list => list.concat([book.entry(path, workspace)]));
    }
    // out of the workspace: the folder itself is left alone
    function removeFolder(path: string): void {
        if (workspace !== "")
            changeFolders(list => list.filter(e => book.place(e, dirOf(workspace)) !== path));
    }
    // back to one folder, the one worked in
    function leaveWorkspace(): void {
        workspace = "";
        folders = [];
        rootChosen = true;
    }

    // a host showing the editor takes it; letting go parks it
    function claim(item: Item): void {
        seat = item;
    }
    function release(item: Item): void {
        if (seat === item)
            seat = null;
    }

    // ---- language servers ------------------------------------------------
    LanguagePool {
        id: pool

        enabled: Config.editor.lsp
        servers: Config.editor.servers
        formatters: Config.editor.formatters
        fallbackRoot: proc.root

        // a server that did not start, crashed or never answered: said
        // once, with why; the status strip's lamp starts it again
        onServerFailed: (languageId, serverName, error, root) => Toasts.show(serverName + " failed", error + "\nIn " + proc.tilde(root) + ". The server's lamp under the text starts it again.", "dns", "error", -1, Procedures.toastFrom)
        onVacated: folder => proc.vacated(folder)
    }

    // A drive is to go out (services/Drives.qml): the servers running in
    // those folders are stopped, in the editor's own process if it has one,
    // and `then` is called once they have gone, or have had long enough.
    // None starts there again until readmit().
    signal vacated(folder: string)
    function vacate(folders: var, then: var): void {
        if (folders.length === 0) {
            then();
            return;
        }
        vacateComp.createObject(proc, {
            left: folders.slice(),
            then: then
        });
        if (apart) {
            if (running())
                tell("vacate", {
                    folders: folders
                });
            else
                Qt.callLater(() => folders.forEach(f => vacated(f)));
        } else
            folders.forEach(f => pool.vacate(f));
    }
    // the editor is before the user, wherever it is shown
    readonly property bool shown: apart ? windowOpen : seat !== null
    // It is put away with files of these folders open in it: what it runs
    // there (its servers, a vty at its prompt) ends, till readmit().
    function park(folders: var): void {
        if (apart) {
            if (running())
                tell("park", {
                    folders: folders
                });
            return;
        }
        folders.forEach(f => pool.vacate(f));
        pane?.leaveVty(folders);
    }
    // the edits to files of these folders written (Drives); openFiles says
    // when they are
    function saveIn(folders: var): void {
        if (!apart)
            pane?.saveIn(folders);
        else if (running())
            tell("save", {
                folders: folders
            });
    }
    // it is out, or stayed in after all, or was mounted: the open files
    // there ask for their servers again
    function readmit(folders: var): void {
        if (!apart)
            folders.forEach(f => pool.readmit(f));
        else if (running())
            tell("readmit", {
                folders: folders
            });
    }
    Component {
        id: vacateComp

        // one drive's wait. A server that heeds nothing is killed 6 s after
        // it is told to stop (LanguageClient), so this is past that
        Timer {
            id: wait

            property var left: []
            property var then

            function finish(): void {
                stop();
                then();
                destroy();
            }

            interval: 7000
            running: true
            onTriggered: {
                Logger.warn("editor", `language servers still running in ${left.join(", ")}`);
                finish();
            }

            readonly property Connections heard: Connections {
                target: proc

                function onVacated(folder: string): void {
                    if (!wait.left.includes(folder))
                        return;
                    wait.left = wait.left.filter(f => f !== folder);
                    if (wait.left.length === 0)
                        wait.finish();
                }
            }
        }
    }
    // format on save, flipped from the editor's EDIT menu: kept in
    // shell.json. "" or why it couldn't be written
    function toggleFormatOnSave(): string {
        const why = ShellJson.put("editor.formatOnSave", !Config.editor.formatOnSave);
        if (why !== "")
            Toasts.show("Procedures", why, "error", "error", -1, Procedures.toastFrom);
        return why;
    }
    Binding {
        target: CodeFiles
        property: "maxBytes"
        value: Math.max(1, Config.editor.maxFileMiB) * 1048576
    }

    // ---- the session: $XDG_STATE_HOME/criticality/procedures.json -----------
    // {root, rootChosen, workspace (its file), files: [{path, line, column, fresh}], active (a
    // path), split: {dir, other, otherFirst, viewKeys} or null, tree, vty,
    // treeWidth, vtyHeight, expanded: [...]}
    property var keep: null

    function session(): var {
        // (a copy: the editor may change what it is given)
        const v = sessionFile.value;
        return v && typeof v === "object" ? JSON.parse(JSON.stringify(v)) : null;
    }
    // the editor's state, written a second after the last change
    function remember(state: var): void {
        if (apart)
            return;
        keep = state;
        if (state)
            sessionFile.save(state);
    }

    // it goes between the editor's process and the core as one message,
    // which can't be longer than this (services/IpcQueue.qml)
    function fits(data: var): bool {
        return encodeURIComponent(JSON.stringify(data)).length < 120000;
    }
    // what waits to be written, now: the shell, or the editor's process, is
    // to end
    function settle(): void {
        settling();
        sessionFile.flush();
    }
    signal settling
    Connections {
        target: LastCall

        function onCalled(): void {
            proc.settle();
        }
    }

    // (the shell's own: read at the start only)
    StateFile {
        id: sessionFile

        name: "procedures.json"
        tag: "editor"
        follow: false
        indent: 1
        newline: true
        delay: 1000
    }

    //@ if env("CRITICALITY_ROLE") !== "app"
    // ---- the editor's own process ------------------------------------------
    // a word for it (services/AppProcess.qml); `open` waits for it to be up
    function tell(what: string, data: var): void {
        AppProcesses.find("editor")?.tell(what, data);
    }
    // it is there to be told
    function running(): bool {
        return (AppProcesses.find("editor")?.pid ?? 0) > 0;
    }
    // What it says (ShellApp.hears):
    //   ready                 up, and to be given what it shares with here
    //   files {files, unsaved}  its open files, for `editor unsaved`
    //   clip {paths, cut}     files cut or copied in its tree
    //   reveal {path, dir}    a file or a folder to show in the file manager
    //   git {path}            a repository to show in the git console
    //   vacated {folder}      no language server runs in it any more
    function hear(what: string, data: var): void {
        if (what === "ready") {
            openFiles = [];
            unsaved = 0;
            clipTold = "";
            if (Files.clip.paths.length > 0)
                tellClip();
        } else if (what === "files") {
            openFiles = data.files ?? [];
            unsaved = data.unsaved ?? 0;
        } else if (what === "clip") {
            clipTold = JSON.stringify(data);
            Files.clip = data;
        } else if (what === "reveal") {
            if (data.dir === true)
                Files.openFolder(data.path);
            else
                Files.reveal(data.path);
        } else if (what === "git")
            GitConsole.show(data.path);
        else if (what === "vacated")
            vacated(data.folder);
    }
    onGitWanted: path => GitConsole.show(path)
    // the clipboard of files is one, in Fuel handling and in the editor's
    // tree: each end tells the other of a change of its own
    property string clipTold: ""
    function tellClip(): void {
        const clip = Files.clip;
        const text = JSON.stringify(clip);
        if (text === clipTold || !running())
            return;
        clipTold = text;
        tell("clip", fits(clip) ? clip : {
            paths: [],
            cut: false
        });
    }
    Connections {
        target: proc.apart ? Files : null

        function onClipChanged(): void {
            proc.tellClip();
        }
        // a file open there renamed or moved in Fuel handling: its buffer
        // goes with it (only those are told, not a job's every path)
        function onFinished(words: string, cmd: var, code: int): void {
            if (code !== 0 || !proc.running())
                return;
            for (const [from, to] of Files.moves(cmd))
                if (proc.openFiles.some(f => proc.inside(f.path, from)))
                    proc.tell("moved", {
                        from: from,
                        to: to
                    });
        }
    }

    // the bench: out of the assistant plate on the focused screen (on a
    // file or a folder if given; without one, in or out). With the
    // assistant off there is no plate, and with the editor in a process of
    // its own the bench can't hold it: the window instead.
    function bench(path: string): void {
        if (!Config.editor.enabled)
            return;
        if (!Config.assistant.enabled || apart) {
            if (path)
                show(path);
            else
                toggle();
            return;
        }
        started = true;
        // The assistant's window, when that is where the assistant is: it
        // has the keyboard (Hyprland says), or no plate is out. With the
        // plate out and the window not in use, the plate's bench as ever.
        if (Assistant.windowOpen && (Assistant.windowToplevel?.activated === true || !Assistant.plateOut)) {
            if (!path && Assistant.windowBench) {
                Assistant.windowBench = false;
                return;
            }
            Assistant.windowBench = true;
            Assistant.summonWindow(false, "");
            // a path is for this host: it takes the editor if another has it
            if (assistantSeat && seat !== assistantSeat)
                claim(assistantSeat);
            if (path)
                open(path, -1, 0);
            return;
        }
        ShellState.editorBenchRequested(!path, expand(path));
    }
    // why a path from IPC can't be used: the shell's working folder isn't
    // the caller's, so a relative one would be read from the wrong place
    function unplaced(path: string): string {
        const p = expand(path);
        return p === "" || p.startsWith("/") ? "" : "Give the path from / or ~ (the shell doesn't know your working folder): " + path;
    }

    // ---- IPC and shortcuts -----------------------------------------------
    IpcHandler {
        target: "editor"

        // PROCEDURES, the text editor, in its window
        function toggle(): void {
            proc.toggle();
        }
        function close(): void {
            proc.close();
        }
        // open it, on a folder (the tree's root) or a file ("" as it was). For
        // open, openAt and bench a path starts from / or ~ ("$PWD/x" for here)
        function open(path: string): string {
            const why = proc.unplaced(path);
            if (why === "")
                proc.show(path);
            return why;
        }
        // open a file at a line (from 1)
        function openAt(path: string, line: int): string {
            const why = proc.unplaced(path);
            if (why !== "" || !Config.editor.enabled)
                return why;
            Windows.summon("editor", false);
            if (proc.windowSeat && proc.seat !== proc.windowSeat)
                proc.claim(proc.windowSeat);
            proc.open(path, Math.max(0, line - 1), 0);
            return "";
        }
        // the editor on the bench out of the assistant plate on the focused
        // screen (the plate comes out too), or beside the conversation in the
        // assistant's window while that is where the assistant is, on that
        // file or folder; "" brings it out or puts it back (the editor's
        // window, with assistant.enabled off)
        function bench(path: string): string {
            const why = proc.unplaced(path);
            if (why === "")
                proc.bench(path);
            return why;
        }
        // paths with unsaved edits, one per line
        function unsaved(): string {
            if (proc.apart && !proc.running())
                return "";
            return proc.openFiles.filter(f => f.modified).map(f => f.path).join("\n");
        }
    }

    GlobalShortcut {
        appid: "criticality"
        name: "editor"
        description: "Show or hide the text editor (Procedures)"
        onPressed: proc.toggle()
    }
    GlobalShortcut {
        appid: "criticality"
        name: "editorBench"
        description: "The text editor (Procedures) out of the assistant plate, or back"
        onPressed: proc.bench("")
    }
    //@ endif
}
