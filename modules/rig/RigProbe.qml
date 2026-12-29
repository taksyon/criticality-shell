// modules/rig/RigProbe.qml
// A test hook for the rig (tools/rig), not a feature. shell.qml loads it
// only when the shell runs with CRITICALITY_RIG=1 on a fake Hyprland in a
// rig's scratch runtime directory, so a normal session has no "rig" IPC
// target at all.
//
//     crit-shell ipc call rig probe "ShellState.settingsOpen"
//
// evaluates a JavaScript expression against the shell's singletons
// (qs.services, qs.config, and Instruments of qs.modules.tools) and
// answers one line of JSON: {"ok":true,"value":...} or
// {"ok":false,"error":"..."}. The expression runs with the shell's own
// rights, so it can also set a property or call a function. Never set the
// variable in a real session.
//
// "rig probeEncoded" takes the expression percent-encoded (what the rig
// itself calls).
//
// An expression also has `root`, this object, for what no singleton
// holds: root.frame() is the frame window of a screen (ContentWindow),
// root.panel("popouts") one of its plates (isOpen, and `current` for the
// bar's panels), root.shutter.preview the screenshot preview (its
// retouching desk, a Retouch, is root.shutter.preview.desk while the
// window is up), root.liveCore() the live wallpaper, root.find() and
// root.spot() look an item up and say where it is.

