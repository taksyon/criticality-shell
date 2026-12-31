// services/ShellJson.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// One setting written to shell.json from outside the settings window (the
// bar dragged to another edge). The file is read, given the one change and
// written back whole, as the settings window does it: the other keys stay
// as they were, in their order. Config reads the file again as it changes.
// A key this machine has in its entry of `hosts` is changed there, not in
// the shared part (Config.writtenAt).
//
// It also keeps the bar's size for each edge (bar.sideSizes). However the
// bar moves (dragged, the settings window's Side, the file edited), the
// size it stood at on the edge it left is kept for that edge, and the
// width (up a side) or height (along the top or bottom) it had last on the
// edge it comes to is put back, unless that was changed along with the
// side. An edge it has never stood on keeps bar.width or bar.height as
// they are. The sizes are written where bar.side is: into this machine's
// entry of `hosts` when that holds the side.
Singleton {
    id: root

    // (touched from shell.qml, so the bar's sizes are kept from the start)
    readonly property bool armed: true

    // the bar as it stood before the change now being looked at
    property string lastSide: ""
    property int lastWidth: 0
    property int lastHeight: 0

    function upright(side: string): bool {
        return side !== "top" && side !== "bottom";
    }

    function snapshot(): void {
        lastSide = Config.bar.side;
        lastWidth = Config.bar.width;
        lastHeight = Config.bar.height;
    }

    // after every change of the three has come in (a reload of the file
    // sets them one by one, in no set order)
    function settle(): void {
        const side = Config.bar.side;
        const from = lastSide;
        if (!from || side === from) {
            snapshot();
            return;
        }
        const changes = {};
        changes["bar.sideSizes." + from] = upright(from) ? lastWidth : lastHeight;
        const dim = upright(side) ? "width" : "height";
        const was = dim === "width" ? lastWidth : lastHeight;
        const kept = Config.bar.sideSizes[side] ?? 0;
        // put back what it had there, unless the size came with the move
        if (kept >= 40 && Config.bar[dim] === was && kept !== was) {
            // at once; the file's change follows and says the same
            Config.bar[dim] = kept;
            changes["bar." + dim] = kept;
        }
        snapshot();
        if (Config.bar.sideSizes[from] === changes["bar.sideSizes." + from] && !changes["bar." + dim])
            return;
        // the sizes go where the side is kept: a machine whose entry of
        // `hosts` has the side keeps them too, and the others' bars keep
        // their size
        const why = putAll(changes, "bar.side");
        if (why)
            Logger.warn("config", "bar sizes not kept: " + why);
    }

    Component.onCompleted: snapshot()

    Connections {
        target: Config.bar

        function onSideChanged(): void {
            Qt.callLater(root.settle);
        }
        function onWidthChanged(): void {
            Qt.callLater(root.settle);
        }
        function onHeightChanged(): void {
            Qt.callLater(root.settle);
        }
    }

    // the file couldn't be written (a read-only shell.json, from the Nix
    // store say)
    signal failed(string why)

    // `key` is a dotted path ("bar.side"). Returns "" or why not.
    function put(key: string, value: var): string {
        const one = {};
        one[key] = value;
        return putAll(one);
    }

    // several at once, { "dotted.path": value }, in one write. With
    // `along` (a dotted key; may be left out), all of them go where that
    // key is: this machine's entry of `hosts` when it holds the key
    function putAll(changes: var, along: var): string {
        cfg.reload();
        let doc;
        try {
            const text = cfg.text();
            // no file yet: this write makes one. One that can't be read,
            // or is empty (being written in place), is left alone
            if (cfg.unread)
                return "shell.json can't be read: " + cfg.unread;
            if (!cfg.missing && !text.trim())
                return "shell.json is empty";
            doc = cfg.missing ? {} : JSON.parse(text);
        } catch (err) {
            return "shell.json isn't JSON: " + err;
        }
        if (doc === null || typeof doc !== "object" || Array.isArray(doc))
            return "shell.json isn't a JSON object";
        // a key this machine has its own value of (hosts.<name>) is
        // written there, and stays this machine's; any other is shared
        const own = typeof along === "string" && along !== "" && Config.hosted(doc, along);
        for (const key of Object.keys(changes)) {
            const path = own ? ["hosts", Config.hostName].concat(key.split(".")) : Config.writtenAt(doc, key);
            Config.putIn(doc, path, changes[key]);
        }
        // (how it stands is kept first, to go back to)
        SettingsSnapshots.before();
        cfg.setText(JSON.stringify(doc, null, 4) + "\n");
        return "";
    }

    FileView {
        id: cfg

        path: Config.path
        // every read waits for the file: putAll reads it again each time,
        // and blockLoading alone waits only for the first read, so the
        // text after a reload() was the one from before it and what
        // anyone else had written since was lost
        blockAllReads: true
        // written before put() returns, so a second put reads the first
        blockWrites: true
        printErrors: false

        // how the last read went (told before text() returns)
        property bool missing: false
        property string unread: ""

        onLoaded: {
            missing = false;
            unread = "";
        }
        onLoadFailed: err => {
            missing = err === FileViewError.FileNotFound;
            unread = missing ? "" : FileViewError.toString(err);
        }
        onSaveFailed: err => {
            const why = FileViewError.toString(err);
            Logger.warn("config", `couldn't write ${Config.path}: ${why}`);
            Toasts.show("Setting not saved", "shell.json can't be written: " + why, "error", "error", -1);
            root.failed(why);
        }
    }
}
