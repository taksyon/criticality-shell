// services/PictureViewer.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// RADIOGRAPHY, the picture viewer (modules/pictures): which picture is
// up, and what is known of it before a pixel is decoded. A small program
// (services/picture-facts.py) reads the file's head for its size and
// whether it moves, and lists the pictures of its folder, so that the
// window can ask the decoder for no more than a screen of a large one and
// step to the ones beside it. A picture is untrusted: its path is only
// ever an argument, and nothing of it is read here but by Qt's decoders,
// off the GUI thread (the window's Image).
// Pictures open in it desktop-wide while files.pictureDefault is on
// (PictureDefault, below).
//   crit-shell ipc call pictures toggle | open <path> | next | previous | close
Singleton {
    id: root

    property bool open: false
    // the picture asked for: its absolute path ("" none)
    property string path: ""
    readonly property string name: path.slice(path.lastIndexOf("/") + 1)
    readonly property string folder: path.slice(0, path.lastIndexOf("/")) || (path ? "/" : "")

    // What the head of `shown` said, all at once: `serial` counts each
    // answer up, and the window draws `shown`, not `path`, so the picture
    // before stays up until this one is known.
    property int serial: 0
    property string shown: ""
    property bool gone: false
    property real bytes: 0
    // its size in its own pixels, as it is shown (0: the head did not say)
    property size natural: Qt.size(0, 0)
    // more than one frame: it plays
    property bool moving: false
    // the pictures of its folder, by name as a file manager sorts them
    property var names: []
    readonly property int index: names.indexOf(name)

    // the window's pane while it is up (modules/pictures/PicturePane)
    property var pane: null

    // the endings of what Qt reads as a picture here (AVIF, TIFF and the
    // like only with their plugin: one it can't read says so on the glass)
    readonly property var kinds: ["png", "jpg", "jpeg", "jpe", "webp", "gif", "svg", "svgz", "bmp", "avif", "ico", "tif", "tiff"]
    function isPicture(p: string): bool {
        const dot = p.lastIndexOf(".");
        return dot > p.lastIndexOf("/") && kinds.includes(p.slice(dot + 1).toLowerCase());
    }

    function show(p: string): void {
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("pictures", false);
        if (p)
            load(p);
    }

    // back after a restart of the shell (ShellApp.resumes); a file gone
    // since is not opened
    function resume(c: var): void {
        const p = String(c.path ?? "");
        if (p.startsWith("/") && FileFacts.exists(p))
            load(p);
    }

    // a path made absolute (a relative one is the home folder's)
    function absolute(p: string): string {
        let s = String(p).trim();
        if (s.startsWith("file://"))
            s = decodeURIComponent(s.slice(7));
        if (s.startsWith("~/"))
            s = Quickshell.env("HOME") + s.slice(1);
        return s === "" || s.startsWith("/") ? s : Quickshell.env("HOME") + "/" + s;
    }

    // `p` up; the same one again reads it anew (it changed on disk)
    function load(p: string): void {
        const a = absolute(p);
        if (a === "")
            return;
        path = a;
        ask();
    }

    // the picture so many on in its folder (it stops at the ends); true
    // when there was one
    function step(by: int): bool {
        if (index < 0 || names.length === 0)
            return false;
        const to = Math.max(0, Math.min(names.length - 1, index + by));
        if (to === index)
            return false;
        load((folder === "/" ? "" : folder) + "/" + names[to]);
        return true;
    }

    function shut(): void {
        open = false;
    }
    // (up again, it is read anew: the file may be another by now)
    onOpenChanged: if (open && path !== "")
        ask()

    // one answer at a time; asked again if the picture changed meanwhile
    property bool again: false
    function ask(): void {
        if (facts.running) {
            again = true;
            return;
        }
        facts.asked = path;
        facts.said = false;
        facts.command = ["setpriv", "--pdeathsig", "TERM", Quickshell.env("CRITICALITY_PYTHON") || "python3", Quickshell.shellDir + "/services/picture-facts.py", path].concat(kinds);
        facts.running = true;
    }
    function take(o: var): void {
        if (!open || o.path !== path)
            return;
        gone = o.gone === true;
        bytes = Number(o.bytes) || 0;
        natural = Qt.size(Math.max(0, Number(o.w) || 0), Math.max(0, Number(o.h) || 0));
        moving = o.moving === true;
        names = Array.isArray(o.names) ? o.names : [];
        shown = path;
        serial++;
    }

    Process {
        id: facts

        property string asked: ""
        property bool said: false

        stdout: StdioCollector {
            onStreamFinished: {
                let o = null;
                try {
                    o = JSON.parse(text);
                } catch (e) {}
                if (!o)
                    return;
                facts.said = true;
                root.take(o);
            }
        }
        onExited: {
            // (no Python: the picture is shown all the same, with nothing
            // known of it or of its folder until it is decoded)
            if (!said)
                root.take({
                    path: asked,
                    gone: !FileFacts.exists(asked)
                });
            if (root.again) {
                root.again = false;
                if (root.open && root.path !== "")
                    root.ask();
            }
        }
    }

    // What pictures open in, by files.pictureDefault: only the kinds Qt
    // reads here. PNG, JPEG, GIF and BMP it always does; the rest come
    // with plugins, looked for by name once, where Qt looks for them.
    property var plugins: null
    readonly property var pluginKinds: ({
            svg: ["image/svg+xml", "image/svg+xml-compressed"],
            webp: ["image/webp"],
            avif: ["image/avif"],
            tiff: ["image/tiff"],
            ico: ["image/vnd.microsoft.icon", "image/x-icon"]
        })
    readonly property var mimeKinds: ["image/png", "image/jpeg", "image/gif", "image/bmp", "image/x-bmp", "image/x-ms-bmp"].concat(...Object.keys(pluginKinds).filter(k => (plugins ?? []).some(n => n.includes(k))).map(k => pluginKinds[k]))
    readonly property bool defaultWanted: Config.files.pictureDefault
    onDefaultWantedChanged: if (defaultWanted && plugins === null)
        look.running = true
    Component.onCompleted: if (defaultWanted)
        look.running = true

    Process {
        id: look

        command: ["sh", "-c", 'IFS=:; for d in $QT_PLUGIN_PATH /usr/lib/qt6/plugins /usr/lib64/qt6/plugins /usr/lib/x86_64-linux-gnu/qt6/plugins; do [ -d "$d/imageformats" ] && ls -- "$d/imageformats"; done; true']
        stdout: StdioCollector {
            onStreamFinished: root.plugins = text.split("\n").filter(n => n !== "")
        }
    }
    MimeFirst {
        wanted: root.defaultWanted
        // (on, the list waits for the plugins: a shell starting with the
        // viewer in it must not take it out and put it back)
        ready: !root.defaultWanted || root.plugins !== null
        entry: "criticality-pictures.desktop"
        what: "pictures"
        glyph: "image"
        kinds: root.mimeKinds
    }

    IpcHandler {
        target: "pictures"

        // radiography, the picture viewer: a picture fitted to the
        // window, zoomed by the wheel or a pinch about the pointer and
        // moved by a drag
        function toggle(): void {
            if (root.open)
                Windows.summon("pictures", true);
            else
                root.show("");
        }
        function close(): void {
            root.shut();
        }
        // open it, with a picture ("" as it was)
        function open(path: string): void {
            root.show(path);
        }
        // the next picture of the folder, and the one before
        function next(): void {
            root.step(1);
        }
        function previous(): void {
            root.step(-1);
        }
    }
}
