// services/Lamps.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// Lamps scripts light on the bar's status block (bar.status.lamps), below
// the shell's own: a VPN up, a build running, a backup overdue. Each has a
// key, a Material Symbols icon, a level and a line of text; hover one for
// the panel that lists them all, right-click it to put it out. They are
// kept in $XDG_STATE_HOME/criticality/lamps.json, so a restart of the shell
// keeps them lit.
//
//   crit-shell ipc call lamps set vpn vpn_lock ok "wg0 up"
//   crit-shell ipc call lamps clear vpn
//
// Levels: info (teal), ok (green), warn (amber), error (red, flashing).
Singleton {
    id: root

    // [{ key, icon, level, text, at }], in the order they were first lit
    property var lamps: []
    readonly property var levels: ["info", "ok", "warn", "error"]

    function set(key: string, icon: string, level: string, text: string): string {
        if (!/^[A-Za-z0-9][\w.-]{0,31}$/.test(key))
            return "a key is a word: letters, digits, _ . -";
        if (!levels.includes(level))
            return "a level is one of info, ok, warn, error";
        // (lamps.json can't be read: refused, and said why)
        if (!store.canChange())
            return store.refusal;
        const lv = level;
        const i = lamps.findIndex(l => l.key === key);
        const lamp = {
            key: key,
            icon: isGlyph(icon) ? icon : "lightbulb",
            level: lv,
            text: text,
            at: i >= 0 && lamps[i].level === lv && lamps[i].text === text ? lamps[i].at : Date.now()
        };
        const next = lamps.slice();
        if (i >= 0)
            next[i] = lamp;
        else
            next.push(lamp);
        lamps = next;
        store.save(lamps);
        return "";
    }

    // whether the icon font has this name (a ligature is one glyph wide;
    // a name it lacks is drawn as its letters)
    function isGlyph(name: string): bool {
        if (!/^[a-z0-9_]+$/.test(name))
            return false;
        metrics.text = name;
        return metrics.advanceWidth < metrics.font.pixelSize * 1.6;
    }
    TextMetrics {
        id: metrics

        font.family: Config.appearance.iconFont
        font.pixelSize: 24
    }

    // false too while lamps.json can't be read (refused)
    function clear(key: string): bool {
        if (!store.canChange())
            return false;
        const next = lamps.filter(l => l.key !== key);
        if (next.length === lamps.length)
            return false;
        lamps = next;
        store.save(lamps);
        return true;
    }

    // (services/StateFile.qml: an outside change lights or puts out lamps
    // too; while it can't be read, lamps are neither lit nor put out)
    StateFile {
        id: store

        name: "lamps.json"
        shape: "array"
        tag: "lamps"
        delay: 400
        onTaken: (value, outside) => {
            if (Array.isArray(value))
                root.lamps = value.filter(x => x && x.key).map(x => Object.assign({}, x, {
                        icon: root.isGlyph(x.icon ?? "") ? x.icon : "lightbulb"
                    }));
            else if (outside)
                root.lamps = [];
        }
    }

    IpcHandler {
        target: "lamps"

        // light a lamp on the bar for a script; icon a Material Symbols name,
        // level info, ok, warn or error
        function set(key: string, icon: string, level: string, text: string): string {
            return root.set(key, icon, level, text) || "lit " + key + (root.isGlyph(icon) ? "" : ` (no icon called "${icon}": a lightbulb instead)`);
        }
        // put it out
        function clear(key: string): string {
            if (!store.canChange())
                return store.refusal;
            return root.clear(key) ? "cleared " + key : "no lamp " + key;
        }
        // the lamps lit
        function list(): string {
            return root.lamps.map(l => `${l.key.padEnd(12)} ${l.level.padEnd(6)} ${l.icon.padEnd(16)} ${l.text}`).join("\n") || "no lamps";
        }
    }
}
