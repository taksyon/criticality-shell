// services/Apps.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Criticality
import qs.config

// The launcher's catalogue: installed applications (desktop entries), how
// often each has been launched (kept in $XDG_STATE_HOME/criticality), and the
// search over them. A launch from elsewhere (Hyprland's app keys) is told
// here so it counts too.
//   crit-shell ipc call launcher launched <command or desktop id>
Singleton {
    id: root

    readonly property var entries: [...DesktopEntries.applications.values].sort((a, b) => a.name.localeCompare(b.name))

    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality"
    // launches per desktop entry id
    property var counts: ({})

    // Entries for `text`, best first. Every word of the query has to match
    // somewhere (name, then generic name and keywords, the id, then the
    // description), and a word that starts the name or a word in it beats
    // one found inside. Apps launched more often win ties and near-ties.
    // With no query, the most used come first.
    function query(text: string): var {
        const words = text.toLowerCase().split(/\s+/).filter(w => w.length > 0);
        const scored = [];
        for (const e of entries) {
            let s = 0;
            for (const w of words) {
                const ws = scoreWord(e, w);
                if (ws <= 0) {
                    s = -1;
                    break;
                }
                s += ws;
            }
            if (s < 0)
                continue;
            scored.push({
                entry: e,
                score: s + usage(e) * (words.length > 0 ? 1 : 1000)
            });
        }
        scored.sort((a, b) => b.score - a.score || a.entry.name.localeCompare(b.entry.name));
        return scored.map(x => x.entry);
    }

    // a bonus for use: grows slowly, and stops counting past a few hundred
    function usage(e: DesktopEntry): real {
        const n = counts[e.id] ?? 0;
        return Math.min(160, 32 * Math.log2(1 + n));
    }

    function scoreWord(e: DesktopEntry, w: string): real {
        const name = (e.name ?? "").toLowerCase();
        if (name === w)
            return 1000;
        if (name.startsWith(w))
            return 800;
        const nameWords = name.split(/[\s\-_.:]+/);
        if (nameWords.some(n => n.startsWith(w)))
            return 650;
        if (name.includes(w))
            return 500;
        const generic = (e.genericName ?? "").toLowerCase();
        if (generic.split(/[\s\-_.]+/).some(n => n.startsWith(w)))
            return 380;
        if ((e.keywords ?? []).some(k => k.toLowerCase().startsWith(w)))
            return 340;
        // the id often has the name people know it by (org.gnome.Nautilus)
        if ((e.id ?? "").toLowerCase().includes(w))
            return 300;
        if (generic.includes(w))
            return 250;
        const sub = subsequence(name, w);
        if (sub > 0)
            return 100 + sub;
        if ((e.comment ?? "").toLowerCase().includes(w))
            return 60;
        return 0;
    }

    // `w`'s letters in order in `name` (gimp in "GNU Image Manipulation
    // Program"); scores tighter matches and word starts higher. 0 if not.
    function subsequence(name: string, w: string): real {
        if (w.length < 2)
            return 0;
        let i = 0, score = 0, last = -2;
        for (let j = 0; j < name.length && i < w.length; j++) {
            if (name[j] !== w[i])
                continue;
            const wordStart = j === 0 || /[\s\-_.]/.test(name[j - 1]);
            score += wordStart ? 12 : j === last + 1 ? 8 : 2;
            last = j;
            i++;
        }
        return i === w.length ? score : 0;
    }

    // Start it on a workspace of Hyprland's by name ("special:music"),
    // without going there. Hyprland starts it, with the rule; elsewhere,
    // or if Hyprland won't, it starts where a window usually goes.
    function launchOn(e: DesktopEntry, workspace: string): void {
        if (!e)
            return;
        if (!workspace || !Hypr.available) {
            launch(e);
            return;
        }
        let cmd = [...e.command];
        if (e.runInTerminal)
            cmd = [...Config.launcher.terminal, ...cmd];
        cmd = [...Config.launcher.prefix, ...cmd];
        const quote = s => "'" + String(s).replace(/'/g, "'\\''") + "'";
        const line = (e.workingDirectory ? "cd " + quote(e.workingDirectory) + " && " : "") + cmd.map(quote).join(" ");
        if (line.includes("]==]") || /["\\\n]/.test(workspace)) {
            launch(e);
            return;
        }
        credit(e);
        const ask = Hyprland.usingLua ? ["hyprctl", "eval", "--", `hl.exec_cmd([==[${line}]==], { workspace = "${workspace} silent" })`] : ["hyprctl", "dispatch", "exec", `[workspace ${workspace} silent] ${line}`];
        Quickshell.execDetached({
            // Hyprland's answer is "ok", or the app is started from here
            command: ["sh", "-c", 'a=$1; b=$2; c=$3; shift 3; [ "$(hyprctl $a $b "$c" 2>/dev/null)" = ok ] || exec "$@"', "sh", ...ask.slice(1), ...cmd],
            workingDirectory: e.workingDirectory || Quickshell.env("HOME")
        });
    }

    // one more launch of it, for "most used" (and from elsewhere: `launcher
    // launched`, services/ShellState.qml)
    function credit(e: DesktopEntry): void {
        if (!e)
            return;
        const next = Object.assign({}, counts);
        next[e.id] = (next[e.id] ?? 0) + 1;
        counts = next;
        store.save(counts);
    }

    // the entry a command line starts ("foot", "firefox --new-window"), or
    // a desktop id ("org.pulseaudio.pavucontrol"): the id itself; then an
    // entry whose command is the same; then one whose id is the program's
    // name; then one that runs that program; null for none
    function entryFor(command: string): var {
        const words = command.trim().split(/\s+/).filter(w => w.length > 0);
        if (words.length === 0)
            return null;
        const id = words[0].replace(/\.desktop$/, "");
        const exact = entries.find(e => e.id === id);
        if (exact && words.length === 1)
            return exact;
        const prog = words[0].slice(words[0].lastIndexOf("/") + 1);
        const base = c => {
            const w = c?.[0] ?? "";
            return w.slice(w.lastIndexOf("/") + 1);
        };
        const same = entries.find(e => e.command.length === words.length && e.command.every((w, i) => (i === 0 ? base(e.command) === prog : w === words[i])));
        return same ?? exact ?? entries.find(e => e.id === prog || e.id.toLowerCase() === prog.toLowerCase()) ?? entries.find(e => base(e.command) === prog) ?? null;
    }

    function launch(e: DesktopEntry): void {
        if (!e)
            return;
        credit(e);

        let cmd = [...e.command];
        if (e.runInTerminal)
            cmd = [...Config.launcher.terminal, ...cmd];
        if (Config.launcher.prefix.length > 0)
            cmd = [...Config.launcher.prefix, ...cmd];
        if (!e.runInTerminal && Config.launcher.prefix.length === 0) {
            e.execute();
            return;
        }
        Quickshell.execDetached({
            command: cmd,
            workingDirectory: e.workingDirectory || Quickshell.env("HOME")
        });
    }

    StateFile {
        id: store

        name: "launcher.json"
        tag: "apps"
        onTaken: value => {
            if (value && typeof value === "object" && !Array.isArray(value))
                root.counts = value;
        }
    }
}
