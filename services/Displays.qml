// services/Displays.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Criticality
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

    // DDC: output name -> { bus, value, max, stands }: `value` the level
    // asked for, `stands` the last one it said it was at, or took.
    // ddcState "" (not looked), "probing", "ok", "missing" (no ddcutil),
    // "denied" (no I2C access)
    property var ddc: ({})
    property string ddcState: ""
    // the monitors that answered, one name each: its writer is made by it
    property list<string> ddcNames: []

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
        store.save(saved);
        if (available)
            Quickshell.execDetached(["hyprctl", "reload", "config-only"]);
    }

    function refresh(): void {
        if (available)
            query.running = true;
    }

    // ---- DDC brightness -------------------------------------------------

    function probeDdc(): void {
        ddcTries = 0;
        lookDdc();
    }
    // a level was refused while the monitors were being looked at: again
    property bool ddcDue: false
    function lookDdc(): void {
        if (ddcProbe.running)
            return;
        ddcAgain.stop();
        ddcTold = Object.keys(ddc).filter(n => ddcBusy(n));
        ddcState = "probing";
        ddcProbe.running = true;
    }

    // A monitor that is waking up doesn't answer at first: one that is on
    // and has not is asked again, three times at most (it may have no
    // DDC/CI, or have it turned off in its own menu).
    property int ddcTries: 0

    Timer {
        id: ddcAgain

        interval: 4000
        onTriggered: {
            root.ddcTries++;
            root.lookDdc();
        }
    }

    // 0..1; the monitor follows as fast as it takes it (DdcWriter below)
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
        if (!ddcTold.includes(name))
            ddcTold.push(name);
        ddcPending[name] = value;
        if (!ddcWrite.running)
            ddcWrite.start();
    }
    // what the monitors have still to be told: output name -> value
    property var ddcPending: ({})
    // the monitors told something since the look at them began, which reads
    // them in turn and takes seconds: what it read of one may be older
    property var ddcTold: []

    // a moment for a key held or a rod dragged to say more
    Timer {
        id: ddcWrite

        interval: 60
        onTriggered: {
            for (const w of ddcWriters.instances)
                w.next();
        }
    }

    // One write at a time to each monitor, the latest value next: a write
    // takes a good part of a second, and two at once on one bus fail or
    // land in the wrong order. The monitors go side by side.
    Variants {
        id: ddcWriters

        model: root.ddcNames

        Process {
            id: writer

            required property string modelData
            property int telling: 0

            function next(): void {
                const d = root.ddc[modelData];
                if (running || !d || !(modelData in root.ddcPending))
                    return;
                telling = root.ddcPending[modelData];
                command = ["ddcutil", "--bus", String(d.bus), "--noverify", "setvcp", "10", String(telling)];
                delete root.ddcPending[modelData];
                running = true;
            }

            onExited: code => {
                const d = root.ddc[modelData];
                if (code === 0 && d)
                    d.stands = telling;
                if (code !== 0)
                    Logger.warn("displays", `${modelData} did not take its brightness (ddcutil: ${code})`);
                // refused, and nothing newer to say: what it really stands
                // at
                if (code !== 0 && !(modelData in root.ddcPending)) {
                    root.ddcDue = ddcProbe.running;
                    Qt.callLater(root.probeDdc);
                }
                Qt.callLater(writer.next);
            }
        }
    }

    function ddcBusy(name: string): bool {
        return name in ddcPending || ddcWriters.instances.some(w => w.modelData === name && w.running);
    }

    Process {
        id: ddcProbe

        onRunningChanged: if (!running && root.ddcDue) {
            root.ddcDue = false;
            Qt.callLater(root.probeDdc);
        }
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
                const silent = [];
                for (const l of lines) {
                    const [name, bus, reply] = l.split("\t");
                    // "VCP 10 C 50 100": continuous, now, most
                    const w = (reply || "").trim().split(/\s+/);
                    const had = root.ddc[name];
                    if (w[0] === "VCP" && w[2] === "C")
                        found[name] = {
                            bus: Number(bus),
                            // (one changed meanwhile: what it was asked for)
                            value: had && root.ddcTold.includes(name) ? had.value : Number(w[3]),
                            stands: had && root.ddcTold.includes(name) ? had.stands ?? Number(w[3]) : Number(w[3]),
                            max: Number(w[4]) || 100
                        };
                    else if (had) {
                        // still plugged in, and only not answering now
                        silent.push(name);
                        found[name] = Object.assign({}, had, {
                            bus: Number(bus),
                            // (a level it refused is not where it stands)
                            value: root.ddcTold.includes(name) ? had.value : had.stands ?? had.value
                        });
                    }
                }
                root.ddc = found;
                for (const n of Object.keys(root.ddcPending))
                    if (!found[n])
                        delete root.ddcPending[n];
                const names = Object.keys(found).sort();
                if (names.join("\n") !== root.ddcNames.join("\n"))
                    root.ddcNames = names;
                if (root.ddcState === "ok" && root.ddcTries < 3 && root.monitors.some(m => !m.disabled && !root.isInternal(m.name) && (!found[m.name] || silent.includes(m.name))))
                    ddcAgain.restart();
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
                    store.save(s);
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
            if (root.ddcState !== "")
                root.probeDdc();
        }
    }

    // (the shell's own: read at the start only, so an edit of the file
    // doesn't lay the screens out again under you)
    StateFile {
        id: store

        name: "displays.json"
        tag: "displays"
        follow: false
        indent: 2
        newline: true
        delay: 300
        onTaken: value => {
            if (value && typeof value === "object")
                root.saved = value;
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
