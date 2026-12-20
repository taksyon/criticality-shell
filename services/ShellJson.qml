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
Singleton {
    id: root

    // the file couldn't be written (a read-only shell.json, from the Nix
    // store say)
    signal failed(string why)

    // `key` is a dotted path ("bar.side"). Returns "" or why not.
    function put(key: string, value: var): string {
        cfg.reload();
        let doc;
        try {
            const text = cfg.text();
            doc = text.trim() ? JSON.parse(text) : {};
        } catch (err) {
            return "shell.json isn't JSON: " + err;
        }
        if (doc === null || typeof doc !== "object" || Array.isArray(doc))
            return "shell.json isn't a JSON object";
        const path = key.split(".");
        let at = doc;
        for (let i = 0; i < path.length - 1; i++) {
            const next = at[path[i]];
            if (next === null || typeof next !== "object" || Array.isArray(next))
                at[path[i]] = {};
            at = at[path[i]];
        }
        at[path[path.length - 1]] = value;
        cfg.setText(JSON.stringify(doc, null, 4) + "\n");
        return "";
    }

    FileView {
        id: cfg

        path: Config.path
        blockLoading: true
        printErrors: false
        onSaveFailed: err => {
            const why = FileViewError.toString(err);
            Logger.warn("config", `couldn't write ${Config.path}: ${why}`);
            Toasts.show("Setting not saved", "shell.json can't be written: " + why, "error", "error", -1);
            root.failed(why);
        }
    }
}
