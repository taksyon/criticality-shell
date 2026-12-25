// services/Clipboard.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The clipboard history, as cliphist keeps it. The shell only reads it:
// something has to record it, as most setups already do:
//
//   wl-paste --type text --watch cliphist store
//   wl-paste --type image --watch cliphist store
//
// Each entry is cliphist's list line, which it takes back to decode or
// delete one: { line, id, text, image, kind, size, w, h }, newest first.
// Images are decoded into $XDG_RUNTIME_DIR/criticality-clipboard to be
// shown.
Singleton {
    id: root

    property var entries: []
    property bool loaded: false
    // false once cliphist turns out to be missing
    property bool available: true
    readonly property string cacheDir: (Quickshell.env("XDG_RUNTIME_DIR") ?? "/tmp") + "/criticality-clipboard"

    // `paste`: the window that had the keyboard is sent Ctrl+V (or
    // Ctrl+Shift+V, a terminal) once the entry is back on the clipboard
    signal copied(bool paste)

    function refresh(): void {
        if (lister.running)
            lister.again = true;
        else
            lister.running = true;
    }

    function parse(text: string): var {
        const out = [];
        for (const line of text.split("\n")) {
            const tab = line.indexOf("\t");
            // (an entry's id is a number, and it names a file in the
            // cache: nothing else is taken for one)
            if (tab < 1 || !/^[0-9]+$/.test(line.slice(0, tab)))
                continue;
            const preview = line.slice(tab + 1);
            const m = /^\[\[ binary data (.+) (\w+) (\d+)x(\d+) \]\]$/.exec(preview);
            out.push({
                line: line,
                id: line.slice(0, tab),
                text: m ? "" : preview,
                image: !!m,
                kind: m ? m[2].toLowerCase() : "",
                size: m ? m[1] : "",
                w: m ? Number(m[3]) : 0,
                h: m ? Number(m[4]) : 0
            });
        }
        return out;
    }

    // where an image entry is decoded to
    function imagePath(e: var): string {
        return cacheDir + "/" + e.id + "-" + e.size.replace(/\W/g, "") + "." + (e.kind || "img");
    }

    function copy(e: var, paste: bool): void {
        if (!e || copier.running)
            return;
        copier.paste = paste;
        Sounds.play("copy");
        copier.command = ["sh", "-c", 'printf "%s" "$1" | cliphist decode | wl-copy', "sh", e.line];
        copier.running = true;
    }

    function remove(e: var): void {
        if (!e)
            return;
        Sounds.play("dismiss");
        // gone from the list at once; cliphist catches up
        entries = entries.filter(x => x.line !== e.line);
        Quickshell.execDetached(["sh", "-c", 'printf "%s" "$1" | cliphist delete; [ -n "$2" ] && rm -f -- "$2"', "sh", e.line, e.image ? imagePath(e) : ""]);
    }

    function wipe(): void {
        entries = [];
        Quickshell.execDetached(["sh", "-c", 'cliphist wipe; rm -rf -- "$1"', "sh", cacheDir]);
    }

    Process {
        id: lister

        property bool again: false

        command: ["sh", "-c", "command -v cliphist >/dev/null || exit 127; cliphist list"]
        stdout: StdioCollector {
            id: listed
        }
        stderr: StdioCollector {
            id: listErr
        }
        onExited: code => {
            // (an empty history is exit 1, "please store something first")
            if (code === 127 && root.available)
                Logger.info("clipboard", "cliphist isn't installed: no clipboard history");
            else if (code !== 0 && code !== 127 && !listErr.text.includes("store something first"))
                Logger.warn("clipboard", `cliphist list failed, exit ${code}: ${listErr.text.trim()}`);
            root.available = code !== 127;
            root.entries = code === 0 ? root.parse(listed.text) : [];
            root.loaded = true;
            if (again) {
                again = false;
                running = true;
            }
        }
    }

    Process {
        id: copier

        property bool paste: false

        onExited: code => {
            if (code === 0)
                root.copied(paste);
            else
                Logger.warn("clipboard", "couldn't put the entry back on the clipboard, exit " + code);
        }
    }
}
