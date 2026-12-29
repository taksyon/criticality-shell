// services/Finder.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Criticality
import qs.config

// What the launcher finds besides the apps (its providers): open windows,
// files in your home, the exchange rates for a currency conversion, and
// the web search. (Sums and unit conversions are worked out in
// modules/launcher/Convert.js; passwords are Vault's.)
//
//   windows    every open window whose title, class or workspace has each
//              word; Enter goes to it
//   files      launcher.files: plocate's database, else fd, under $HOME and
//              not in hidden folders (unless a word names one); Enter opens
//              it, Shift+Enter its folder
//   rates      the ECB's reference rates, from Frankfurter (no key), fetched
//              the first time a currency is asked for and kept a day in
//              $XDG_STATE_HOME/criticality/rates.json (launcher.currency)
//   web        launcher.webSearch, with {} for the words
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")

    // ---- windows ----------------------------------------------------------

    function windows(text: string): var {
        const words = text.toLowerCase().split(/\s+/).filter(w => w.length > 0);
        if (words.length === 0)
            return [];
        const out = [];
        for (const t of Hyprland.toplevels.values) {
            const ipc = t.lastIpcObject ?? {};
            const cls = String(ipc.class || ipc.initialClass || t.wayland?.appId || "");
            const title = String(t.title || ipc.title || "");
            const ws = String(t.workspace?.name ?? ipc.workspace?.name ?? "");
            const hay = (title + " " + cls + " " + ws).toLowerCase();
            if (Hypr.standsIn(t) || !words.every(w => hay.includes(w)))
                continue;
            out.push({
                kind: "window",
                address: String(t.address ?? "").replace(/^0x/, ""),
                title: title || cls || "WINDOW",
                cls: cls,
                ws: ws,
                icon: (DesktopEntries.heuristicLookup(cls)?.icon) ?? ""
            });
        }
        return out.slice(0, 5);
    }
    function focus(address: string): void {
        if (address)
            Hypr.focusWindow(address);
    }

    // ---- files ------------------------------------------------------------

    // [{ kind: "file", path, name, dir }] for `fileQuery`, filled in as the
    // search comes back
    property var files: []
    // the search `files` were found for (they lag the line as it's typed)
    property string filesFor: ""
    property string fileQuery: ""
    property bool fileSearching: false

    function findFiles(text: string): void {
        const q = text.trim();
        if (!Config.launcher.files || q.length < 3) {
            fileTimer.stop();
            fileProc.running = false;
            fileQuery = q;
            filesFor = "";
            // (only when there were some: every new list is heard by the
            // launcher, which builds its rows again)
            if (files.length > 0)
                files = [];
            fileSearching = false;
            return;
        }
        if (q === fileQuery)
            return;
        fileQuery = q;
        fileTimer.restart();
    }
    Timer {
        id: fileTimer

        interval: 220
        onTriggered: {
            fileProc.running = false;
            fileProc.asked = root.fileQuery;
            const words = root.fileQuery.split(/\s+/).filter(w => w.length > 0);
            // plocate takes every word as a pattern that must match; fd
            // gets the first, and the rest are filtered here
            fileProc.command = ["sh", "-c", `
home=$1; shift
# plocate when its database can be read (then no match is the answer)
if command -v plocate >/dev/null && plocate -l 1 -- / >/dev/null 2>&1; then exec plocate -i -l 2000 -- "$@"; fi
command -v fd >/dev/null && exec fd -i -F --max-results 400 --max-depth 8 --absolute-path -- "$1" "$home"
`, "crit-files", root.home, ...words];
            root.fileSearching = true;
            fileProc.running = true;
        }
    }
    Process {
        id: fileProc

        property string asked

        stdout: StdioCollector {
            onStreamFinished: {
                if (fileProc.asked !== root.fileQuery)
                    return;
                const words = fileProc.asked.toLowerCase().split(/\s+/).filter(w => w.length > 0);
                const home = root.home + "/";
                const out = [];
                for (const line of text.split("\n")) {
                    const p = line.replace(/\/$/, "");
                    // hidden folders only when a word asks for them
                    // ("dotfiles" finds ~/.dotfiles)
                    if (!p.startsWith(home) || p.slice(home.length).split("/").some(c => c.startsWith(".") && !words.some(w => c.toLowerCase().includes(w))))
                        continue;
                    const name = p.slice(p.lastIndexOf("/") + 1);
                    const rel = p.slice(home.length).toLowerCase();
                    if (!words.every(w => rel.includes(w)))
                        continue;
                    const low = name.toLowerCase();
                    // the name matching beats the path; shallower first
                    const rank = (words.every(w => low.includes(w)) ? 0 : 10) + (low.startsWith(words[0]) ? 0 : 1) + p.split("/").length * 0.1;
                    out.push({
                        kind: "file",
                        path: p,
                        name: name,
                        dir: Format.tilde(p.slice(0, -name.length - 1)),
                        rank: rank
                    });
                }
                out.sort((a, b) => a.rank - b.rank);
                root.filesFor = fileProc.asked;
                root.files = out.slice(0, 6);
            }
        }
        onExited: if (asked === root.fileQuery)
            root.fileSearching = false
    }
    function openFile(path: string, folder: bool): void {
        if (folder)
            Files.openFolder(path.slice(0, path.lastIndexOf("/")) || "/");
        else if (Procedures.takes(path))
            Procedures.show(path);
        else
            Quickshell.execDetached(["xdg-open", path]);
    }

    // ---- exchange rates -----------------------------------------------------

    // {CODE: per euro}, or null until fetched
    property var rates: null
    property real ratesAt: 0
    property string ratesDate: ""
    property bool fetching: false
    property string ratesError: ""

    function wantRates(): void {
        if (!Config.launcher.currency || fetching || (rates && Date.now() - ratesAt < 86400000))
            return;
        fetching = true;
        ratesError = "";
        const xhr = new XMLHttpRequest();
        xhr.timeout = 10000;
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            root.fetching = false;
            if (xhr.status !== 200) {
                root.ratesError = xhr.status ? "HTTP " + xhr.status : "NO LINK";
                return;
            }
            try {
                const j = JSON.parse(xhr.responseText);
                root.rates = j.rates;
                root.ratesDate = j.date ?? "";
                root.ratesAt = Date.now();
                rateStore.save({
                    at: root.ratesAt,
                    date: root.ratesDate,
                    rates: root.rates
                });
            } catch (e) {
                root.ratesError = "GARBLED";
            }
        };
        xhr.open("GET", "https://api.frankfurter.app/latest");
        xhr.send();
    }
    // (a cache: read at the start only)
    StateFile {
        id: rateStore

        name: "rates.json"
        tag: "launcher"
        follow: false
        onTaken: value => {
            if (value?.rates) {
                root.rates = value.rates;
                root.ratesAt = value.at ?? 0;
                root.ratesDate = value.date ?? "";
            }
        }
    }

    // ---- the web ------------------------------------------------------------

    // (`other`: the other way than links.open says)
    function web(text: string, other: bool): void {
        const t = Config.launcher.webSearch;
        if (!t || !text.trim())
            return;
        const to = t.includes("{}") ? t.split("{}").join(encodeURIComponent(text.trim())) : t + encodeURIComponent(text.trim());
        // (a search may be set to a scheme of some program's own)
        if (Links.web(to))
            Links.open(to, other);
        else
            Quickshell.execDetached(["xdg-open", to]);
    }
    // the site's name, for the row: duckduckgo.com
    readonly property string webName: (Config.launcher.webSearch.match(/^\w+:\/\/(?:www\.)?([^/?#]+)/) ?? [])[1] ?? ""

    // put a result on the clipboard
    function copy(text: string): void {
        Quickshell.execDetached(["wl-copy", "--", text]);
    }
}
