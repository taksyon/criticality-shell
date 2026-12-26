// services/StateFile.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// One state file of the shell's, a JSON file (or a plain text one) in its
// state dir ($XDG_STATE_HOME/criticality), read and written by the rules
// below. A service keeps its own state and its own format; this holds how
// the file is read, written and read again, once for all of them.
//
//   StateFile {
//       id: store
//       name: "apps.json"
//       onTaken: (value, outside) => root.apply(value)
//   }
//   function setView(v) {
//       if (!store.canChange())
//           return false;      // (store.refusal says why, for an IPC reply)
//       view = v;
//       store.save({ view: view, sort: sort });
//   }
//
// The rules (they keep the user's data, so each is there for a reason):
//
// - The start. The file is read as the component is made. No file is an
//   empty start: `taken(null, false)`. What it holds comes to `taken` on
//   the next turn of the event loop, never in the middle of building the
//   service. Until then save() is refused (`ready` false), so nothing a
//   service holds before it has read the file can be written over it.
// - A file that can't be read is refused, never written over. Garbled
//   JSON, JSON of the wrong `shape` (null, a list for an object), empty,
//   half written, a directory, no permission, or gone after it couldn't be
//   read (moved away to be mended): it is left as it is, `broken` says why,
//   a warning goes to the log and a toast says so. While it can't be read
//   the shell refuses changes to it: canChange() and save() return false
//   and do nothing, the first refusal raises a toast (`refusal`, "NAME
//   can't be read: fix it first", is the IPC reply), nothing is written to
//   the path and nothing is held for later. A service that starts on one
//   starts as if there were no file. No .bad copies are made. A change
//   made whether or not it can be written (a side effect, kept by the way)
//   asks canWrite() instead: the same look, but no refusal toast.
// - Once it reads again (mended in place, or a file that reads put back),
//   it is taken as an outside change, `taken(value, true)`, for every file
//   (`follow` or not), and changes are accepted again.
// - Outside changes (another shell, an editor, a script) are read again a
//   moment after the file changes and taken as they are: no merging. The
//   shell's own write read back is not a change: text that is the same as
//   what was last read or written is nothing new.
// - A change meets an outside change it hasn't seen. A service calls
//   canChange() before it changes anything: the file is read there and
//   then, an outside change is taken first (`taken(value, true)`, inside
//   the call), and the change is then made on the file's version. A save
//   still waiting when an outside change comes (inside `delay`, or before
//   the 200 ms reread) is not written over it: the outside version is
//   taken, the save is dropped, and the log and a toast say so ("make it
//   again"). Before each write the file is looked at once more for this.
// - Writes are whole. The text goes to a temporary file in the same
//   folder, which is then renamed over the file (QSaveFile), so a reader,
//   a crash or a power cut sees the old file or the new one, never half
//   of one. The folder is made if it is missing. A save waits `delay` ms
//   for more (each save starts the wait again) and writes only the last;
//   flush() writes a waiting one now. Reads and writes are done there and
//   then (small files): nothing is in flight that a later read could miss.
// - `follow: false` is for state the shell alone keeps (counters, caches,
//   layouts it applies): the file is read at the start and then the
//   shell's state is the truth, so it is not watched and a save writes
//   over an outside change. canChange() still looks at it, so one garbled
//   since the start is refused before the change is made; one that can't
//   be read is refused and watched until it reads, and then taken as above.
// - The format is the service's: `indent` and `newline` say how the value
//   is written (JSON.stringify(value, null, indent), then "\n" or not), so
//   a file keeps the format it had. `json: false` is a text file kept as
//   it is.
// - A component that goes (its window closes, the shell reloads) writes
//   a waiting save first, and so does a shell that is stopped (LastCall).
//
// One of the assistant's files (services/Assistant.qml: assistant.json)
// moves over later; its other two, assistant-live.json (what is under way)
// and assistant-archive.json (the conversations put away), are these.
// shell.json keeps its own rules (services/ShellJson.qml, config/Config.qml,
// modules/settings/Store.qml): it is settings, merged key by key, not state.
Scope {
    id: root

    // a file name in the shell's state dir ("apps.json"); "a/b.json" makes
    // the folder too
    property string name: ""
    // (on one line: check_settings reads it)
    readonly property string dir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality"
    // where it is: set once, before the start (a change later is not followed)
    property string path: name !== "" ? dir + "/" + name : ""
    // false: the value is the file's text as it is
    property bool json: true
    // what a JSON file holds: "object", "array", or "" for any value; one of
    // another shape (null, a list, a number) can't be read
    property string shape: "object"
    // how a value is written: JSON.stringify(value, null, indent), and "\n"
    // after it or not
    property int indent: 0
    property bool newline: false
    // ms a save waits for more saves (each starts the wait again); 0 is the
    // next turn of the event loop
    property int delay: 0
    // false: read at the start only, and the shell's state is the truth
    property bool follow: true
    // the log's category
    property string tag: name.replace(/\.[^.]*$/, "").replace(/[^A-Za-z0-9]+/g, "-") || "state"

    // the start's read has been handed over (taken): saves are taken from here
    readonly property bool ready: d.ready
    // no file there when last looked
    readonly property bool missing: d.missing
    // "", or why the file can't be read; changes are refused while it is set
    readonly property string broken: d.broken
    // what a refused change says (an IPC reply): "" while changes are taken
    readonly property string refusal: d.broken !== "" ? `${root.name || d.path} can't be read: fix it first` : ""
    // what the file holds as far as the shell knows: the last value read or
    // written (null: no file, or one that can't be read). Only read it.
    readonly property var value: d.value
    // a save is waiting
    readonly property bool pending: d.due

    // the file's value: at the start (outside false: null for no file, or
    // for one that can't be read, when `broken` says why), and after
    // another program changed it, or a file that couldn't be read can be
    // again (outside true)
    signal taken(var value, bool outside)

    // Before a change: true when it may be made. The file is looked at
    // now (followed or not), and an outside change not taken yet is taken
    // first, so the change is made on it (with `follow: false` it is only
    // noted, unless the file couldn't be read before). False while the
    // file can't be read, garbled since the last look too: the change is
    // refused (the first refusal raises a toast; `refusal` says why).
    function canChange(): bool {
        if (canWrite())
            return true;
        refuse();
        return false;
    }

    // Before a save made by the way (a side effect: the change is made
    // whether or not it can be written): as canChange(), but no toast says
    // it was refused. False while the file can't be read.
    function canWrite(): bool {
        if (d.ready && d.path !== "" && !d.looking) {
            rereadTimer.stop();
            reread();
        }
        return d.broken === "";
    }

    // Write `value` (after `delay`). False, and nothing waits, before the
    // start's read was handed over, or while the file can't be read (the
    // change is refused, as in canChange).
    function save(value: var): bool {
        if (!d.ready)
            return false;
        if (d.broken !== "") {
            refuse();
            return false;
        }
        d.next = value;
        d.due = true;
        saveTimer.restart();
        return true;
    }

    // a waiting save, written now (a window closing, the shell stopping)
    function flush(): void {
        if (!d.due)
            return;
        saveTimer.stop();
        write();
    }

    QtObject {
        id: d

        // the path read at the start, and followed from then on
        property string path: ""
        property bool started: false
        property bool ready: false
        property bool missing: false
        property string broken: ""
        property var value: null
        // the text on disk as last read or written; null when there is none
        property var seen: null
        // the save waiting, and its value
        property bool due: false
        property var next: null
        // a look under way (taken's handler may call canChange)
        property bool looking: false
        // how the FileView's last read and write went
        property int error: FileViewError.Success
        property int saveError: FileViewError.Success
        // said once each, until the file reads again (or is written)
        property bool refusedTold: false
        property bool writeTold: false
    }

    FileView {
        id: file

        path: d.path
        // every read and write is done before the call returns: nothing is
        // in flight that a later read or write could cut off or miss
        preload: false
        blockAllReads: true
        blockWrites: true
        atomicWrites: true
        printErrors: false
        watchChanges: d.path !== "" && (root.follow || d.broken !== "")
        // (a moment for whoever is writing it to finish)
        onFileChanged: rereadTimer.restart()
        onLoaded: d.error = FileViewError.Success
        onLoadFailed: err => d.error = err
        onSaveFailed: err => d.saveError = err
    }

    Timer {
        id: rereadTimer

        interval: 200
        onTriggered: root.reread()
    }
    Timer {
        id: saveTimer

        interval: Math.max(0, root.delay)
        onTriggered: root.write()
    }
    Timer {
        id: startTimer

        interval: 0
        onTriggered: {
            d.ready = true;
            root.taken(d.value, false);
        }
    }

    // a toast, a moment later (outside whatever is being built)
    function toast(title: string, text: string): void {
        Qt.callLater(() => Toasts.show(title, text, "error", "warn", -1));
    }

    // ---- reading ----------------------------------------------------------

    // the file as it is now: {missing: true}, {why} (can't be read) or {text}
    function readDisk(): var {
        d.error = FileViewError.Success;
        file.reload();
        const t = file.text();
        if (d.error === FileViewError.FileNotFound)
            return {
                missing: true
            };
        if (d.error !== FileViewError.Success)
            return {
                why: FileViewError.toString(d.error)
            };
        return {
            text: t
        };
    }

    // "" when a value is of the shape the file holds, else why not
    function misshapen(v: var): string {
        const what = v === null ? "null" : Array.isArray(v) ? "a list" : typeof v === "object" ? "an object" : "a " + typeof v;
        if (root.shape === "object" && (v === null || typeof v !== "object" || Array.isArray(v)))
            return "it holds " + what + ", not an object";
        if (root.shape === "array" && !Array.isArray(v))
            return "it holds " + what + ", not a list";
        return "";
    }

    // ...and what it holds: kind "missing", "bad" (why, and the text if
    // there was one) or "ok" (text, value)
    function look(): var {
        const r = readDisk();
        if (r.missing)
            return {
                kind: "missing"
            };
        if (r.why !== undefined)
            return {
                kind: "bad",
                why: r.why
            };
        if (!root.json)
            return {
                kind: "ok",
                text: r.text,
                value: r.text
            };
        if (r.text.trim() === "")
            return {
                kind: "bad",
                why: "it is empty",
                text: r.text
            };
        let value;
        try {
            value = JSON.parse(r.text);
        } catch (e) {
            // (the message only: the error's name would read as a QML error)
            return {
                kind: "bad",
                why: "not JSON: " + (e?.message ?? "a parse error"),
                text: r.text
            };
        }
        const wrong = misshapen(value);
        if (wrong !== "")
            return {
                kind: "bad",
                why: wrong,
                text: r.text
            };
        return {
            kind: "ok",
            text: r.text,
            value: value
        };
    }

    // the start: read now, handed over on the next turn
    function begin(): void {
        if (d.started || root.path === "")
            return;
        d.started = true;
        d.path = root.path;
        const r = look();
        if (r.kind === "missing") {
            d.missing = true;
        } else if (r.kind === "bad") {
            d.seen = r.text ?? null;
            hold(r.why);
        } else {
            d.seen = r.text;
            d.value = r.value;
        }
        startTimer.start();
    }

    // the file can't be read: left alone, changes refused, and said once.
    // A save waiting is dropped (refused).
    function hold(why: string): void {
        const first = d.broken === "";
        d.broken = why;
        if (d.due) {
            saveTimer.stop();
            d.due = false;
            d.next = null;
            refuse();
        }
        if (!first)
            return;
        Logger.warn(root.tag, `can't read ${d.path} (${why}): it is left as it is, and changes to it are refused until it can be read`);
        const fresh = !root.json ? "" : root.shape === "array" ? ", or write [] in it to start afresh" : root.shape === "object" ? ", or write {} in it to start afresh" : "";
        toast(`${root.name || d.path} can't be read`, `Left as it is: changes to it are refused, and nothing is written to it, until it reads again. Fix it${fresh}.`);
    }

    // a change refused while the file can't be read: said once
    function refuse(): void {
        if (d.refusedTold)
            return;
        d.refusedTold = true;
        Logger.warn(root.tag, `a change to ${d.path} refused: it can't be read (${d.broken})`);
        toast(root.refusal, "Nothing is written to it, and changes to it are refused, until it reads again.");
    }

    // a change made elsewhere that reads: taken (for a file the shell alone
    // keeps, only noted, unless it couldn't be read before). A save still
    // waiting is dropped: it was made without this.
    function take(r: var): void {
        const was = d.broken;
        d.broken = "";
        d.refusedTold = false;
        d.missing = false;
        if (was !== "")
            Logger.info(root.tag, `${d.path} can be read again: taken, and changes to it are taken again`);
        d.seen = r.text;
        d.value = r.value;
        if (!root.follow && was === "")
            return;
        if (d.due) {
            saveTimer.stop();
            d.due = false;
            d.next = null;
            Logger.warn(root.tag, `${d.path} was changed elsewhere before a change made here was written: the file's version is taken, and the change made here is dropped`);
            toast(`${root.name || d.path} changed elsewhere`, "A change made here at the same moment was not written: the file's version is kept. Make the change again.");
        }
        root.taken(r.value, true);
    }

    // the file changed on disk (a moment ago), or is looked at before a
    // change
    function reread(): void {
        if (!d.ready) {
            rereadTimer.restart();
            return;
        }
        d.looking = true;
        try {
            const r = look();
            if (r.kind === "missing") {
                d.missing = true;
                d.seen = null;
                // (moved away to be mended, most likely: still refused
                // until a file that reads is there)
                if (d.broken !== "" && !d.broken.startsWith("gone")) {
                    Logger.info(root.tag, `${d.path} is gone while it couldn't be read: changes stay refused until a file that reads is there`);
                    d.broken = "gone after it couldn't be read (" + d.broken + ")";
                }
                return;
            }
            d.missing = false;
            if (r.kind === "bad") {
                if (r.text !== undefined)
                    d.seen = r.text;
                hold(r.why);
                return;
            }
            // the shell's own write, or nothing new
            if (r.text === d.seen && d.broken === "")
                return;
            take(r);
        } finally {
            d.looking = false;
        }
    }

    // ---- writing ----------------------------------------------------------

    function textOf(value: var): string {
        return root.json ? JSON.stringify(value, null, Math.max(0, root.indent)) + (root.newline ? "\n" : "") : String(value ?? "");
    }

    // the waiting save, written (saveTimer, flush)
    function write(): void {
        if (!d.due || d.path === "")
            return;
        if (d.broken !== "") {
            hold(d.broken);
            return;
        }
        // looked at first: a change not seen yet isn't written over
        const r = look();
        if (r.kind === "bad") {
            if (r.text !== undefined)
                d.seen = r.text;
            d.missing = false;
            hold(r.why);
            return;
        }
        if (r.kind === "ok" && r.text !== d.seen && root.follow) {
            take(r);
            return;
        }
        const text = textOf(d.next);
        const was = r.kind === "ok" ? r.text : null;
        // (there already, or no file and nothing to write: nothing to do;
        // the FileView wouldn't write it either)
        if (was === text || (was === null && text === "" && !root.json)) {
            d.seen = was;
            d.value = r.kind === "ok" ? r.value : d.next;
            d.missing = was === null;
            d.due = false;
            d.next = null;
            return;
        }
        d.saveError = FileViewError.Success;
        file.setText(text);
        if (d.saveError !== FileViewError.Success) {
            untold(`couldn't write ${d.path}: ${FileViewError.toString(d.saveError)}; the change is written with the next one`);
            return;
        }
        // read back: did it land, and did anyone write in between?
        const back = look();
        if (back.kind === "ok" && back.text === text) {
            d.seen = text;
            // (what was written, not the service's object, which may change)
            d.value = back.value;
            d.missing = false;
            d.due = false;
            d.next = null;
            d.writeTold = false;
            return;
        }
        if (back.kind === "ok" ? back.text === was : (back.kind === "missing" && was === null)) {
            untold(`couldn't write ${d.path}: the file is as it was; the change is written with the next one`);
            return;
        }
        if (back.kind === "bad") {
            if (back.text !== undefined)
                d.seen = back.text;
            d.missing = false;
            hold(back.why);
            return;
        }
        if (back.kind === "missing") {
            // taken away the moment it was written: written again soon
            d.missing = true;
            d.seen = null;
            saveTimer.restart();
            return;
        }
        // someone wrote in between
        if (root.follow) {
            take(back);
        } else {
            d.seen = back.text;
            saveTimer.restart();
        }
    }

    // a write that didn't land: said once, and the save kept waiting
    function untold(said: string): void {
        if (d.writeTold)
            return;
        d.writeTold = true;
        Logger.warn(root.tag, said);
        toast(`${root.name || d.path} can't be written`, "Changes made here aren't kept until it can be.");
    }

    // the shell is going: a waiting save is written (services hand theirs
    // over at the call before this one)
    Connections {
        target: LastCall

        function onClosing(): void {
            root.flush();
        }
    }

    onPathChanged: if (d.started && path !== d.path)
        Logger.warn(root.tag, `${d.path}: the path of a state file is set once; ${path} is not followed`)

    Component.onCompleted: begin()
    // (a window's or a reload's: a waiting save is written)
    Component.onDestruction: {
        try {
            flush();
        } catch (e) {}
    }
}
