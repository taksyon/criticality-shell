// modules/settings/Store.qml
import QtQuick
import Quickshell.Io
import Criticality
import qs.config
import qs.services

// The settings window's copy of shell.json. It reads the file itself (not
// Config's parsed view), so what it writes back is the file as it was with
// one key changed: the keys keep their order and anything the shell doesn't
// know stays. Config watches the same file, so a change here is live as
// soon as it is written.
//
// A key this machine has its own value of (its entry of `hosts`) reads and
// is set there; hostOnly() gives a key such a value, shared() takes it away
// so the shared one applies again.
//
// Before a write the file as it stood is kept (SettingsSnapshots: one copy
// a minute at the most); goBack() puts one of those copies back.
Item {
    id: root

    required property var schema

    // the file, parsed; a key that isn't in it reads as its default
    property var doc: ({})
    // bumped on every change, for bindings to follow
    property int rev: 0
    // the file can't be written (a link into the Nix store, say)
    property bool readOnly: false
    // the file is there but isn't JSON: nothing is written over it
    property string broken: ""
    property bool pending: false
    property real savedAt: 0

    // this machine's name, as Config looks its entry of `hosts` up
    readonly property string host: Config.hostName

    // { key, path, before, after, at }: `path` where in the file it was
    // written (["hosts", host, ...] for this machine's own), `before`
    // undefined for a key that wasn't there. A step of several is
    // { batch: [...] }, and the whole file gone back to an earlier copy
    // { whole: true, before, after } (both the file, parsed)
    property var undone: []
    property var redone: []
    readonly property bool canUndo: undone.length > 0
    readonly property bool canRedo: redone.length > 0

    readonly property int changed: {
        rev;
        return schema.fields.filter(fd => !same(value(fd.k), fd.d)).length;
    }

    function same(a: var, b: var): bool {
        return JSON.stringify(a) === JSON.stringify(b);
    }

    // where a change of the key goes: this machine's entry when it has
    // the key, the shared key otherwise
    function where(key: string): var {
        return Config.writtenAt(doc, key);
    }

    // this machine has a value of its own for the key
    function hosted(key: string): bool {
        rev;
        return Config.hosted(doc, key);
    }

    // the key as the file has it for this machine (its own value, laid
    // over the shared one as Config does), or undefined
    function raw(key: string): var {
        const mine = Config.valueIn(doc, where(key));
        if (!hosted(key))
            return mine === undefined ? Config.formerly(doc, key) : mine;
        return Config.laid(Config.valueIn(doc, key.split(".")), mine);
    }

    // a key's value: the file's, or the default
    function value(key: string): var {
        rev;
        const v = raw(key);
        return v === undefined ? schema.byKey[key]?.d : v;
    }

    // the value every other machine has (the shared key, or the default)
    function sharedValue(key: string): var {
        rev;
        const v = Config.valueIn(doc, key.split("."));
        return v === undefined ? schema.byKey[key]?.d : v;
    }

    function isDefault(key: string): bool {
        return same(value(key), schema.byKey[key]?.d);
    }

    // the value at `path` of the file (undefined takes it out)
    function put(path: var, v: var): void {
        const next = JSON.parse(JSON.stringify(doc));
        Config.putIn(next, path, v);
        doc = next;
    }

    function commit(): void {
        rev++;
        pending = true;
        writer.restart();
    }

    // what is written for the key to come to `v` here: `v` itself, or in
    // this machine's entry a null for each key of the shared map that `v`
    // has lost (written as the map alone, the merge would put it back)
    function written(key: string, v: var): var {
        return hosted(key) ? Config.entryValue(Config.valueIn(doc, key.split(".")), v) : v;
    }

    function set(key: string, v: var): void {
        if (readOnly || broken || same(value(key), v))
            return;
        step(key, where(key), written(key, v), true);
    }

    // `v` written at `path` as a step of its own, or (joining: a drag, or
    // a word being typed) as part of the last one on the same place: one
    // step, not fifty
    function step(key: string, path: var, v: var, joining: bool): void {
        // through a null in this machine's entry (a section taken out
        // here): the step is the whole section, so undone it is a null
        // again, not the defaults that the write put in its place
        const cut = Config.nullOn(doc, path);
        if (cut > 0) {
            const next = JSON.parse(JSON.stringify(doc));
            Config.putIn(next, path, v);
            path = path.slice(0, cut);
            v = Config.valueIn(next, path);
        }
        const before = Config.valueIn(doc, path);
        const last = undone[undone.length - 1];
        if (joining && last && last.key === key && same(last.path, path) && Date.now() - last.at < 900) {
            last.after = v;
            last.at = Date.now();
        } else {
            undone = [...undone,
                {
                    key: key,
                    path: path,
                    before: before,
                    after: v,
                    at: joining ? Date.now() : 0
                }
            ].slice(-200);
        }
        redone = [];
        put(path, v);
        commit();
    }

    // a value of this machine's own for the key, starting at the one in
    // force; changes to it from here on are this machine's alone
    function hostOnly(key: string): void {
        if (readOnly || broken || !host || hosted(key) || key.split(".")[0] === "hosts")
            return;
        step(key, ["hosts", host].concat(key.split(".")), value(key), false);
    }

    // this machine's own value of the key dropped: the shared one applies
    // here again
    function shared(key: string): void {
        if (readOnly || broken || !hosted(key))
            return;
        step(key, where(key), undefined, false);
    }

    // this machine's own value made the shared one, and its own dropped:
    // every machine without a value of its own has it then. One step
    function shareOwn(key: string): void {
        if (readOnly || broken || !hosted(key) || !canShareOwn(key))
            return;
        const own = where(key);
        const parts = key.split(".");
        const batch = [
            {
                key: key,
                path: parts,
                before: Config.valueIn(doc, parts),
                after: value(key)
            },
            {
                key: key,
                path: own,
                before: Config.valueIn(doc, own),
                after: undefined
            }
        ];
        for (const s of batch)
            put(s.path, s.after);
        undone = [...undone,
            {
                batch: batch
            }
        ].slice(-200);
        redone = [];
        commit();
    }
    // (not a key that is this machine's by a null over its section: that
    // null stands for the section's defaults, and stays)
    function canShareOwn(key: string): bool {
        rev;
        return hosted(key) && Config.nullOn(doc, where(key)) === 0 && Config.valueIn(doc, where(key)) !== null;
    }

    function reset(key: string): void {
        set(key, schema.byKey[key].d);
    }

    // several keys back to their defaults, as one step
    function resetAll(keys: var): int {
        if (readOnly || broken)
            return 0;
        const batch = [];
        for (const key of keys) {
            if (isDefault(key))
                continue;
            const path = where(key);
            batch.push({
                key: key,
                path: path,
                before: Config.valueIn(doc, path),
                after: written(key, schema.byKey[key].d)
            });
        }
        if (batch.length === 0)
            return 0;
        for (const s of batch)
            put(s.path, s.after);
        undone = [...undone,
            {
                batch: batch
            }
        ];
        redone = [];
        commit();
        return batch.length;
    }

    function replay(done: var, forward: bool): void {
        if (done.whole) {
            doc = JSON.parse(JSON.stringify(forward ? done.after : done.before));
        } else {
            for (const s of done.batch ?? [done])
                put(s.path, forward ? s.after : s.before);
        }
        commit();
    }

    // what going back to a copy would change: [{ key, now, then }]
    // (SettingsSnapshots.differences), or null for a copy that is gone or
    // can't be read
    function differsFrom(name: string): var {
        rev;
        const then = SettingsSnapshots.docOf(name);
        return then === null ? null : SettingsSnapshots.differences(doc, then);
    }

    // the whole file back to how a copy has it, as one step (Ctrl+Z
    // undoes it). How it stands now is kept as a copy first, whatever was
    // kept last, and nothing is changed if that copy can't be written.
    // Returns "" or why not
    function goBack(name: string): string {
        if (readOnly || broken)
            return "shell.json can't be written";
        const then = SettingsSnapshots.docOf(name);
        if (then === null)
            return "that copy can't be read";
        if (same(then, doc))
            return "";
        // (a change still on its way out is part of how it stands)
        if (SettingsSnapshots.keepNow(pending ? JSON.stringify(doc, null, 4) + "\n" : "") === "")
            return "how it stands now couldn't be kept first";
        undone = [...undone,
            {
                whole: true,
                before: doc,
                after: JSON.parse(JSON.stringify(then))
            }
        ].slice(-200);
        redone = [];
        doc = JSON.parse(JSON.stringify(then));
        commit();
        return "";
    }

    function undo(): void {
        if (!canUndo || readOnly)
            return;
        const last = undone[undone.length - 1];
        // (closed: a later change to the same key is its own step)
        last.at = 0;
        undone = undone.slice(0, -1);
        redone = [...redone, last];
        replay(last, false);
    }

    function redo(): void {
        if (!canRedo || readOnly)
            return;
        const next = redone[redone.length - 1];
        redone = redone.slice(0, -1);
        undone = [...undone, next];
        replay(next, true);
    }

    function reload(): void {
        file.reload();
    }

    function read(text: string): void {
        // our own edit is still on its way out: the file is behind
        if (pending)
            return;
        let next;
        try {
            next = text.trim() ? JSON.parse(text) : {};
        } catch (e) {
            broken = String(e);
            return;
        }
        if (next === null || typeof next !== "object" || Array.isArray(next)) {
            broken = "not a JSON object";
            return;
        }
        broken = "";
        if (same(next, doc))
            return;
        doc = next;
        rev++;
    }

    // a read asked for while one is under way is not begun (FileView), so
    // a second save right after the first would be missed: the file is
    // read a moment after its last change, and once more when it changed
    // again during the read (as config/Config.qml does)
    property int changes: 0
    property int readAt: 0
    property bool reading: false

    Timer {
        id: reread

        interval: 30
        onTriggered: {
            if (root.reading)
                return;
            root.readAt = root.changes;
            root.reading = true;
            file.reload();
        }
    }

    Timer {
        id: writer

        interval: 220
        onTriggered: {
            // (how it stands is kept first, to go back to)
            SettingsSnapshots.before();
            file.setText(JSON.stringify(root.doc, null, 4) + "\n");
        }
    }
    // (the shell stopped inside that moment)
    Connections {
        target: LastCall

        function onClosing(): void {
            if (writer.running) {
                writer.stop();
                writer.triggered();
            }
            file.waitForJob();
        }
    }

    // shut before a change was written (the timer goes with the window):
    // written now, before it goes
    Component.onDestruction: {
        if (!pending)
            return;
        file.blockWrites = true;
        SettingsSnapshots.before();
        file.setText(JSON.stringify(doc, null, 4) + "\n");
    }

    FileView {
        id: file

        path: Config.path
        watchChanges: true
        printErrors: false
        onFileChanged: {
            root.changes++;
            reread.restart();
        }
        onLoaded: {
            root.reading = false;
            root.read(text());
            if (root.changes !== root.readAt)
                reread.restart();
        }
        onLoadFailed: err => {
            root.reading = false;
            if (root.changes !== root.readAt)
                reread.restart();
            // no file yet: every key at its default, and the first change
            // writes one
            if (err === FileViewError.FileNotFound)
                root.read("");
            else
                root.broken = FileViewError.toString(err);
        }
        onSaved: {
            // (a save drops a read under way, whose end is never told)
            root.reading = false;
            if (root.changes !== root.readAt)
                reread.restart();
            root.pending = false;
            root.savedAt = Date.now();
        }
        onSaveFailed: err => {
            root.reading = false;
            root.pending = false;
            root.readOnly = true;
            Logger.warn("settings", `couldn't write ${Config.path}: ${FileViewError.toString(err)}`);
            // show what is really there again
            Qt.callLater(() => file.reload());
        }
    }

    // asked before anything is changed, so the controls can be shown locked
    Process {
        running: true
        command: ["sh", "-c", "f=$(readlink -f -- \"$1\") || exit 1; if [ -e \"$f\" ]; then [ -w \"$f\" ]; else [ -w \"$(dirname -- \"$f\")\" ]; fi", "sh", Config.path]
        onExited: code => root.readOnly = code !== 0
    }
}
