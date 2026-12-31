// services/BarLayout.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// What stands on each screen's bar, and the bar's settings changed from the
// bar itself (the EDIT BAR page of its menu, modules/popouts/BarEdit.qml,
// and an entry dragged along the bar while that page is up). A screen
// named in bar.screens with a list of its own shows that one; every other
// screen shows bar.entries.
//
// Every change made here is a step that can be taken back (undo), the
// last twenty of them, for as long as the page is up; the bar as it stood
// when the page opened is kept beside them (reset), and the shell's own
// bar is one step away (toDefaults), itself a step like any other.
Singleton {
    id: root

    // the screen whose bar is being edited (the page is up there), or ""
    property string editing: ""

    // ---- steps back ----

    // the changes made since the page opened, oldest first: { what, was },
    // `was` the keys changed (dotted, under `bar`) with what they held
    property var steps: []
    readonly property int depth: 20
    // every setting of the bar as the page opened: { key: value }, or null
    property var opened: null
    // when the page went because the bar moved to another edge (ms), 0
    // otherwise: opened again soon after, it is the same sitting, with
    // its steps and its bar to go back to
    property real leftAt: 0

    // The bar's settings, as dotted keys under `bar`: every key the
    // defaults hold, a section (an object that holds something there)
    // gone into. Not the sizes the shell keeps for each edge by itself.
    readonly property var kept: ["sideSizes"]
    readonly property var leaves: {
        const out = [];
        const walk = (at, prefix) => {
            for (const key of Object.keys(at)) {
                const v = at[key];
                if (prefix === "" && root.kept.includes(key))
                    continue;
                if (v !== null && typeof v === "object" && !Array.isArray(v) && Object.keys(v).length > 0)
                    walk(v, prefix + key + ".");
                else
                    out.push(prefix + key);
            }
        };
        walk(Config.defaultOf("bar") ?? {}, "");
        return out;
    }

    // what a key under `bar` holds now, as plain JSON
    function read(key: string): var {
        let at = Config.bar;
        for (const part of key.split("."))
            at = at?.[part];
        if (at === undefined)
            return undefined;
        // (a list of the adapter's is not an Array)
        const listy = at !== null && typeof at === "object" && at.length !== undefined;
        return JSON.parse(JSON.stringify(listy ? Array.from(at) : at));
    }
    // a value as text, the keys of its objects in one order: two that
    // hold the same are the same text
    function canon(v: var): string {
        if (Array.isArray(v))
            return "[" + v.map(e => canon(e)).join(",") + "]";
        if (v !== null && typeof v === "object")
            return "{" + Object.keys(v).sort().map(k => JSON.stringify(k) + ":" + canon(v[k])).join(",") + "}";
        return JSON.stringify(v) ?? "null";
    }
    function snapshot(): var {
        const out = {};
        for (const key of leaves)
            out[key] = read(key);
        return out;
    }
    // the bar holds something other than `to` says ({ key: value })
    function differs(to: var): bool {
        return to !== null && Object.keys(to).some(key => canon(read(key)) !== canon(to[key]));
    }

    // The page is up: a new sitting, unless it comes back from a move of
    // the bar that shut it a moment ago.
    function begin(): void {
        const back = opened !== null && leftAt > 0 && Date.now() - leftAt < 120000;
        leftAt = 0;
        if (back)
            return;
        steps = [];
        opened = snapshot();
    }

    // Several keys under `bar` at once ({ key: value }): on the bar at
    // once and into the file in one write, and one step back (`what`
    // names it; `step` false for a step being taken back). A key that
    // already holds its value is left out; with none left nothing is done.
    function putAll(changes: var, what: string, step = true): bool {
        const was = {}, now = {};
        for (const key of Object.keys(changes)) {
            const old = read(key);
            if (old === undefined || canon(old) === canon(changes[key]))
                continue;
            was[key] = old;
            now["bar." + key] = changes[key];
        }
        if (Object.keys(now).length === 0)
            return false;
        if (step)
            steps = steps.concat([
                {
                    what: what,
                    was: was
                }
            ]).slice(-depth);
        // A side that comes with its size (a reset, the defaults, a
        // profile): that size is the one the edge is to have, not the one
        // the bar last stood at there (ShellJson puts that one back).
        const side = changes.side;
        const dim = side === "top" || side === "bottom" ? "height" : "width";
        if (was.side !== undefined && changes[dim] !== undefined && Config.bar.sideSizes[side] !== changes[dim]) {
            Config.bar.sideSizes[side] = changes[dim];
            now["bar.sideSizes." + side] = changes[dim];
        }
        for (const key of Object.keys(was)) {
            const path = key.split(".");
            let at = Config.bar;
            for (const part of path.slice(0, -1))
                at = at[part];
            at[path[path.length - 1]] = changes[key];
        }
        // (a write that fails is said by ShellJson, in a toast of its own)
        ShellJson.putAll(now);
        return true;
    }

    // the last step taken back; false with none
    function undo(): bool {
        if (steps.length === 0)
            return false;
        const step = steps[steps.length - 1];
        steps = steps.slice(0, -1);
        putAll(step.was, "", false);
        return true;
    }
    // the bar as it was when the page opened
    function reset(): bool {
        return opened !== null && putAll(opened, "reset");
    }
    // the shell's own bar
    function toDefaults(): bool {
        const all = {};
        for (const key of leaves)
            all[key] = Config.defaultOf("bar." + key);
        return putAll(all, "defaults");
    }

    // the screen has a list of its own
    function own(screen: string): bool {
        return Array.isArray(Config.bar.screens?.[screen]?.entries);
    }
    // what its bar holds, as written (Bar.qml's `shown` is what is drawn)
    function entries(screen: string): var {
        return Array.from(own(screen) ? Config.bar.screens[screen].entries : Config.bar.entries);
    }

    // one key under `bar`, on the bar at once and into the file
    function put(key: string, value: var): void {
        const one = {};
        one[key] = value;
        putAll(one, key);
    }

    // the list the screen shows: its own where it has one, else everyone's
    function setEntries(screen: string, list: var): void {
        if (!own(screen)) {
            put("entries", list);
            return;
        }
        const all = Object.assign({}, Config.bar.screens);
        all[screen] = Object.assign({}, all[screen], {
            entries: list
        });
        put("screens", all);
    }
    // A list of its own for the screen, begun as a copy of what it shows
    // now; or that list dropped, and bar.entries again.
    function setOwn(screen: string, on: bool): void {
        if (screen === "" || on === own(screen))
            return;
        const all = Object.assign({}, Config.bar.screens);
        if (on) {
            all[screen] = Object.assign({}, all[screen], {
                entries: entries(screen)
            });
        } else {
            const rest = Object.assign({}, all[screen]);
            delete rest.entries;
            if (Object.keys(rest).length > 0)
                all[screen] = rest;
            else
                delete all[screen];
        }
        put("screens", all);
    }
}
