// services/Files.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// FUEL HANDLING: the shell's own file manager (modules/files). This holds
// what outlives the window: where it opens, the places down its side, the
// clipboard of files, and the jobs (copy, move, trash, delete) that run on
// them one after another.
//
// Files are moved with the coreutils (cp, mv, mkdir, rm) and put in the
// trash with `gio trash`, so the desktop's trash can give them back. A
// paste over a name already there keeps both (--backup=numbered).
//
// openFolder() is what the rest of the shell calls to show a directory:
// the window here when files.inShell is on, xdg-open (the desktop's own
// file manager) when it is off.
//   crit-shell ipc call files toggle | open [dir] | close
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    property bool windowOpen: false
    // where the left pane goes when the window opens (then cleared)
    property string startPath: ""

    // the files cut or copied: { paths: [...], cut: bool }
    property var clip: ({
            paths: [],
            cut: false
        })

    // a job running, as words for the status line, or ""
    property string busy: ""
    property var queue: []

    // XDG user dirs and GTK bookmarks: [{ name, path, icon }], read as the
    // window opens
    property var xdg: []
    property var bookmarks: []

    function openFolder(p: string): void {
        if (!p)
            return;
        if (Config.files?.inShell ?? false)
            show(p);
        else
            Quickshell.execDetached(["xdg-open", p]);
    }
    function show(p: string): void {
        startPath = p ? p.replace(/^file:\/\//, "") : "";
        windowOpen = true;
        readPlaces();
    }

    function readPlaces(): void {
        dirsFile.reload();
        marksFile.reload();
    }

    // ~/.config/user-dirs.dirs: XDG_MUSIC_DIR="$HOME/Music"
    function parseDirs(text: string): void {
        const icons = {
            DESKTOP: "desktop_windows",
            DOCUMENTS: "description",
            DOWNLOAD: "download",
            MUSIC: "music_note",
            PICTURES: "image",
            VIDEOS: "movie",
            TEMPLATES: "note_stack",
            PUBLICSHARE: "share"
        };
        const out = [];
        for (const line of text.split("\n")) {
            const m = line.match(/^XDG_([A-Z]+)_DIR="(.*)"\s*$/);
            if (!m)
                continue;
            const p = m[2].replace(/^\$HOME/, home);
            if (p === home || p === home + "/")
                continue;
            out.push({
                name: p.slice(p.lastIndexOf("/") + 1),
                path: p,
                icon: icons[m[1]] ?? "folder"
            });
        }
        xdg = out;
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

    // ---- jobs ------------------------------------------------------------
    // a job ended: its words, its command and its exit status (the editor
    // follows its open files through renames and moves)
    signal finished(string words, var cmd, int code)

    function run(words: string, cmd: var): void {
        queue = queue.concat([{
                words: words,
                cmd: cmd
            }]);
        next();
    }
    function next(): void {
        if (job.running || queue.length === 0)
            return;
        const j = queue[0];
        queue = queue.slice(1);
        busy = j.words;
        job.words = j.words;
        job.command = j.cmd;
        job.running = true;
    }

    function base(p: string): string {
        return p.slice(p.lastIndexOf("/") + 1);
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
        transfer(clip.paths, dest, clip.cut);
        if (clip.cut)
            clip = {
                paths: [],
                cut: false
            };
    }
    // copy (or move) paths into dest; a path already in dest is skipped
    // for a move (nothing to do) and doubled for a copy
    function transfer(paths: var, dest: string, move: bool): void {
        const from = move ? paths.filter(p => p.slice(0, p.lastIndexOf("/")) !== dest) : paths;
        if (from.length === 0)
            return;
        const n = from.length === 1 ? base(from[0]) : from.length + " items";
        if (move)
            run("Moving " + n, ["mv", "--backup=numbered", "-t", dest, "--", ...from]);
        else
            run("Copying " + n, ["cp", "-a", "--backup=numbered", "-t", dest, "--", ...from]);
    }
    function rename(path: string, name: string): void {
        if (!name || name.includes("/") || name === base(path))
            return;
        // never over another file, and a refusal is a failure (mv -n
        // would say 0 for a move it skipped)
        run("Renaming " + base(path), ["mv", "--update=none-fail", "-T", "--", path, path.slice(0, path.lastIndexOf("/") + 1) + name]);
    }
    function mkdir(dir: string, name: string): void {
        if (!name || name.includes("/"))
            return;
        run("Making " + name, ["mkdir", "--", dir.replace(/\/$/, "") + "/" + name]);
    }
    function trash(paths: var): void {
        if (paths.length > 0)
            run("Trashing " + (paths.length === 1 ? base(paths[0]) : paths.length + " items"), ["gio", "trash", "--", ...paths]);
    }
    // for good: the pane asks for a hold first
    function remove(paths: var): void {
        if (paths.length > 0)
            run("Deleting " + (paths.length === 1 ? base(paths[0]) : paths.length + " items"), ["rm", "-rf", "--", ...paths]);
    }

    // a file: the editor, for a text file when editor.openText is on;
    // otherwise (and for anything else) the desktop's own app
    function open(path: string): void {
        if (Procedures.takes(path))
            Procedures.show(path);
        else
            Quickshell.execDetached(["xdg-open", path]);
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

    Process {
        id: job

        property string words

        stderr: StdioCollector {
            id: jobErr
        }
        onExited: code => {
            if (code !== 0)
                Toasts.show(job.words + " failed", jobErr.text.trim().split("\n").slice(-2).join(" · ") || "exit " + code, "error", "error", -1);
            root.finished(job.words, job.command, code);
            root.busy = "";
            root.next();
        }
    }

    FileView {
        id: dirsFile

        path: (Quickshell.env("XDG_CONFIG_HOME") || root.home + "/.config") + "/user-dirs.dirs"
        printErrors: false
        preload: false
        onLoaded: root.parseDirs(text())
        onLoadFailed: root.xdg = []
    }
    FileView {
        id: marksFile

        path: (Quickshell.env("XDG_CONFIG_HOME") || root.home + "/.config") + "/gtk-3.0/bookmarks"
        printErrors: false
        preload: false
        onLoaded: root.parseMarks(text())
        onLoadFailed: root.bookmarks = []
    }

    IpcHandler {
        target: "files"

        function toggle(): void {
            if (root.windowOpen)
                root.windowOpen = false;
            else
                root.show("");
        }
        // open, on a directory if one is given
        function open(path: string): void {
            root.show(path);
        }
        function close(): void {
            root.windowOpen = false;
        }
    }
}
