// services/VideoTrim.qml
pragma Singleton

import QtQuick
import Quickshell
import Criticality

// TRIM VIDEO, what outlives its window (modules/tools/TrimWindow.qml):
// whether it is out, the video it was asked to open, and the save, which
// goes on with the window shut. The edit itself is the window's
// (modules/tools/TrimEdit.qml), and ffmpeg's work is VideoExport's.
Singleton {
    id: root

    property bool open: false
    // the edit's first video, or the one just asked for ("": none, and the
    // window shows its list)
    property string file: ""
    // a video to open (a whole path), which the window has yet to take
    property string wanted: ""
    // the window's keys and what they hold, its edit (`edit`), its list
    // (`fileList`) and its deck (`fileDeck`), while it is out (for the rig)
    property var pane: null

    readonly property bool busy: exporter.busy
    readonly property bool copying: exporter.copying
    // the video a save under way is of, and how far it has come, 0 to 1
    readonly property string source: exporter.source
    readonly property real progress: exporter.progress
    // The last save that ended, for the line under the deck: {source, path,
    // over, why}. `path` is the file, "" with `why` where it came to
    // nothing (`why` "" too: it was cancelled).
    property var last: null

    // a save has ended with a file; `over`: in the source's place
    signal saved(string source, string path, bool over)

    // Out on that video (a whole path), or with "" on what it shows.
    function show(path: string): void {
        if (path) {
            file = path;
            wanted = path;
        }
        Windows.summon("trim", false);
    }

    function close(): void {
        open = false;
        file = "";
        wanted = "";
        last = null;
    }

    // a file's name as it is shown, in one line whatever is in it
    function nameOf(path: string): string {
        return path.slice(path.lastIndexOf("/") + 1).replace(/\s+/g, " ");
    }

    // what a save of these clips would be (VideoExport.plan)
    function plan(clips: var, out: var): var {
        return exporter.plan(clips, out);
    }

    function save(clips: var, out: var, over: bool): void {
        if (busy)
            return;
        last = null;
        exporter.start(clips, out, over);
    }

    function cancel(): void {
        exporter.cancel();
    }

    VideoExport {
        id: exporter

        onDone: (source, path, over, note) => {
            root.last = {
                source: source,
                path: path,
                over: over,
                why: note
            };
            Sounds.play("copy");
            Toasts.show(over ? "Video trimmed" : "Video saved", note ? note + ". Saved: " + path : path, "content_cut", note ? "warn" : "ok", -1);
            root.saved(source, path, over);
        }
        onFailed: (source, why) => {
            root.last = {
                source: source,
                path: "",
                over: false,
                why: why
            };
            Sounds.play("toast-error");
            Toasts.show("Video not saved", why, "content_cut", "error", -1);
        }
        onCancelled: source => {
            root.last = {
                source: source,
                path: "",
                over: false,
                why: ""
            };
        }
    }
}
