// services/ChargeLimit.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Criticality

// The battery's charge limit, and its long charge history.
//
// The limit is whichever the firmware offers:
//   conservation   Lenovo's conservation mode (ideapad_acpi): on, the
//                  battery stops charging short of full (around 60-80%,
//                  as the model has it)
//   threshold      charge_control_end_threshold on the battery (ThinkPads,
//                  ASUS, Framework, newer kernels' others): stop at N %
// Both are sysfs files root owns. The NixOS module's
// programs.criticality-shell.chargeLimit makes them writable by a group
// (a udev rule, no helper running as root); without it the panel shows the
// setting and says why it can't change it.
//
// The history is UPower's own (it keeps the charge every few minutes, for
// days): GetHistory on the battery, resampled for a strip chart.
//   crit-shell ipc call charge status | conservation on|off | limit 80
Singleton {
    id: root

    // "", "conservation" or "threshold"
    property string kind: ""
    property string path: ""
    property bool writable: false
    // conservation: on; threshold: the % it stops at
    property bool conserving: false
    property int threshold: 100
    property string error: ""

    readonly property bool available: kind !== ""

    function read(): void {
        if (!reader.running)
            reader.running = true;
    }

    Process {
        id: reader

        command: ["sh", "-c", `
for f in /sys/bus/platform/drivers/ideapad_acpi/*/conservation_mode; do
    [ -r "$f" ] || continue
    printf 'conservation\\t%s\\t%s\\t' "$f" "$(cat "$f")"; [ -w "$f" ] && echo w || echo r
    exit 0
done
for f in /sys/class/power_supply/BAT*/charge_control_end_threshold; do
    [ -r "$f" ] || continue
    printf 'threshold\\t%s\\t%s\\t' "$f" "$(cat "$f")"; [ -w "$f" ] && echo w || echo r
    exit 0
done
`]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split("\t");
                root.kind = f.length >= 4 ? f[0] : "";
                root.path = f[1] ?? "";
                root.writable = f[3] === "w";
                if (root.kind === "conservation")
                    root.conserving = f[2] === "1";
                else if (root.kind === "threshold")
                    root.threshold = parseInt(f[2]) || 100;
            }
        }
    }

    function write(value: string): void {
        if (!path)
            return;
        if (!writable) {
            error = "NOT WRITABLE: SET programs.criticality-shell.chargeLimit.enable";
            return;
        }
        error = "";
        writer.command = ["sh", "-c", "printf '%s' \"$2\" > \"$1\"", "crit-charge", path, value];
        writer.running = true;
    }

    function setConservation(on: bool): void {
        conserving = on;
        write(on ? "1" : "0");
    }
    function setThreshold(pc: int): void {
        threshold = Math.max(20, Math.min(100, pc));
        write(String(threshold));
    }

    Process {
        id: writer

        stderr: StdioCollector {
            id: writeErr
        }
        onExited: code => {
            if (code !== 0) {
                root.error = (writeErr.text.trim().split("\n").pop() || "EXIT " + code).toUpperCase();
                Logger.warn("charge", `writing ${root.path}: ${writeErr.text.trim()}`);
            } else {
                Logger.info("charge", root.kind === "conservation" ? `conservation ${root.conserving ? "on" : "off"}` : `limit ${root.threshold}%`);
            }
            root.read();
        }
    }

    // ---- the history ---------------------------------------------------------

    // the span shown, in hours
    property int span: 24
    // the charge, 0..100, oldest first, `points` of them evenly over `span`
    property var history: []
    readonly property int points: 144
    property bool fetching: false

    readonly property string devicePath: {
        const d = UPower.devices.values.find(x => x.isLaptopBattery);
        return d ? "/org/freedesktop/UPower/devices/battery_" + d.nativePath : "";
    }

    function fetch(): void {
        if (!devicePath || historyProc.running)
            return;
        fetching = true;
        historyProc.command = ["busctl", "--system", "--json=short", "call", "org.freedesktop.UPower", devicePath, "org.freedesktop.UPower.Device", "GetHistory", "suu", "charge", String(span * 3600), "2000"];
        historyProc.running = true;
    }
    onSpanChanged: fetch()

    Process {
        id: historyProc

        stdout: StdioCollector {
            onStreamFinished: {
                root.fetching = false;
                let rows = [];
                try {
                    rows = JSON.parse(text).data[0];
                } catch (e) {
                    return;
                }
                // (time, value, state), newest first; state 0 with value 0
                // is a gap UPower couldn't read
                rows = rows.filter(r => r[2] !== 0 || r[1] > 0).sort((a, b) => a[0] - b[0]);
                const now = Date.now() / 1000;
                const from = now - root.span * 3600;
                const step = root.span * 3600 / (root.points - 1);
                const out = [];
                let j = 0;
                let last = rows.length > 0 ? rows[0][1] : 0;
                for (let i = 0; i < root.points; i++) {
                    const t = from + i * step;
                    while (j < rows.length && rows[j][0] <= t) {
                        last = rows[j][1];
                        j++;
                    }
                    out.push(last);
                }
                // the reading now ends it
                const d = UPower.devices.values.find(x => x.isLaptopBattery);
                if (d)
                    out[out.length - 1] = d.percentage * 100;
                root.history = out;
            }
        }
        onExited: root.fetching = false
    }

    Component.onCompleted: read()

    IpcHandler {
        target: "charge"

        // the charge limit and what sets it
        function status(): string {
            root.read();
            if (!root.available)
                return "no charge limit this battery offers";
            const v = root.kind === "conservation" ? "conservation " + (root.conserving ? "on" : "off") : "limit " + root.threshold + "%";
            return v + (root.writable ? "" : " (read-only: programs.criticality-shell.chargeLimit)");
        }
        // Lenovo's conservation mode: on or off
        function conservation(state: string): string {
            if (root.kind !== "conservation")
                return "no conservation mode here";
            root.setConservation(state === "on" || state === "1" || state === "true");
            return "conservation " + (root.conserving ? "on" : "off");
        }
        // the battery's end threshold (20-100)
        function limit(percent: int): string {
            if (root.kind !== "threshold")
                return "no charge threshold here";
            root.setThreshold(percent);
            return "limit " + root.threshold + "%";
        }
    }
}
