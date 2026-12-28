// services/Sysmon.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Criticality
import qs.config

// THE PARAMETER DISPLAY, the system monitor (modules/sysmon): every figure
// the machine gives of its own work, a tab a kind of hardware. The plugin's
// SystemMonitor reads /proc and /sys on a thread of its own, only while the
// window is open and seen: the tab on show every `sysmon.interval` ms, the
// others every ten seconds for their charts. Shut, all of it is let go.
//
// The core monitor's, the dashboard's and the generator's readers (Plant,
// Telemetry, PowerMeter) read what their own panels show, on the shell's
// thread; this one reads far more, so it has its own. What takes a program
// (nvidia-smi for an NVIDIA card that is awake, crit-gpu-sampler for an
// Intel one's engines) is Telemetry's to run, here as there.
//   crit-shell ipc call sysmon toggle | open [tab] | close
Singleton {
    id: root

    property bool open: false
    // the window is up and not hidden (its backing window shows)
    property bool windowShown: false
    // the window's pane while it is up (modules/sysmon/SysmonPane)
    property var pane: null

    // the tabs, in order; `deeper` are the windows that say more of it
    // (keys in services/ShellApps.qml)
    readonly property var tabs: [
        {
            key: "overview",
            name: "OVERVIEW",
            deeper: ["processes", "hardware"]
        },
        {
            key: "cpu",
            name: "CPU",
            deeper: ["processes"]
        },
        {
            key: "memory",
            name: "MEMORY",
            deeper: ["processes"]
        },
        {
            key: "gpu",
            name: "GPU",
            deeper: ["hardware", "displays"]
        },
        {
            key: "disks",
            name: "DISKS",
            deeper: ["storage", "hardware"]
        },
        {
            key: "network",
            name: "NETWORK",
            deeper: ["netmon", "network"]
        },
        {
            key: "power",
            name: "POWER",
            deeper: ["hardware"]
        },
        {
            key: "sensors",
            name: "SENSORS",
            deeper: ["hardware"]
        }
    ]
    property string tab: "overview"
    property bool paused: false

    // a /proc and a /sys to read in place of the machine's (the rig's)
    property string tree: ""

    readonly property alias monitor: reader
    readonly property bool sampling: reader.ticking

    readonly property string windowTitle: "Parameter display"
    readonly property HyprlandToplevel windowToplevel: open ? Hypr.shellToplevel(windowTitle) : null
    // Seen as the journal's window is (services/Journal.qml): on a
    // workspace that shows, or pinned, and not under another's fullscreen;
    // taken as seen where Hyprland can't say.
    readonly property bool inView: {
        if (!open || !windowShown || Idle.screensOff || ShellState.sessionLocked)
            return false;
        const t = windowToplevel;
        const ws = t?.workspace ?? null;
        if (!t || !ws || t.activated)
            return true;
        if (ws.hasFullscreen && !((t.lastIpcObject?.fullscreen ?? 0) > 0))
            return false;
        if (t.lastIpcObject?.pinned === true)
            return true;
        if (Hypr.isSpecial(ws))
            return Hypr.specialWorkspaceFor(ws.monitor ?? t.monitor)?.name === ws.name;
        return ws.active;
    }

    onOpenChanged: if (!open) {
        paused = false;
        reader.clear();
    }

    function show(where: string): void {
        const w = where.toLowerCase();
        if (w && !go(w))
            Logger.warn("sysmon", "no tab named " + where);
        Windows.summon("sysmon", false);
    }
    // to a tab, by its key; false for one there is not
    function go(key: string): bool {
        if (!tabs.some(t => t.key === key))
            return false;
        tab = key;
        return true;
    }
    function step(by: int): void {
        const i = tabs.findIndex(t => t.key === tab);
        tab = tabs[(i + by + tabs.length) % tabs.length].key;
    }

    // the rates and spans the keys step through (the settings take any)
    readonly property var rates: [250, 500, 1000, 2000, 5000]
    readonly property var spans: [60, 120, 300, 900, 1800]
    function after(list: var, now: real): real {
        return list.find(v => v > now) ?? list[0];
    }
    function nextRate(): void {
        Config.sysmon.interval = after(rates, Config.sysmon.interval);
    }
    function nextSpan(): void {
        Config.sysmon.span = after(spans, Config.sysmon.span);
    }

    SystemMonitor {
        id: reader

        running: root.inView
        paused: root.paused
        tab: root.tab
        interval: Config.sysmon.interval
        span: Config.sysmon.span
        tree: root.tree
        helpers: programs.running ? programs.gpus : []
    }

    Telemetry {
        id: programs

        helpersOnly: true
        tree: root.tree
        running: reader.ticking && (root.tab === "gpu" || root.tab === "overview")
        interval: Math.max(1000, reader.interval)
        // (a card that may sleep is asked every ten seconds all the same)
        nvidiaInterval: 2000
    }

    IpcHandler {
        target: "sysmon"

        // the parameter display: the system monitor, a tab a kind of hardware
        function toggle(): void {
            Windows.summon("sysmon", true);
        }
        // open it on a tab: overview, cpu, memory, gpu, disks, network, power
        // or sensors ("" as it was)
        function open(tab: string): void {
            root.show(tab);
        }
        // shut it: nothing is read any more, and what was is let go
        function close(): void {
            root.open = false;
        }
    }
}