import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    // modules/drawers/Drawers.qml as shell.qml made it: a frame window
    // for each screen
    property var frames: null
    // modules/shutter/Shutter.qml as shell.qml made it
    property var shutter: null
    // the loader of modules/background/Wallpaper.qml in shell.qml
    property var wallpaper: null
    // the loader of modules/lock/Lock.qml in shell.qml (a rig has no
    // logind to put the machine to sleep and wake it)
    property var lock: null
    // the loaders of modules/switcher/Switcher.qml and of
    // modules/fuelmap/FuelMapWindow.qml in shell.qml
    property var switcher: null
    property var fuelMap: null

    // the live wallpaper (modules/background/Core.qml) of the first
    // screen, or null while it is off
    function liveCore(): var {
        const wins = root.wallpaper?.item?.instances ?? [];
        return wins.length > 0 ? root.find(wins[0].contentItem, "objectName", "liveCore") : null;
    }

    // the frame window (ContentWindow) of the screen with that name, or
    // of the first screen
    function frame(screen: string): var {
        const scopes = root.frames?.instances ?? [];
        for (let i = 0; i < scopes.length; i++) {
            const win = scopes[i].frame;
            if (win && (!screen || win.screen?.name === screen))
                return win;
        }
        return null;
    }

    // a plate of the frame by its key in services/ShellPlates.qml (its
    // name in services/Stacking.qml: "popouts", "dashboard", "launcher",
    // ..., and "bench" and "bay", which don't stack)
    function panel(name: string, screen: string): var {
        return root.frame(screen)?.plateItems[name] ?? null;
    }

    // which of the plates that stack are out: {name: true|false}, and for
    // the bar's panels the name of the one that is ("" for none)
    function plates(screen: string): var {
        const win = root.frame(screen);
        if (!win)
            return null;
        const out = {};
        for (const name in win.panels)
            out[name] = !!win.panels[name].isOpen;
        out.current = win.panels.popouts.current;
        return out;
    }

    // the first item on show under `top` (the frame's when null) whose
    // property `key` is `value`: find(null, "text", "CLAUDE CODE")
    function find(top: var, key: string, value: var): var {
        function walk(item) {
            if (!item || item.visible === false)
                return null;
            if (item[key] === value)
                return item;
            const kids = item.children || [];
            for (let i = 0; i < kids.length; i++) {
                const found = walk(kids[i]);
                if (found)
                    return found;
            }
            // (what a Flickable or a list holds is under its contentItem,
            // which is not among its children)
            if (item.contentItem && item.contentItem !== item && !Array.prototype.includes.call(kids, item.contentItem))
                return walk(item.contentItem);
            return null;
        }
        return walk(top ?? root.frame("")?.contentItem ?? null);
    }

    // the middle of an item in its window's coordinates, [x, y] (for a
    // layer surface that fills the screen these are screen coordinates)
    function spot(item: var): var {
        if (!item)
            return null;
        const at = item.mapToItem(null, item.width / 2, item.height / 2);
        return [at.x, at.y];
    }

    // state files of a check's own (services/StateFile.qml), by name
    property var stateFiles: ({})
    // expressions coming in parts, by the name each was given (probePart)
    property var parts: ({})

    // One, made the first time it is asked for by name, with `options`
    // (delay, follow, json, shape, indent, newline) set as it is made: it reads
    // its file then. What it hands over is kept in its `seen`, as
    // [{value, outside, at}].
    function stateFile(name: string, options: var): var {
        if (stateFiles[name])
            return stateFiles[name];
        const o = options ?? {};
        const set = ["delay", "follow", "json", "shape", "indent", "newline"].filter(k => o[k] !== undefined).map(k => k + ": " + JSON.stringify(o[k]) + "\n").join("");
        const made = Qt.createQmlObject("import qs.services\nStateFile {\nname: " + JSON.stringify(name) + "\n" + set + "property var seen: []\nonTaken: (value, outside) => seen.push({ value: value, outside: outside, at: Date.now() })\n}\n", root, "RigStateFile.qml");
        const all = Object.assign({}, stateFiles);
        all[name] = made;
        stateFiles = all;
        return made;
    }

    // it goes, as a window's would (a waiting save is written)
    function dropStateFile(name: string): void {
        const made = stateFiles[name];
        if (!made)
            return;
        const all = Object.assign({}, stateFiles);
        delete all[name];
        stateFiles = all;
        made.destroy();
    }

    // A QML object of a check's own that outlives its probe (what an
    // expression makes itself goes, handlers and all, with the expression)
    property var made: []
    function make(qml: string): var {
        const o = Qt.createQmlObject(qml, root, "RigMade.qml");
        made = [...made, o];
        return o;
    }

    function evaluate(expr: string): string {
        let probe = null;
        try {
            probe = Qt.createQmlObject("import QtQuick\nimport Quickshell\nimport Quickshell.Hyprland\nimport qs.services\nimport qs.config\nimport qs.modules.tools\nQtObject {\nfunction run() {\nreturn (" + expr + "\n);\n}\n}\n", root, "RigProbeExpr.qml");
            const value = probe.run();
            const text = JSON.stringify(value === undefined ? null : value);
            return "{\"ok\":true,\"value\":" + (text === undefined ? "null" : text) + "}";
        } catch (e) {
            return JSON.stringify({
                ok: false,
                error: String(e && e.qmlErrors ? e.qmlErrors.map(q => q.message).join("; ") : e)
            });
        } finally {
            if (probe)
                probe.destroy();
        }
    }

    Component.onCompleted: console.warn("RigProbe: the test rig's probe is on (CRITICALITY_RIG=1): `ipc call rig probe` evaluates any expression")

    IpcHandler {
        target: "rig"

        function probe(expr: string): string {
            return root.evaluate(expr);
        }

        // the same with the expression percent-encoded: the command line
        // takes an argument like "[1, 2]" for a list and splits it
        function probeEncoded(expr: string): string {
            return root.evaluate(decodeURIComponent(expr));
        }

        // the same, sent in parts and then asked for by the name they were
        // given: Quickshell loses a call of some 15 KB now and then, and it
        // is never answered
        function probePart(id: string, part: string): void {
            root.parts[id] = (root.parts[id] ?? "") + part;
        }
        function probeParts(id: string): string {
            const expr = root.parts[id] ?? "";
            delete root.parts[id];
            return root.evaluate(decodeURIComponent(expr));
        }
    }
}
