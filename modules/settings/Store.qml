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

    // { key, before, after, at }: `before` undefined for a key that wasn't
    // in the file. A step of several is { batch: [...] }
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

    function raw(key: string): var {
        let o = doc;
        for (const part of key.split(".")) {
            if (o === null || typeof o !== "object" || Array.isArray(o))
                return undefined;
            o = o[part];
        }
        return o;
    }

    // a key's value: the file's, or the default
    function value(key: string): var {
        rev;
        const v = raw(key);
        return v === undefined ? schema.byKey[key]?.d : v;
    }

    function isDefault(key: string): bool {
        return same(value(key), schema.byKey[key]?.d);
    }

    function put(key: string, v: var): void {
        const next = JSON.parse(JSON.stringify(doc));
        const parts = key.split(".");
        let o = next;
        for (const part of parts.slice(0, -1)) {
            if (o[part] === null || typeof o[part] !== "object" || Array.isArray(o[part]))
                o[part] = {};
            o = o[part];
        }
        if (v === undefined)
            delete o[parts[parts.length - 1]];
        else
            o[parts[parts.length - 1]] = v;
        doc = next;
    }

    function commit(): void {
        rev++;
        pending = true;
        writer.restart();
    }

    function set(key: string, v: var): void {
        if (readOnly || broken || same(value(key), v))
            return;
        const before = raw(key);
        const last = undone[undone.length - 1];
        // a drag, or a word being typed: one step, not fifty
        if (last && last.key === key && Date.now() - last.at < 900) {
            last.after = v;
            last.at = Date.now();
        } else {
            undone = [...undone,
                {
                    key: key,
                    before: before,
                    after: v,
                    at: Date.now()
                }
            ].slice(-200);
        }
        redone = [];
        put(key, v);
        commit();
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
            batch.push({
                key: key,
                before: raw(key),
                after: schema.byKey[key].d
            });
        }
        if (batch.length === 0)
            return 0;
        for (const step of batch)
            put(step.key, step.after);
        undone = [...undone,
            {
                batch: batch
            }
        ];
        redone = [];
        commit();
        return batch.length;
    }

    function replay(step: var, forward: bool): void {
        for (const s of step.batch ?? [step])
            put(s.key, forward ? s.after : s.before);
        commit();
    }

    function undo(): void {
        if (!canUndo || readOnly)
            return;
        const step = undone[undone.length - 1];
        // (closed: a later change to the same key is its own step)
        step.at = 0;
        undone = undone.slice(0, -1);
        redone = [...redone, step];
        replay(step, false);
    }

    function redo(): void {
        if (!canRedo || readOnly)
            return;
        const step = redone[redone.length - 1];
        redone = redone.slice(0, -1);
        undone = [...undone, step];
        replay(step, true);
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
        onTriggered: file.setText(JSON.stringify(root.doc, null, 4) + "\n")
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
