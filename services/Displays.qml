// services/Displays.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.config

// The screens as Hyprland has them, and changes to them (the displays
// window, modules/displays): mode, place, scale, rotation, mirroring, VRR,
// on or off. A change is made at once over `hyprctl eval 'hl.monitor{…}'`
// (a Lua config, Hyprland 0.57+) and kept only once confirmed: unconfirmed,
// the screens go back as they were after displays.confirm seconds.
//   - A kept layout is saved per screen under its description (make, model,
//     serial), not its port, so a monitor keeps its place whichever socket
//     it is in. It is made again when the shell starts, when Hyprland
//     reloads its config (which puts the config's own monitor rules back),
//     and when that screen is plugged in (displays.restore).
//   - The tablet's rotation (services/Tablet.qml) rides on top, never saved.
//   - External screens' brightness goes over DDC/CI (ddcutil), which needs
//     the I2C buses: programs.criticality-shell.ddc on NixOS, and the i2c
//     group.
//   crit-shell ipc call displays toggle | open | close | list | reset
Singleton {
    id: root

    readonly property bool available: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") && Hyprland.usingLua
    // Hyprland says it takes Lua a moment after the shell starts
    onAvailableChanged: if (available) {
        restoreDue = true;
        refresh();
    }
    // `hyprctl monitors all -j`, disabled screens too
    property var monitors: []
    // description -> { mode, position, scale, transform, vrr, mirror, disabled }
    property var saved: ({})
    // output name -> transform, the tablet's (never saved)
    property var rotation: ({})
    // the screens before a change that waits to be kept (name -> fields)
    property var undo: null
    property int confirmLeft: 0
    readonly property bool confirming: undo !== null
    property string error: ""

    // DDC: output name -> { bus, value, max }; ddcState "" (not looked),
    // "probing", "ok", "missing" (no ddcutil), "denied" (no I2C access)
    property var ddc: ({})
    property string ddcState: ""

    readonly property var internalNames: monitors.filter(m => isInternal(m.name)).map(m => m.name)

    function isInternal(name: string): bool {
        return /^(eDP|LVDS|DSI)-/.test(name);
    }
    function keyOf(m: var): string {
        return (m.description || "").trim() || m.name;
    }
    function byName(name: string): var {
        return monitors.find(m => m.name === name) ?? null;
    }

    // a screen's settings as rule fields
    function fields(m: var): var {
        const mirrored = m.mirrorOf && m.mirrorOf !== "none" ? monitors.find(o => String(o.id) === String(m.mirrorOf)) : null;
        return {
            mode: m.width > 0 ? `${m.width}x${m.height}@${Number(m.refreshRate).toFixed(2)}` : "preferred",
            position: `${m.x}x${m.y}`,
            scale: Number(m.scale) || 1,
            transform: m.transform ?? 0,
            vrr: m.vrr ? 1 : 0,
            mirror: mirrored ? mirrored.name : "",
            disabled: !!m.disabled
        };
    }

    function q(s: var): string {
        return `"${String(s).replace(/\\/g, "\\\\").replace(/"/g, "\\\"")}"`;
    }
    function luaRule(name: string, f: var): string {
        if (f.disabled)
            return `hl.monitor({ output = ${q(name)}, disabled = true })`;
        const parts = [`output = ${q(name)}`, `mode = ${q(f.mode || "preferred")}`, `position = ${q(f.position || "auto")}`, `scale = ${Number(f.scale) || 1}`, `transform = ${Math.max(0, Math.min(7, f.transform | 0))}`, `vrr = ${f.vrr | 0}`];
        if (f.mirror)
            parts.push(`mirror = ${q(f.mirror)}`);
        // the shell's edges (services/Reserved.qml) go with every rule
        const z = Reserved.zones[name];
        if (z)
            parts.push(`reserved = { left = ${z[0]}, top = ${z[1]}, right = ${z[2]}, bottom = ${z[3]} }`);
        return `hl.monitor({ ${parts.join(", ")} })`;
    }

    // make these rules now: { name: fields }
    function send(rules: var): void {
        const lua = Object.keys(rules).map(n => luaRule(n, rules[n])).join("; ");
        if (!lua || !available)
            return;
        evalProc.exec(["hyprctl", "eval", lua]);
    }

    // change screens, to be kept or put back: { name: { field: value } }
    function apply(changes: var): void {
        const rules = {};
        const before = undo ?? {};
        for (const name of Object.keys(changes)) {
            const m = byName(name);
            if (!m)
                continue;
            const now = fields(m);
            if (!(name in before))
                before[name] = now;
            rules[name] = Object.assign({}, now, changes[name]);
            if (name in rotation && !("transform" in changes[name]))
                rules[name].transform = rotation[name];
        }
        if (Object.keys(rules).length === 0)
            return;
        // a rotation picked by hand outranks the tablet's
        for (const name of Object.keys(rules))
            if ("transform" in changes[name] && name in rotation) {
                const r = Object.assign({}, rotation);
                delete r[name];
                rotation = r;
            }
        send(rules);
        if (Config.displays.confirm > 0) {
            undo = before;
            confirmLeft = Config.displays.confirm;
            confirmTimer.restart();
        } else {
            undo = before;
            keep();
        }
    }

    // keep what apply() did: save it for these screens
    function keep(): void {
        if (!undo)
            return;
        const names = Object.keys(undo);
        undo = null;
        confirmTimer.stop();
        // read back what Hyprland made of it, then save that
        pendingSave = names;
        refresh();
    }
    property var pendingSave: []

    // put the screens back as they were before apply()
    function revert(): void {
        if (!undo)
            return;
        const before = undo;
        undo = null;
        confirmTimer.stop();
        send(before);
        refresh();
    }

    // the tablet's rotation for one screen; `t` < 0 hands it back
    function rotate(name: string, t: int): void {
        const r = Object.assign({}, rotation);
        if (t < 0)
            delete r[name];
        else
            r[name] = t;
        rotation = r;
        const m = byName(name);
        if (!m || m.disabled)
            return;
        const f = fields(m);
        const s = saved[keyOf(m)];
        // (not compared with what the screen has: that is read a moment
        // after a change, and two quick turns would cancel out)
        f.transform = t >= 0 ? t : (s?.transform ?? 0);
        // the place stays; Hyprland moves nothing else out of the way
        const rule = {};
        rule[name] = f;
        send(rule);
    }

    // make the kept layouts (and the tablet's rotation) again
    function restore(): void {
        if (!available || undo)
            return;
        const rules = {};
        for (const m of monitors) {
            const s = Config.displays.restore ? saved[keyOf(m)] : null;
            if (!s && !(m.name in rotation))
                continue;
            const f = Object.assign(fields(m), s ?? {});
            if (m.name in rotation)
                f.transform = rotation[m.name];
            const now = fields(m);
            if (JSON.stringify(f) !== JSON.stringify(now))
                rules[m.name] = f;
        }
        send(rules);
    }

    // forget the kept layouts and go back to the config's
    function reset(): void {
        saved = {};
        saveTimer.restart();
        if (available)
            Quickshell.execDetached(["hyprctl", "reload", "config-only"]);
    }

    function refresh(): void {
        if (available)
            query.running = true;
    }

    // ---- DDC brightness -------------------------------------------------

    function probeDdc(): void {
        if (ddcProbe.running)
            return;
        ddcState = "probing";
        ddcProbe.running = true;
    }

    // 0..1, written a moment after the last change
    function setDdc(name: string, v: real): void {
        const d = ddc[name];
        if (!d)
            return;
        const value = Math.round(Math.max(0, Math.min(1, v)) * d.max);
        const n = Object.assign({}, ddc);
        n[name] = Object.assign({}, d, {
            value: value
        });
        ddc = n;
        ddcPending[name] = value;
        ddcWrite.restart();
    }
    property var ddcPending: ({})

    Timer {
        id: ddcWrite

        interval: 300
        onTriggered: {
            for (const name of Object.keys(root.ddcPending)) {
                const d = root.ddc[name];
                if (d)
                    Quickshell.execDetached(["ddcutil", "--bus", String(d.bus), "setvcp", "10", String(root.ddcPending[name])]);
            }
            root.ddcPending = {};
        }
    }

    Process {
        id: ddcProbe

        command: ["sh", "-c", `
            command -v ddcutil >/dev/null 2>&1 || { echo missing; exit 0; }
            ok=
            for d in /dev/i2c-*; do [ -r "$d" ] && [ -w "$d" ] && ok=1; done
            [ -n "$ok" ] || { echo denied; exit 0; }
            echo ok
            ddcutil detect --brief 2>/dev/null |
              awk '/I2C bus:/ { sub(/.*i2c-/, ""); b = $0 }
                   /DRM[_ ]connector:/ { sub(/.*card[0-9]+-/, ""); print b, $0 }' |
              while read -r b c; do
                v=$(ddcutil --bus "$b" getvcp 10 --brief 2>/dev/null)
                printf '%s\\t%s\\t%s\\n' "$c" "$b" "$v"
              done`]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n").filter(l => !!l);
                root.ddcState = lines.shift() ?? "missing";
                const found = {};
                for (const l of lines) {
                    const [name, bus, reply] = l.split("\t");
                    // "VCP 10 C 50 100": continuous, now, most
                    const w = (reply || "").trim().split(/\s+/);
                    if (w[0] === "VCP" && w[2] === "C")
                        found[name] = {
                            bus: Number(bus),
                            value: Number(w[3]),
                            max: Number(w[4]) || 100
                        };
                }
                root.ddc = found;
            }
        }
    }

    // ---- reading and keeping -------------------------------------------

    Process {
        id: query

        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = [];
                try {
                    list = JSON.parse(text);
                } catch (e) {
                    return;
                }
                root.monitors = Array.isArray(list) ? list : [];
                if (root.pendingSave.length > 0) {
                    const s = Object.assign({}, root.saved);
                    for (const name of root.pendingSave) {
                        const m = root.byName(name);
                        if (!m)
                            continue;
                        const f = root.fields(m);
                        // the tablet's turn isn't the screen's
                        if (name in root.rotation)
                            delete f.transform;
                        s[root.keyOf(m)] = f;
                    }
                    root.pendingSave = [];
                    root.saved = s;
                    saveTimer.restart();
                }
                if (root.restoreDue) {
                    root.restoreDue = false;
                    root.restore();
                }
            }
        }
    }
    property bool restoreDue: false

    Process {
        id: evalProc

        stdout: StdioCollector {
            onStreamFinished: {
                const t = text.trim();
                root.error = t.startsWith("error") ? t.replace(/^error:\s*/, "") : "";
                after.restart();
            }
        }
    }
    // Hyprland's own answer to a change, a moment later
    Timer {
        id: after

        interval: 400
        onTriggered: root.refresh()
    }

    Timer {
        id: confirmTimer

        interval: 1000
        repeat: true
        onTriggered: {
            root.confirmLeft -= 1;
            if (root.confirmLeft <= 0)
                root.revert();
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n === "configreloaded" || n === "monitoradded") {
                root.restoreDue = true;
                settle.restart();
            } else if (n === "monitorremoved") {
                settle.restart();
            }
        }
    }
    // let a new screen (or a reload) settle before reading
    Timer {
        id: settle

        interval: 700
        onTriggered: {
            root.refresh();
            if (root.ddcState !== "" && root.ddcState !== "probing")
                root.probeDdc();
        }
    }

    Timer {
        id: saveTimer

        interval: 300
        onTriggered: store.setText(JSON.stringify(root.saved, null, 2) + "\n")
    }

    FileView {
        id: store

        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/displays.json"
        printErrors: false
        onLoaded: {
            try {
                const s = JSON.parse(text());
                if (s && typeof s === "object")
                    root.saved = s;
            } catch (err) {}
            root.restoreDue = true;
            root.refresh();
        }
        onLoadFailed: {
            root.restoreDue = true;
            root.refresh();
        }
    }

    IpcHandler {
        target: "displays"

        // the displays window
        function toggle(): void {
            ShellApps.find("displays").toggle();
        }
        function open(): void {
            ShellApps.find("displays").open();
        }
        function close(): void {
            ShellState.displaysWindowOpen = false;
        }
        // each screen, a line apiece: its name, mode, place, scale, rotation,
        // what it mirrors, and whether a layout is kept for it
        function list(): string {
            return root.monitors.map(m => {
                const f = root.fields(m);
                return [m.name, f.disabled ? "off" : f.mode, f.position, f.scale, f.transform, f.mirror ? "mirror " + f.mirror : "", root.saved[root.keyOf(m)] ? "kept" : ""].filter(s => s !== "").join("\t");
            }).join("\n");
        }
        // change one thing about a screen, as the window would: mode
        // (2560x1440@144), position (1920x0), scale, transform (0-7), vrr
        // (0-2), mirror (another output, or "" for none) or disabled (true or
        // false). It waits to be kept like any change: the window opens with
        // the strip that asks, and displays keep answers it
        function set(output: string, field: string, value: string): string {
            if (!root.byName(output))
                return "no screen " + output;
            let v;
            switch (field) {
            case "mode":
            case "position":
            case "mirror":
                v = value;
                break;
            case "scale":
                v = Number(value);
                if (!(v > 0))
                    return "a scale is a number above 0";
                break;
            case "transform":
            case "vrr":
                v = parseInt(value);
                if (isNaN(v))
                    return field + " is a number";
                break;
            case "disabled":
                v = value === "true" || value === "on" || value === "1";
                break;
            default:
                return "a field is one of mode, position, scale, transform, vrr, mirror, disabled";
            }
            const c = {};
            c[field] = v;
            const ch = {};
            ch[output] = c;
            ShellApps.find("displays").open();
            root.apply(ch);
            return root.confirming ? `changed; keep it with \`displays keep\` within ${root.confirmLeft} s` : "changed";
        }
        // keep the change, or put it back
        function keep(): string {
            if (!root.confirming)
                return "nothing to keep";
            root.keep();
            return "kept";
        }
        function revert(): string {
            if (!root.confirming)
                return "nothing to put back";
            root.revert();
            return "put back";
        }
        // forget the kept layouts and reload Hyprland's config (its monitor
        // rules again)
        function reset(): void {
            root.reset();
        }
    }
}
