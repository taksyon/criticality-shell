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
// the plate's EDITOR key, `editor bench` or
// criticality:editorBench bring it out (with the plate, if that was away). Opening the bench takes the
// editor from the window and TAKE in the window takes it back; whichever
// has it not shows a placard. The assistant's own window has the same
// panel beside its conversation (AssistantWindow, Assistant.windowBench):
// the same key, and the same request while that window is where the
// assistant is. Of all the hosts, the last one opened holds the editor.
//
// open() asks the editor for a file or a folder; show() does that in the
// window. A folder becomes the project folder; a file outside the project
// folder moves it to the file's own project (the nearest folder above it
// with a .git, a flake.nix, ...), and so does a file in a project inside
// a root that isn't one itself and wasn't picked (home, at the start).
//   crit-shell ipc call editor toggle | open [path] | openAt <path> <line>
//                              | close | bench [path] | unsaved
Singleton {
    id: proc

    readonly property string home: Quickshell.env("HOME")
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
    // the code zoomed in or out, in px on editor.fontSize (Ctrl+= and
    // Ctrl+-, Ctrl+0 back): every pane's, until the shell restarts
    property int zoom: 0
    function zoomBy(step: int): void {
        const base = Config.editor.fontSize;
        zoom = step === 0 ? 0 : Math.max(6, Math.min(48, base + zoom + step)) - base;
    }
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
        if (!Config.editor.enabled || !Config.editor.openText)
            return false;
        const info = CodeFiles.probe(expand(path));
        return info.exists === true && !info.dir && info.text === true;
    }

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

    // a file (at a line, 0-based) or a folder, in whichever host has the
    // editor; it is made if need be
    function open(path: string, line: int, column: int): void {
        if (!Config.editor.enabled)
            return;
        started = true;
        path = expand(path);
        if (!path)
            return;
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
        if (info.dir) {
            root = path;
            rootChosen = true;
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
    // {root, rootChosen, files: [{path, line, column, fresh}], active (a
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
        keep = state;
        if (state)
            sessionFile.save(state);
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

    // the bench: out of the assistant plate on the focused screen (on a
    // file or a folder if given; without one, in or out). With the
    // assistant off there is no plate: the window instead.
    function bench(path: string): void {
        if (!Config.editor.enabled)
            return;
        if (!Config.assistant.enabled) {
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
}
