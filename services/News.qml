// services/News.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// What is new in the shell since the build that ran before: the entries of
// assets/NEWS.md (kept with each change, shipped with the package: an
// installed shell has no history to ask) above the newest one this machine
// has been shown. The handover plate (modules/handover) lists them after
// a rebuild, and a key puts an entry's lines on the checklist as things to
// try, under the entry's heading.
//
// The file is read once, as the shell starts. The newest entry shown is
// kept by its id in $XDG_STATE_HOME/criticality/news.json:
//
//   { "seen": "shift-handover" }
//
// A machine with no such file has seen nothing and is shown nothing: the
// newest entry is written down, and what comes after it is new. An id
// that is no longer in the file leaves every entry new (the first `most`).
// Its IPC is the handover's (services/Handover.qml: `handover news`).
Singleton {
    id: root

    readonly property bool armed: true

    // every entry, the newest first: { id, date, title, about, tries }
    // (`tries` a list of lines, what there is to go and try)
    property var entries: []
    // the id of the newest entry shown ("": none yet)
    property string seen: ""
    // the entries above it, as this shell started (they stay listed while
    // it runs, shown or not)
    property var fresh: []
    // they have not been shown and put away yet
    property bool pending: false
    // the file and the state are both read
    property bool loaded: false
    // as many are listed at the most
    readonly property int most: 12
    // why the file gave nothing, "" if it read
    property string trouble: ""

    // The file's text as entries. An entry begins at
    // "## 2026-12-31 its-id: Its heading"; the lines after it up to the
    // first "- " are what it is about, each "- " one thing to try (a line
    // carried over by two spaces goes on with the one before). What comes
    // before the first entry is the file's own word on itself.
    function parse(text: string): var {
        const out = [];
        let at = null, line = -1;
        for (const raw of String(text ?? "").split("\n")) {
            const head = /^## (\d{4}-\d\d-\d\d) ([a-z0-9][a-z0-9-]*): (\S.*)$/.exec(raw);
            if (head) {
                at = {
                    id: head[2],
                    date: head[1],
                    title: head[3].trim(),
                    about: "",
                    tries: []
                };
                out.push(at);
                line = -1;
                continue;
            }
            if (!at || raw.startsWith("#"))
                continue;
            const said = raw.trim();
            if (raw.startsWith("- ")) {
                at.tries.push(said.slice(2).trim());
                line = at.tries.length - 1;
            } else if (said === "") {
                line = -1;
            } else if (line >= 0 && raw.startsWith("  ")) {
                at.tries[line] += " " + said;
            } else if (at.tries.length === 0) {
                at.about += (at.about === "" ? "" : " ") + said;
            }
        }
        return out;
    }

    // what the plate lists: what is new, or with nothing new the last few
    function listed(): var {
        return fresh.length > 0 ? fresh : entries.slice(0, 5);
    }

    function entry(id: string): var {
        return entries.find(e => e.id === id) ?? null;
    }

    // an entry's lines are all on the checklist, under its heading
    function onList(e: var): bool {
        return lines(e).every(t => Checklist.items.some(i => i.group === group(e) && i.text === t));
    }
    function group(e: var): string {
        return Checklist.tidy(e.title, Checklist.longestGroup);
    }
    function lines(e: var): var {
        return (e.tries.length > 0 ? e.tries : [e.title]).map(t => Checklist.tidy(t, Checklist.longest));
    }

    // An entry's lines put on the checklist as things to try, under its
    // heading: how many were added (one there already is not added twice).
    function tryOut(id: string): int {
        const e = entry(id);
        if (!e)
            return 0;
        let n = 0;
        for (const t of lines(e)) {
            if (Checklist.items.some(i => i.group === group(e) && i.text === t))
                continue;
            if (Checklist.add(t, group(e)) !== "")
                n++;
        }
        return n;
    }

    // every entry the plate lists, the oldest first, so that they stand on
    // the checklist in the order they were made
    function tryAll(): int {
        let n = 0;
        for (const e of listed().slice().reverse())
            n += tryOut(e.id);
        return n;
    }

    // They have been shown and put away: the newest is written down, and
    // the next rebuild lists only what comes after it.
    function acknowledge(): void {
        if (!pending || entries.length === 0 || !store.canWrite())
            return;
        pending = false;
        seen = entries[0].id;
        store.save({
            seen: seen
        });
    }

    // entries as text, a paragraph each (ipc: handover news)
    function told(list: var): string {
        return list.map(e => e.date + " " + e.id + ": " + e.title + (e.about !== "" ? "\n  " + e.about : "") + e.tries.map(t => "\n  - " + t).join("")).join("\n");
    }

    property bool fileRead: false
    property bool stateRead: false
    property bool hadSeen: false

    function settle(): void {
        if (loaded || !fileRead || !stateRead)
            return;
        if (entries.length > 0 && !hadSeen) {
            // (nothing was ever shown here: from now on, what is added)
            seen = entries[0].id;
            store.save({
                seen: seen
            });
        } else if (entries.length > 0) {
            const at = entries.findIndex(e => e.id === seen);
            fresh = (at < 0 ? entries : entries.slice(0, at)).slice(0, most);
            pending = fresh.length > 0;
        }
        loaded = true;
    }

    FileView {
        path: Assets.dir + "/NEWS.md"
        printErrors: false
        onLoaded: {
            root.entries = root.parse(text());
            if (root.entries.length === 0)
                root.trouble = "NEWS.md has no entry that reads";
            root.fileRead = true;
            root.settle();
        }
        onLoadFailed: error => {
            root.trouble = "NEWS.md can't be read: " + FileViewError.toString(error);
            Logger.warn("news", root.trouble);
            root.fileRead = true;
            root.settle();
        }
    }

    // (the shell's own: read at the start only)
    StateFile {
        id: store

        name: "news.json"
        tag: "news"
        follow: false
        onTaken: (value, outside) => {
            const kept = value && typeof value.seen === "string" ? value.seen : "";
            if (root.loaded) {
                // (mended after it could not be read: its word from now on)
                root.seen = kept;
                return;
            }
            root.seen = kept;
            root.hadSeen = kept !== "";
            root.stateRead = true;
            root.settle();
        }
    }
}
