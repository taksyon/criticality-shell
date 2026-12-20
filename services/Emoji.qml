// services/Emoji.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The glyph register's three tables: emoji (assets/emoji.tsv, built by
// tools/gen-emoji.py from Unicode's emoji list and CLDR's keywords) and
// Unicode symbols (assets/symbols.tsv, tools/gen-symbols.py: arrows, maths,
// Greek, currency, box drawing, ...), and the glyphs Nerd Fonts adds to a
// font (assets/nerd.tsv, tools/gen-nerd.py: logos, devicons, Material
// Design, ...; they only show where the font is a Nerd Font). For each, the search over it and the
// ones used lately; with the skin tone and which table was open last, kept
// in $XDG_STATE_HOME/criticality/emoji.json. Then putting the pick where
// it's wanted: on the clipboard and, with emoji.type, pasted into the window
// that had the keyboard. Pasting, not typing: a virtual keyboard (wtype)
// sends the text on the physical "1" key with a keymap of its own, and
// Chromium, Electron and Firefox read the key, so typed a "1". Hyprland
// presses Ctrl+V (Ctrl+Shift+V in a terminal) on the real keyboard instead.
Singleton {
    id: root

    readonly property Register emoji: Register {
        kind: "emoji"
        path: Assets.dir + "/emoji.tsv"
    }
    readonly property Register symbols: Register {
        kind: "symbols"
        path: Assets.dir + "/symbols.tsv"
    }
    readonly property Register nerd: Register {
        kind: "nerd"
        path: Assets.dir + "/nerd.tsv"
    }
    readonly property var modes: ["emoji", "symbols", "nerd"]
    // the face the Nerd Fonts table is drawn in: the bundled one
    readonly property string nerdFamily: "Hack Nerd Font Propo"
    // the table the picker opens on: the one used last
    property string mode: "emoji"

    function register(m: string): Register {
        return m === "symbols" ? symbols : m === "nerd" ? nerd : emoji;
    }

    // the skin tone for emoji that take one: 0 none (yellow), 1-5 light..dark
    property int tone: 0
    readonly property int recentMax: 36

    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality"
    readonly property string fontFamily: Config.emoji.font || "Noto Color Emoji"

    // what to show and type for an entry: an emoji in the chosen tone
    function shown(e: var): string {
        return tone > 0 && e.tones.length === 5 ? e.tones[tone - 1] : e.emoji;
    }

    // Copy it, and (`insert`, with emoji.type on) type it into whatever has
    // the keyboard once the picker has let go of it.
    function pick(e: var, insert: bool): void {
        if (!e)
            return;
        const text = shown(e);
        const reg = register(e.kind);
        reg.recent = [e.emoji, ...reg.recent.filter(x => x !== e.emoji)].slice(0, recentMax);
        save();
        Quickshell.execDetached(["wl-copy", "--", text]);
        Sounds.play("copy");
        if (insert && Config.emoji.type) {
            paste.terminal = terminalPattern.test(Hypr.activeClass());
            paste.restart();
        }
    }

    // window classes that paste with Ctrl+Shift+V
    readonly property var terminalPattern: /term|foot|kitty|alacritty|wezterm|ghostty|konsole|console|tilix|terminator|rio|xterm|urxvt|^st(-|$)/i

    // once the picker has let go of the keyboard and the clipboard is set
    Timer {
        id: paste

        property bool terminal: false

        interval: 160
        onTriggered: Hypr.sendShortcut(terminal ? "CTRL SHIFT" : "CTRL", "v")
    }

    function setTone(t: int): void {
        tone = Math.max(0, Math.min(5, t));
        save();
    }

    function setMode(m: string): void {
        mode = modes.includes(m) ? m : "emoji";
        save();
    }

    function save(): void {
        store.setText(JSON.stringify({
            recent: emoji.recent,
            symbols: symbols.recent,
            nerd: nerd.recent,
            tone: tone,
            mode: mode
        }));
    }

    FileView {
        id: store

        path: root.stateDir + "/emoji.json"
        printErrors: false
        onLoaded: {
            try {
                const json = JSON.parse(text());
                const strings = a => Array.isArray(a) ? a.filter(x => typeof x === "string").slice(0, root.recentMax) : [];
                root.emoji.recent = strings(json?.recent);
                root.symbols.recent = strings(json?.symbols);
                root.nerd.recent = strings(json?.nerd);
                if (typeof json?.tone === "number")
                    root.tone = Math.max(0, Math.min(5, json.tone));
                if (root.modes.includes(json?.mode))
                    root.mode = json.mode;
            } catch (err) {
                Logger.warn("emoji", `can't read ${path}: ${err}`);
            }
        }
    }

    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", stateDir])

    // One table: its entries
    //   [{ emoji, name, key (the name in lower case), keywords, tones: [5] or [], group, kind }]
    // by group (names, and the legend for each group's key when the table
    // gives one), and the ones picked lately, most recent first.
    component Register: QtObject {
        id: reg

        required property string kind
        required property string path

        property var entries: []
        property var groups: []
        property var legends: []
        // the first entry of each group
        property var groupStart: []
        property var recent: []
        readonly property bool loaded: entries.length > 0

        // entries for `text`, best first. Every word must match the name or
        // a keyword: the whole name beats a whole word of it, then a whole
        // keyword, then a name or name word starting with it, then a keyword
        // starting with it, then a match inside a word. Shorter names win
        // ties.
        function query(text: string): var {
            const words = text.toLowerCase().split(/\s+/).filter(w => w.length > 0);
            if (words.length === 0)
                return entries;
            const scored = [];
            for (let i = 0; i < entries.length; i++) {
                const e = entries[i];
                let s = 0;
                for (const w of words) {
                    const ws = score(e, w);
                    if (ws <= 0) {
                        s = -1;
                        break;
                    }
                    s += ws;
                }
                if (s > 0)
                    scored.push({
                        e: e,
                        s: s - e.name.length / 100 - i / 1000000
                    });
            }
            scored.sort((a, b) => b.s - a.s);
            return scored.map(x => x.e);
        }

        function score(e: var, w: string): real {
            const name = e.key;
            if (name === w)
                return 100;
            const nameWords = " " + name.replace(/[:,-]/g, " ") + " ";
            if (nameWords.includes(" " + w + " "))
                return 80;
            const keywords = " " + e.keywords + " ";
            if (keywords.includes(" " + w + " "))
                return 70;
            if (name.startsWith(w))
                return 60;
            if (nameWords.includes(" " + w))
                return 40;
            if (keywords.includes(" " + w))
                return 25;
            if (name.includes(w))
                return 10;
            if (e.keywords.includes(w))
                return 5;
            // a symbol searched by itself
            if (e.emoji === w)
                return 100;
            return 0;
        }

        // the recent ones, as entries
        function recentEntries(): var {
            const by = {};
            for (const e of entries)
                by[e.emoji] = e;
            return recent.map(x => by[x]).filter(e => !!e);
        }

        readonly property FileView table: FileView {
            path: reg.path
            onLoaded: {
                const list = [];
                const names = [];
                const legends = [];
                const starts = [];
                let group = -1;
                for (const line of text().split("\n")) {
                    if (line.length === 0)
                        continue;
                    if (line[0] === "@") {
                        const f = line.slice(1).split("\t");
                        names.push(f[0]);
                        legends.push(f[1] ?? "");
                        starts.push(list.length);
                        group++;
                        continue;
                    }
                    const f = line.split("\t");
                    list.push({
                        emoji: f[0],
                        name: f[1] ?? "",
                        key: (f[1] ?? "").toLowerCase(),
                        keywords: f[2] ?? "",
                        tones: f[3] ? f[3].split(" ") : [],
                        group: group,
                        kind: reg.kind
                    });
                }
                reg.groups = names;
                reg.legends = legends;
                reg.groupStart = starts;
                reg.entries = list;
            }
            onLoadFailed: err => Logger.warn("emoji", `can't read ${path}: ${FileViewError.toString(err)}`)
        }
    }
}
