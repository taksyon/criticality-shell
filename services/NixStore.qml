// services/NixStore.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The plant room's readings (modules/plantroom): the system's generations,
// what changed between two of them, the store's size and what garbage
// collection would free, and the package catalogue search behind the
// launcher's :nix.
//
// Nothing here needs root. What does (switching to another generation,
// deleting one, purging old ones) runs in a terminal from the commands in
// `updates` (Updates.runCommand), where sudo can ask for the password.
//   crit-shell ipc call nix generations | diff <a> <b> | survey | search <words>
Singleton {
    id: root

    // ---- generations ------------------------------------------------------

    // [{ gen, at (ms), version, kernel, current, booted }], newest first
    property var generations: []
    property bool loading: false
    readonly property var current: generations.find(g => g.current) ?? null

    function load(): void {
        if (gens.running)
            return;
        loading = true;
        gens.running = true;
    }

    Process {
        id: gens

        command: ["sh", "-c", `
cur=$(readlink -f /run/current-system)
boot=$(readlink -f /run/booted-system)
for l in /nix/var/nix/profiles/system-*-link; do
  [ -e "$l" ] || continue
  n=\${l##*/system-}; n=\${n%-link}
  t=$(readlink -f "$l")
  k=$(ls "$l/kernel-modules/lib/modules" 2>/dev/null | head -n1)
  v=$(cat "$l/nixos-version" 2>/dev/null)
  c=0; [ "$t" = "$cur" ] && c=1
  b=0; [ "$t" = "$boot" ] && b=1
  printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' "$n" "$(stat -c %Y "$l")" "$v" "$k" "$c" "$b"
done`]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const line of text.split("\n")) {
                    const f = line.split("\t");
                    if (f.length < 6 || !/^\d+$/.test(f[0]))
                        continue;
                    out.push({
                        gen: Number(f[0]),
                        at: Number(f[1]) * 1000,
                        version: f[2],
                        kernel: f[3],
                        current: f[4] === "1",
                        booted: f[5] === "1"
                    });
                }
                root.generations = out.sort((a, b) => b.gen - a.gen);
                root.loading = false;
            }
        }
    }

    // ---- what changed between two -----------------------------------------

    // [{ name, change, size, grew }] from nix store diff-closures
    property var diff: []
    property int diffFrom: 0
    property int diffTo: 0
    property bool diffing: false

    function compare(from: int, to: int): void {
        if (from <= 0 || to <= 0)
            return;
        diffFrom = from;
        diffTo = to;
        diff = [];
        diffing = true;
        differ.running = false;
        differ.command = ["nix", "store", "diff-closures", `/nix/var/nix/profiles/system-${from}-link`, `/nix/var/nix/profiles/system-${to}-link`];
        differ.running = true;
    }

    Process {
        id: differ

        environment: ({
                NO_COLOR: "1"
            })
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                // "name: 1.2 → 1.3, +4.5 KiB" (colours stripped)
                for (const raw of text.split("\n")) {
                    const line = raw.replace(/\x1b\[[0-9;]*m/g, "").trim();
                    const i = line.indexOf(": ");
                    if (i <= 0)
                        continue;
                    const name = line.slice(0, i);
                    const rest = line.slice(i + 2);
                    const m = rest.match(/([+-]?\d[\d.]*\s*[KMGT]?i?B)\s*$/);
                    const size = m ? m[1].replace(/\s+/, " ") : "";
                    const change = (m ? rest.slice(0, m.index) : rest).replace(/,\s*$/, "").trim();
                    out.push({
                        name: name,
                        change: change,
                        size: size,
                        grew: !size.startsWith("-")
                    });
                }
                root.diff = out;
                root.diffing = false;
            }
        }
    }

    // ---- the store ----------------------------------------------------------

    // bytes on the store's filesystem, and how many paths the store holds
    property real fsSize: 0
    property real fsUsed: 0
    property real fsFree: 0
    property int paths: 0

    function measure(): void {
        if (!stat.running)
            stat.running = true;
    }

    Process {
        id: stat

        command: ["sh", "-c", "df -B1 --output=size,used,avail /nix/store | tail -n1; ls /nix/store | wc -l"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const f = (lines[0] ?? "").trim().split(/\s+/).map(Number);
                root.fsSize = f[0] || 0;
                root.fsUsed = f[1] || 0;
                root.fsFree = f[2] || 0;
                root.paths = Number(lines[1] ?? 0);
            }
        }
    }

    // What garbage collection would take: the dead paths, and their size
    // (as the store's database has it). It walks every root, so it takes a
    // minute or more; only on asking.
    property bool surveying: false
    property int deadPaths: -1
    property real deadBytes: 0
    property real surveyedAt: 0

    function survey(): void {
        if (surveyor.running)
            return;
        surveying = true;
        surveyor.running = true;
    }

    Process {
        id: surveyor

        command: ["sh", "-c", "nix-store --gc --print-dead 2>/dev/null | xargs -r nix path-info -s 2>/dev/null | awk '{ n++; s += $2 } END { print n+0, s+0 }'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split(/\s+/).map(Number);
                root.deadPaths = f[0] || 0;
                root.deadBytes = f[1] || 0;
                root.surveyedAt = Date.now();
                root.surveying = false;
            }
        }
    }

    // ---- the commands, in a terminal (Updates.runCommand) ------------------

    function fill(template: string, values: var): string {
        let s = template;
        for (const k in values)
            s = s.split("{" + k + "}").join(String(values[k]));
        return s.split("{flake}").join(Updates.quote(Updates.flake));
    }
    function switchTo(gen: int): void {
        Updates.runCommand("switch", fill(Config.updates.switchGeneration, {
            generation: gen
        }));
    }
    function remove(gens: var): void {
        const list = (Array.isArray(gens) ? gens : [gens]).filter(g => g !== current?.gen);
        if (list.length > 0)
            Updates.runCommand("delete", fill(Config.updates.deleteGenerations, {
                generations: list.join(" ")
            }));
    }
    function collect(): void {
        Updates.runCommand("collect", fill(Config.updates.collect, {}));
    }
    function purge(): void {
        Updates.runCommand("purge", fill(Config.updates.purge, {
            days: Math.max(1, Config.updates.keepDays)
        }));
    }
    function updateInput(name: string): void {
        Updates.runCommand("update " + name, fill(Config.updates.updateInput, {
            input: Updates.quote(name)
        }));
    }

    // the terminal closed: read everything again
    Connections {
        target: Updates

        function onCheckingChanged(): void {
            if (Updates.checking && root.watching) {
                root.load();
                root.measure();
            }
        }
    }
    // the window is open
    property bool watching: false
    onWatchingChanged: if (watching) {
        load();
        measure();
    }

    // ---- the package catalogue (the launcher's :nix) -----------------------

    // what is searched: launcher.nixpkgs, else the flake's pinned nixpkgs
    // (so it is already fetched, and its evaluation is cached after the
    // first search), else the registry's
    readonly property string catalogue: Config.launcher.nixpkgs || (Updates.nixpkgs?.ref ?? "") || "nixpkgs"
    property string query: ""
    // [{ attr, pname, version, description }]
    property var found: []
    property bool searching: false
    property string searchError: ""
    // the first search of a catalogue evaluates all of it (a minute or so)
    property bool warm: false

    function search(text: string): void {
        query = text.trim();
        searchError = "";
        searchTimer.stop();
        if (query.length < 2) {
            searcher.running = false;
            searching = false;
            found = [];
            return;
        }
        searchTimer.restart();
    }
    Timer {
        id: searchTimer

        interval: 450
        onTriggered: {
            searcher.running = false;
            // each word must match: nix search takes them as regexes, all
            // of which must
            const words = root.query.split(/\s+/).filter(w => w.length > 0).map(w => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
            searcher.asked = root.query;
            searcher.command = ["nix", "search", "--json", "--quiet", root.catalogue, ...words];
            root.searching = true;
            searcher.running = true;
        }
    }
    Process {
        id: searcher

        property string asked: ""

        stdout: StdioCollector {
            onStreamFinished: {
                if (searcher.asked !== root.query)
                    return;
                let j = {};
                try {
                    j = JSON.parse(text || "{}");
                } catch (e) {
                    j = {};
                }
                const words = root.query.toLowerCase().split(/\s+/).filter(w => w.length > 0);
                const out = [];
                for (const key in j) {
                    const attr = key.replace(/^legacyPackages\.[^.]+\./, "").replace(/^packages\.[^.]+\./, "");
                    const p = j[key];
                    const name = (p.pname || attr).toLowerCase();
                    // the name first: an exact one, then one that starts so
                    const rank = words.every(w => name === w || attr === w) ? 0 : words.every(w => name.startsWith(w) || attr.startsWith(w)) ? 1 : words.every(w => name.includes(w) || attr.toLowerCase().includes(w)) ? 2 : 3;
                    out.push({
                        attr: attr,
                        pname: p.pname || attr,
                        version: p.version || "",
                        description: p.description || "",
                        rank: rank
                    });
                }
                out.sort((a, b) => a.rank - b.rank || a.attr.length - b.attr.length || a.attr.localeCompare(b.attr));
                root.found = out.slice(0, 200);
                root.warm = true;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const last = text.trim().split("\n").filter(l => l.startsWith("error:")).pop() ?? "";
                if (last && searcher.asked === root.query)
                    root.searchError = last.replace(/^error:\s*/, "");
            }
        }
        onExited: code => {
            if (asked === root.query)
                root.searching = false;
        }
    }

    // a package: in a terminal with a shell that has it, or run (detached)
    function shellWith(attr: string): void {
        Updates.runCommand("nix shell " + attr, "nix shell " + Updates.quote(catalogue + "#" + attr));
    }
    function runPackage(attr: string): void {
        Logger.info("nix", `run ${catalogue}#${attr}`);
        Toasts.show("Starting " + attr, "nix run: fetched or built first if it isn't in the store", "deployed_code", "info", -1);
        Quickshell.execDetached(["nix", "run", catalogue + "#" + attr]);
    }

    function size(n: real): string {
        if (!(n > 0))
            return "0 B";
        const units = ["B", "KB", "MB", "GB", "TB"];
        let i = 0;
        while (n >= 1000 && i < units.length - 1) {
            n /= 1000;
            i++;
        }
        return (n >= 100 || i === 0 ? Math.round(n) : n.toFixed(1)) + " " + units[i];
    }

    IpcHandler {
        target: "nix"

        // the system's generations: * the one running, b the one booted
        function generations(): string {
            root.load();
            return root.generations.map(g => `${g.current ? "*" : g.booted ? "b" : " "} ${String(g.gen).padStart(4)}  ${new Date(g.at).toISOString().slice(0, 16).replace("T", " ")}  ${g.version}  ${g.kernel}`).join("\n") || "none read yet (try again)";
        }
        // what a garbage collection would free
        function survey(): string {
            if (root.surveying)
                return "surveying…";
            if (root.deadPaths < 0) {
                root.survey();
                return "surveying: ask again in a minute or two";
            }
            return `${root.deadPaths} dead paths, ${root.size(root.deadBytes)} (as of ${new Date(root.surveyedAt).toLocaleTimeString()})`;
        }
        // compare two generations (in the plant room)
        function diff(from: int, to: int): void {
            root.compare(from, to);
        }
        // search nixpkgs (for :nix)
        function search(words: string): void {
            root.search(words);
        }
    }
}
