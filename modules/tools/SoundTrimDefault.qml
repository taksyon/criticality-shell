// modules/tools/SoundTrimDefault.qml
import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config
import qs.services

// Sound files opening in TRIM SOUND, desktop-wide, while
// tools.soundTrimDefault is on (InstrumentWindows.qml holds the one of
// these). It puts the trimmer's desktop entry
// (packaging/criticality-soundtrim.desktop) first for each kind of sound
// in this desktop's own list of defaults,
// $XDG_CONFIG_HOME/hyprland-mimeapps.list, which goes before mimeapps.list
// for xdg-open and everything built on GLib. mimeapps.list is never
// touched: it may be Home Manager's link to a file nobody can write, and
// what it says is what counts again once the trimmer's lines are out of the
// other. Whatever else is in that one stays as it was, and a list left
// empty is taken away.
Scope {
    id: root

    readonly property bool wanted: Config.tools.enabled && Config.tools.soundTrimDefault
    readonly property string entry: "criticality-soundtrim.desktop"
    // every name in use for the kinds of Instruments.soundKinds
    readonly property var kinds: ["audio/wav", "audio/x-wav", "audio/vnd.wave", "audio/mpeg", "audio/flac", "audio/x-flac", "audio/ogg", "audio/x-vorbis+ogg", "audio/x-flac+ogg", "audio/x-opus+ogg", "audio/opus", "audio/mp4", "audio/x-m4a", "audio/aac", "audio/aiff", "audio/x-aiff", "audio/x-wavpack", "audio/x-matroska"]
    readonly property string path: {
        const dir = Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") || "") + "/.config";
        const desktop = (Quickshell.env("XDG_CURRENT_DESKTOP") || "Hyprland").split(":")[0].toLowerCase();
        return `${dir}/${desktop}-mimeapps.list`;
    }

    onWantedChanged: apply()
    Component.onCompleted: apply()

    // the list with the trimmer first for every kind of sound, or (not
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
        Logger.warn("tools", `couldn't change ${path}: ${why}`);
        Toasts.show("What sound files open in is as it was", `${path} can't be changed: ${why}`, "graphic_eq", "error", -1);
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
