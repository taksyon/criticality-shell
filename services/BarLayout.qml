// services/BarLayout.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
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
//
// Profiles (bar.profiles) are named copies of some of those settings: one
// is saved from the bar as it stands, and put back on it by name, from
// the page, over IPC (`bar profile`), or by itself when the outputs
// connected come to be the ones it names. Nothing switches by itself
// until a profile names outputs.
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
    // the shell's own bar: every setting but the profiles, which are
    // the user's own work, and which of them is in force
    function shellsOwn(): var {
        const all = {};
        for (const key of leaves)
            if (key !== "profiles" && key !== "profile")
                all[key] = Config.defaultOf("bar." + key);
        return all;
    }
    function toDefaults(): bool {
        return putAll(shellsOwn(), "defaults");
    }

    // ---- profiles ----

    // (touched from shell.qml, so a screen plugged in is seen from the start)
    readonly property bool armed: true

    // bar.profiles as written, less what is not a profile: { name: {...} }
    readonly property var profiles: {
        const all = Config.bar.profiles, out = {};
        if (all === null || typeof all !== "object" || Array.isArray(all))
            return out;
        for (const name of Object.keys(all).sort())
            if (all[name] !== null && typeof all[name] === "object" && !Array.isArray(all[name]))
                out[name] = all[name];
        return out;
    }
    readonly property var profileNames: Object.keys(profiles)
    // What SAVE puts in a profile: where the bar stands and how big, what
    // is on it (each screen's own list too) and its lamps. One written by
    // hand may hold any other key of `bar` as well, or fewer.
    readonly property var profileKeys: leaves.filter(k => ["side", "width", "height", "persistent", "entries", "screens"].includes(k) || k.startsWith("status."))

    // a profile's settings as { dotted key: value }: every key of the
    // bar's it holds (`outputs` is not one)
    function flat(profile: var): var {
        const out = {};
        for (const key of leaves) {
            if (key === "profiles" || key === "profile")
                continue;
            let at = profile;
            for (const part of key.split("."))
                at = at !== null && typeof at === "object" ? at[part] : undefined;
            if (at !== undefined)
                out[key] = at;
        }
        return out;
    }
    // the profile in force no longer says what the bar holds
    function strayed(name: string): bool {
        return profiles[name] !== undefined && differs(flat(profiles[name]));
    }
    function copyOf(v: var): var {
        return JSON.parse(JSON.stringify(v));
    }

    // The profile put on the bar: the keys it holds, in one step. False
    // when there is none by that name.
    function applyProfile(name: string): bool {
        const profile = profiles[name];
        if (profile === undefined)
            return false;
        const changes = flat(copyOf(profile));
        changes.profile = name;
        putAll(changes, "profile " + name);
        return true;
    }
    // The bar as it stands kept under `name`: a new profile, or that one
    // written over (its outputs stay, and so does any other key of the
    // bar's it held, brought up to date). "" or why not.
    function saveProfile(name: string): string {
        name = name.trim();
        if (name === "")
            return "A profile needs a name";
        const had = profiles[name];
        const keys = Array.from(profileKeys);
        if (had !== undefined)
            for (const key of Object.keys(flat(had)))
                if (!keys.includes(key))
                    keys.push(key);
        const body = {};
        if (Array.isArray(had?.outputs))
            body.outputs = copyOf(had.outputs);
        for (const key of keys) {
            const path = key.split(".");
            let at = body;
            for (const part of path.slice(0, -1))
                at = at[part] ?? (at[part] = {});
            at[path[path.length - 1]] = read(key);
        }
        const all = copyOf(profiles);
        all[name] = body;
        putAll({
            profiles: all,
            profile: name
        }, "save " + name);
        return "";
    }
    function renameProfile(from: string, to: string): string {
        to = to.trim();
        if (profiles[from] === undefined || to === from)
            return "";
        if (to === "")
            return "A profile needs a name";
        if (profiles[to] !== undefined)
            return "There is a profile " + to + " already";
        const all = {};
        for (const name of profileNames)
            all[name === from ? to : name] = copyOf(profiles[name]);
        const changes = {
            profiles: all
        };
        if (Config.bar.profile === from)
            changes.profile = to;
        putAll(changes, "rename " + from);
        return "";
    }
    function removeProfile(name: string): void {
        if (profiles[name] === undefined)
            return;
        const all = copyOf(profiles);
        delete all[name];
        const changes = {
            profiles: all
        };
        if (Config.bar.profile === name)
            changes.profile = "";
        putAll(changes, "remove " + name);
    }

    // ---- a profile by the outputs connected ----

    // The outputs connected: the connector's name (DP-1), and what
    // Hyprland says the monitor is (make, model, serial: the same
    // whichever socket it is in, and what the displays window keeps a
    // layout by), or the name again where nothing says.
    readonly property var outputs: Quickshell.screens.map(s => ({
                name: s.name,
                id: (Hyprland.monitors.values.find(m => m.name === s.name)?.description ?? "").trim() || s.name
            }))
    // one of `outs` answers to the name a profile gives: its connector,
    // or what the monitor is, in any case
    function among(outs: var, named: string): bool {
        const want = String(named).trim().toLowerCase();
        return want !== "" && outs.some(o => o.name.toLowerCase() === want || o.id.toLowerCase() === want);
    }
    function outputsOf(name: string): var {
        const list = profiles[name]?.outputs;
        return Array.isArray(list) ? list.filter(o => typeof o === "string" && o.trim() !== "") : [];
    }
    // The profile for these outputs: one whose every output is among
    // them; of several, the one that names the most, then the first by
    // name. "" with none.
    function profileFor(outs: var): string {
        let best = "", most = 0;
        for (const name of profileNames) {
            const named = outputsOf(name);
            if (named.length > most && named.every(o => among(outs, o))) {
                best = name;
                most = named.length;
            }
        }
        return best;
    }
    // A profile for the outputs connected now (by what the monitors are),
    // or for none: from then on it is put on the bar whenever they are.
    function setOutputs(name: string, on: bool): void {
        if (profiles[name] === undefined)
            return;
        const all = copyOf(profiles);
        // (first in it, for a file read by eye)
        const body = on ? {
            outputs: outputs.map(o => o.id)
        } : {};
        for (const key of Object.keys(all[name]))
            if (key !== "outputs")
                body[key] = all[name][key];
        all[name] = body;
        putAll({
            profiles: all
        }, "outputs of " + name);
    }

    // The set of outputs last looked at (as text), or null before the
    // first look: a profile is put on only as the set changes, so one
    // picked by hand since stands until a screen comes or goes, over a
    // restart of the shell too (bar.json keeps the set).
    property var judged: null
    function setOf(outs: var): string {
        return outs.map(o => o.name + "\t" + o.id).sort().join("\n");
    }
    // The outputs have changed, perhaps: the profile for them goes on
    // the bar, unless it is the one in force already (what was changed on
    // it since stays). Returns the profile put on, or "".
    function judge(outs: var): string {
        const set = setOf(outs);
        if (set === judged)
            return "";
        judged = set;
        store.save({
            outputs: set
        });
        const name = profileFor(outs);
        if (name === "" || name === Config.bar.profile)
            return "";
        applyProfile(name);
        Toasts.show("Bar profile " + name.toUpperCase(), "For the screens connected now", "monitor", "info", -1);
        return name;
    }

    // a dock brings its screens one by one, and Hyprland says what a new
    // one is a moment after it is there: one look, once they have settled
    Timer {
        id: settle

        interval: 800
        onTriggered: if (store.ready)
            root.judge(root.outputs)
    }
    onOutputsChanged: settle.restart()

    StateFile {
        id: store

        name: "bar.json"
        tag: "bar"
        // (the shell's own note: nobody else writes it)
        follow: false
        onTaken: value => {
            if (typeof value?.outputs === "string")
                root.judged = value.outputs;
            settle.restart();
        }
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
    // ---- a screen's own side and size ----

    // The screen has a side or a size of its own (bar.screens.<output>:
    // `side`, `width`, `height`; read through Tokens.bar.sideOn and its
    // neighbours). The sizes kept for each edge (bar.sideSizes) are
    // everyone's bar's alone: a screen's own entry holds a width and a
    // height, and takes whichever its side asks for.
    readonly property var placeKeys: ["side", "width", "height"]
    function ownPlace(screen: string): bool {
        const own = Config.bar.screens?.[screen];
        return !!own && typeof own === "object" && placeKeys.some(k => own[k] !== undefined);
    }
    // `side`, `width` or `height` where this screen reads it: its own
    // entry where it has a place of its own, else everyone's
    function setPlace(screen: string, key: string, value: var): void {
        if (!ownPlace(screen)) {
            put(key, value);
            return;
        }
        const all = Object.assign({}, Config.bar.screens);
        all[screen] = Object.assign({}, all[screen]);
        all[screen][key] = value;
        put("screens", all);
    }
    // A side and a size of its own for the screen, begun as what it has
    // now; or those dropped, and everyone's again.
    function setOwnPlace(screen: string, on: bool): void {
        if (screen === "" || on === ownPlace(screen))
            return;
        const all = Object.assign({}, Config.bar.screens);
        if (on) {
            all[screen] = Object.assign({}, all[screen], {
                side: Tokens.bar.sideOn(screen),
                width: Tokens.bar.sizeOn(screen, false),
                height: Tokens.bar.sizeOn(screen, true)
            });
        } else {
            const rest = Object.assign({}, all[screen]);
            for (const key of placeKeys)
                delete rest[key];
            if (Object.keys(rest).length > 0)
                all[screen] = rest;
            else
                delete all[screen];
        }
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
