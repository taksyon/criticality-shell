// services/SettingsSnapshots.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// Copies of shell.json as it stood before it was changed, to go back to:
// the last few (settings.snapshots), each a whole file named by its time in
// $XDG_STATE_HOME/criticality/shell-snapshots, so one can be copied back by
// hand too. Not beside shell.json, which may be in a git repo.
//
// One a minute at the most, not one a write: a value dragged, or a
// morning's changes one after another, is one copy of how the file stood
// before. A writer of the shell's (the settings window's Store, ShellJson,
// CalendarSync) calls before() right before it writes, and the copy is on
// the disk, whole, before the write it guards begins (a temporary file
// renamed into place). A change made outside the shell (an editor, git) is
// seen as Config reads the file again: what Config had read before it is
// kept then. A file saved that is not JSON has the last one that was kept
// at once, whatever the minute.
//
// Going back is the settings window's (Store.goBack): it keeps the present
// first (keepNow), so going back can itself be gone back on.
Singleton {
    id: root

    // (touched from shell.qml: changes made with no window open are kept too)
    readonly property bool armed: true

    readonly property string dir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/shell-snapshots"
    // how many are kept; 0 keeps none (those already there stay)
    readonly property int keep: Math.max(0, Config.settings.snapshots)
    // seconds from one copy to the next
    property int every: 60

    // shell.json as it was last read, where that was JSON
    property string seen: ""
    // when the last copy was made, and what it held
    property real keptAt: 0
    property string kept: ""
    // the copies, newest first: { name, at (ms, from the name) }
    property var list: []
    // a copy couldn't be written (said once)
    property bool failed: false
    // parsed copies by name (a copy never changes)
    readonly property var parsedCopies: ({})

    readonly property bool due: Date.now() - keptAt >= every * 1000

    function nameAt(when: var): string {
        return "shell-" + Qt.formatDateTime(when, "yyyy-MM-dd_HH-mm-ss.zzz") + ".json";
    }
    // when a copy was made, from its name (ms), or 0 for a name that is
    // not one of these
    function timeOf(name: string): real {
        const m = name.match(/^shell-(\d{4})-(\d\d)-(\d\d)_(\d\d)-(\d\d)-(\d\d)\.(\d{3})\.json$/);
        return m ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6]), Number(m[7])).getTime() : 0;
    }

    // `text` kept as a copy now. Returns its name, or "" when it could
    // not be written (or nothing is kept). What the last copy holds
    // already is not kept twice.
    function copy(text: string): string {
        if (!text.trim())
            return "";
        if (text === kept && list.length > 0)
            return list[0].name;
        const now = new Date();
        const name = nameAt(now);
        out.failedNow = false;
        out.path = dir + "/" + name;
        out.setText(text);
        if (out.failedNow)
            return "";
        kept = text;
        keptAt = now.getTime();
        list = [
            {
                name: name,
                at: timeOf(name)
            }
        ].concat(list);
        prune();
        return name;
    }

    // called by a writer of shell.json right before it writes: the file
    // as it stands is kept, if a minute has passed since the last copy
    function before(): void {
        if (keep > 0 && seen !== "" && due)
            copy(seen);
    }

    // how it stands now kept whatever the minute and the count (before
    // going back; the window's "Keep a copy now"). `text`: what is about
    // to be written over, where that is not on the disk yet. Returns the
    // copy's name, or "" when it couldn't be written
    function keepNow(text: string): string {
        return copy(text || seen);
    }

    // Config has read the file again
    function fileSeen(text: string): void {
        if (!text.trim() || text === seen)
            return;
        const good = Config.parsed(text) !== null;
        // (a file that is not JSON: the last that was, at once)
        if (keep > 0 && seen !== "" && (due || !good))
            copy(seen);
        if (good)
            seen = text;
    }

    // more than are kept: the oldest go
    function prune(): void {
        if (keep <= 0 || list.length <= keep)
            return;
        const gone = list.slice(keep);
        list = list.slice(0, keep);
        for (const c of gone)
            delete parsedCopies[c.name];
        Quickshell.execDetached(["rm", "-f", "--"].concat(gone.map(c => dir + "/" + c.name)));
    }

    // a copy's text, or ""
    function textOf(name: string): string {
        if (timeOf(name) === 0)
            return "";
        reader.path = dir + "/" + name;
        reader.reload();
        return reader.missing ? "" : reader.text();
    }
    // a copy parsed, or null (gone, or not JSON)
    function docOf(name: string): var {
        if (parsedCopies[name] === undefined) {
            const doc = Config.parsed(textOf(name));
            if (doc === null)
                return null;
            parsedCopies[name] = doc;
        }
        return parsedCopies[name];
    }

    // what differs between two parsed files, key by key: [{ key, now,
    // then }] with `key` dotted ("bar.side", "hosts.box.bar.side") and a
    // side undefined where the key is not there. An object is gone into; a
    // list is one value
    function differences(now: var, then: var): var {
        const out = [];
        const walk = (a, b, path) => {
            if (Config.plain(a) && Config.plain(b)) {
                const keys = Object.keys(a);
                for (const k of Object.keys(b)) {
                    if (!(k in a))
                        keys.push(k);
                }
                for (const k of keys)
                    walk(a[k], b[k], path.concat([k]));
            } else if (Config.plain(a) && b === undefined && Object.keys(a).length > 0) {
                for (const k of Object.keys(a))
                    walk(a[k], undefined, path.concat([k]));
            } else if (Config.plain(b) && a === undefined && Object.keys(b).length > 0) {
                for (const k of Object.keys(b))
                    walk(undefined, b[k], path.concat([k]));
            } else if (JSON.stringify(a) !== JSON.stringify(b)) {
                out.push({
                    key: path.join("."),
                    now: a,
                    then: b
                });
            }
        };
        walk(now, then, []);
        return out;
    }

    // the copies there are: read as the shell starts, and again when the
    // window's list is shown (one taken away by hand is gone from it)
    function refresh(): void {
        if (!lister.running)
            lister.running = true;
    }

    Component.onCompleted: {
        fileSeen(Config.fileText);
        refresh();
    }

    Connections {
        target: Config

        function onFileTextChanged(): void {
            root.fileSeen(Config.fileText);
        }
    }

    Process {
        id: lister

        command: ["ls", "-1", "--", root.dir]
        stdout: StdioCollector {
            onStreamFinished: {
                // (copies made while it ran are in the list already, and
                // may not be in what it read)
                const names = text.split("\n").filter(n => root.timeOf(n) > 0);
                for (const c of root.list) {
                    if (!names.includes(c.name) && c.at >= lister.startedAt)
                        names.push(c.name);
                }
                names.sort().reverse();
                root.list = names.map(n => ({
                            name: n,
                            at: root.timeOf(n)
                        }));
                root.prune();
            }
        }
        property real startedAt: 0
        onStarted: startedAt = Date.now() - 1000
        // (no folder yet: no copies)
        onExited: code => {
            if (code !== 0)
                root.list = root.list.filter(c => c.at >= lister.startedAt);
        }
    }

    FileView {
        id: out

        property bool failedNow: false

        // written whole before copy() returns: a temporary file in the
        // folder, renamed into place
        preload: false
        blockWrites: true
        atomicWrites: true
        watchChanges: false
        printErrors: false
        onSaveFailed: err => {
            failedNow = true;
            if (!root.failed)
                Logger.warn("settings", `couldn't keep a copy of shell.json in ${root.dir}: ${FileViewError.toString(err)}`);
            root.failed = true;
        }
    }

    FileView {
        id: reader

        property bool missing: false

        preload: false
        blockAllReads: true
        watchChanges: false
        printErrors: false
        onLoaded: missing = false
        onLoadFailed: missing = true
    }
}
