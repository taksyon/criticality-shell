pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The emoji picker's table (assets/emoji.tsv, built by tools/gen-emoji.py
// from Unicode's emoji list and CLDR's keywords), the search over it, the
// ones used lately (kept in $XDG_STATE_HOME/criticality/emoji.json, with the
// skin tone), and putting the pick where it's wanted: on the clipboard and,
// with emoji.type, typed into the window that had the keyboard (wtype).
Singleton {
    id: root

    // [{ emoji, name, key (the name in lower case), keywords, tones: [5] or [], group }]
    property var entries: []
    // the group names, in order
    property var groups: []
    // the first entry of each group
    property var groupStart: []
    readonly property bool loaded: entries.length > 0

    // the skin tone for emoji that take one: 0 none (yellow), 1-5 light..dark
    property int tone: 0
    // emoji picked lately, most recent first (base emoji, without a tone)
    property var recent: []
    readonly property int recentMax: 36

    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality"
    readonly property string fontFamily: Config.emoji.font || "Noto Color Emoji"

    // the emoji to show for an entry, in the chosen tone
    function shown(e: var): string {
        return tone > 0 && e.tones.length === 5 ? e.tones[tone - 1] : e.emoji;
    }

    // entries for `text`, best first. Every word must match the name or a
    // keyword: the whole name beats a whole word of it, then a whole keyword,
    // then a name or name word starting with it, then a keyword starting
    // with it, then a match inside a word. Shorter names win ties.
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
        const nameWords = " " + name.replace(/[:,]/g, " ") + " ";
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
        if (keywords.includes(w))
            return 5;
        return 0;
    }

    // the recent ones, as entries
    function recentEntries(): var {
        const byEmoji = {};
        for (const e of entries)
            byEmoji[e.emoji] = e;
        return recent.map(x => byEmoji[x]).filter(e => !!e);
    }

    // Copy it, and (`insert`, with emoji.type on) type it into whatever has
    // the keyboard once the picker has let go of it.
    function pick(e: var, insert: bool): void {
        if (!e)
            return;
        const text = shown(e);
        recent = [e.emoji, ...recent.filter(x => x !== e.emoji)].slice(0, recentMax);
        save();
        Quickshell.execDetached(["wl-copy", "--", text]);
        if (insert && Config.emoji.type)
            Quickshell.execDetached(["sh", "-c", 'sleep 0.12; wtype -- "$1"', "emoji", text]);
    }

    function setTone(t: int): void {
        tone = Math.max(0, Math.min(5, t));
        save();
    }

    function save(): void {
        store.setText(JSON.stringify({
            recent: recent,
            tone: tone
        }));
    }

    FileView {
        id: table

        path: Assets.dir + "/emoji.tsv"
        onLoaded: {
            const list = [];
            const names = [];
            const starts = [];
            let group = -1;
            for (const line of text().split("\n")) {
                if (line.length === 0)
                    continue;
                if (line[0] === "@") {
                    names.push(line.slice(1));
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
                    group: group
                });
            }
            root.groups = names;
            root.groupStart = starts;
            root.entries = list;
        }
        onLoadFailed: err => console.warn("Emoji: couldn't read", path, err)
    }

    FileView {
        id: store

        path: root.stateDir + "/emoji.json"
        printErrors: false
        onLoaded: {
            try {
                const json = JSON.parse(text());
                if (Array.isArray(json?.recent))
                    root.recent = json.recent.filter(x => typeof x === "string").slice(0, root.recentMax);
                if (typeof json?.tone === "number")
                    root.tone = Math.max(0, Math.min(5, json.tone));
            } catch (err) {
                console.warn("Emoji: couldn't read", path, err);
            }
        }
    }

    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", stateDir])
}
