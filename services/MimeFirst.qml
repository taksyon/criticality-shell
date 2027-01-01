// services/MimeFirst.qml
import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// One of the shell's own windows as what a kind of file opens in,
// desktop-wide, while `wanted` (the sound trimmer for sound files,
// modules/tools/SoundTrimDefault.qml; the picture viewer for pictures,
// services/PictureViewer.qml). It puts the window's desktop entry
// (packaging/criticality-*.desktop) first for each of `kinds` in this
// desktop's own list of defaults,
// $XDG_CONFIG_HOME/hyprland-mimeapps.list, which goes before mimeapps.list
// for xdg-open and everything built on GLib. mimeapps.list is never
// touched: it may be Home Manager's link to a file nobody can write, and
// what it says is what counts again once the entry's lines are out of the
// other. Whatever else is in that one stays as it was, and a list left
// empty is taken away. Several of these share the one list: each reads it
// anew before it writes, and takes out only its own entry.
Scope {
    id: root

    // it is to be the default (off: it is in the list nowhere)
    property bool wanted: false
    // the desktop entry's file name
    property string entry: ""
    // what it opens, for the words said when the list can't be changed
    // ("sound files"), and the icon beside them
    property string what: "files"
    property string glyph: "apps"
    // every MIME name in use for the kinds it opens
    property var kinds: []
    // `kinds` are known (the list is left alone until they are: what is
    // not yet known to be wanted is not taken out of it meanwhile)
    property bool ready: true
    readonly property string path: {
        const dir = Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") || "") + "/.config";
        const desktop = (Quickshell.env("XDG_CURRENT_DESKTOP") || "Hyprland").split(":")[0].toLowerCase();
        return `${dir}/${desktop}-mimeapps.list`;
    }

    // (once for all that changed together: `kinds` and `ready` come of
    // the same answer, and a list written between the two would be one
    // with half of the kinds)
    onWantedChanged: Qt.callLater(apply)
    onReadyChanged: Qt.callLater(apply)
    onKindsChanged: Qt.callLater(apply)
    Component.onCompleted: apply()

    // the list with the entry first for every kind it opens, or (not
    // `on`) nowhere in it
    function listed(text: string, on: bool): string {
        const head = "[Default Applications]";
        const lines = text.split("\n");
        const out = [];
        let here = false, took = false, at = -1;
        const has = {};
        for (const line of lines) {
            if (line.startsWith("[")) {
                here = line.trim() === head;
                if (here && at < 0)
                    at = out.length;
            }
            const eq = here && !line.startsWith("#") ? line.indexOf("=") : -1;
            if (eq < 0) {
                out.push(line);
                continue;
            }
            const kind = line.slice(0, eq).trim();
            const apps = line.slice(eq + 1).split(";");
            const rest = apps.filter(a => a.trim() !== entry);
            took = took || rest.length < apps.length;
            if (rest.length < apps.length && !rest.some(a => a.trim()))
                continue;
            const first = on && kinds.includes(kind) && !has[kind];
            if (first)
                has[kind] = true;
            out.push(first || rest.length < apps.length ? `${kind}=${first ? entry + ";" : ""}${rest.join(";")}` : line);
        }
        if (on) {
            if (at < 0) {
                while (out.length && out[out.length - 1].trim() === "")
                    out.pop();
                if (out.length)
                    out.push("");
                at = out.length;
                out.push(head, "");
            }
            out.splice(at + 1, 0, ...kinds.filter(k => !has[k]).map(k => `${k}=${entry};`));
        } else if (took && at >= 0) {
            // (the heading goes with the last line under it)
            let end = at + 1;
            while (end < out.length && out[end].trim() === "")
                end++;
            if (end === out.length || out[end].startsWith("["))
                out.splice(at, end - at);
        }
        return out.join("\n");
    }

    function apply(): void {
        if (!ready)
            return;
        list.reload();
        const was = list.text();
        if (list.fault) {
            // (nothing to put right in a list that can't be read)
            if (wanted)
                say(list.fault);
            return;
        }
        const now = listed(was, wanted);
        if (now === was)
            return;
        if (now.trim() === "")
            Quickshell.execDetached(["rm", "-f", "--", path]);
        else
            list.setText(now);
    }

    function say(why: string): void {
        Logger.warn("defaults", `couldn't change ${path}: ${why}`);
        Toasts.show(`What ${what} open in is as it was`, `${path} can't be changed: ${why}`, glyph, "error", -1);
    }

    FileView {
        id: list

        // why it couldn't be read ("" when it was, or is not there)
        property string fault: ""

        path: root.path
        blockAllReads: true
        blockWrites: true
        printErrors: false
        onLoaded: fault = ""
        onLoadFailed: err => fault = err === FileViewError.FileNotFound ? "" : FileViewError.toString(err)
        onSaveFailed: err => root.say(FileViewError.toString(err))
    }
}
