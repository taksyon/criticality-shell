// services/Processes.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// EVERY PROCESS, for the processes window (modules/processes): what the fuel
// channels (services/Channels.qml) show the top eight of, in full. Read from
// /proc by the plugin's ProcessMonitor only while a pane is on screen
// (`viewers`), every `interval` ms. CPU is worked out from the ticks between two reads (100% a whole
// core, as top counts it); memory is the resident set.
//
// The one picked keeps a history (its CPU and memory, a sample a read) for
// as long as it stays picked. Any signal can be sent to the user's own
// processes with kill(1); not to anyone else's, and not to the shell.
//   crit-shell ipc call processes toggle | open | close
Singleton {
    id: root

    property bool windowOpen: false
    // panes that exist (the list is kept while any does) and panes on
    // screen (it is read only while one is)
    property int listeners: 0
    property int viewers: 0
    readonly property bool sampling: monitor.running
    property int interval: Config.plant.interval

    // every process: {pid, ppid, name, state, cpu, mem, uid, own}
    property var list: []
    readonly property int total: list.length
    property var byPid: ({})

    // the picked one and its history (newest last)
    property int picked: -1
    readonly property var pickedProc: byPid[picked] ?? null
    property var cpuHistory: []
    property var memHistory: []
    readonly property int historyLength: 90
    // its command line, read once when it is picked
    property string pickedCommand: ""

    property int shellPid: -1

    readonly property var signalNames: ["TERM", "INT", "HUP", "STOP", "CONT", "USR1", "USR2", "KILL"]

    onListenersChanged: if (listeners <= 0) {
        list = [];
        byPid = {};
        pick(-1);
    }

    function pick(pid: int): void {
        if (pid === picked)
            return;
        picked = pid;
        cpuHistory = [];
        memHistory = [];
        pickedCommand = "";
        if (pid > 0) {
            const p = byPid[pid];
            if (p) {
                cpuHistory = [p.cpu];
                memHistory = [p.mem];
            }
            readCmdline(pid);
        }
    }

    // one read at a time: a pick made while one runs waits for it to end
    property int cmdlinePending: -1
    function readCmdline(pid: int): void {
        if (cmdline.running) {
            cmdlinePending = pid;
            return;
        }
        cmdlinePending = -1;
        cmdline.forPid = pid;
        cmdline.command = ["sh", "-c", "tr '\\0' ' ' < /proc/$1/cmdline", "sh", String(pid)];
        cmdline.running = true;
    }

    function canSignal(p: var): bool {
        return !!p && p.own && p.pid !== shellPid;
    }

    function send(pid: int, sig: string): void {
        const p = byPid[pid];
        if (!canSignal(p) || signalNames.indexOf(sig) < 0)
            return;
        if (killer.running) {
            Toasts.show("Signal busy", "The last signal is still on its way", "hourglass_top", "warn", -1, "app:processes");
            return;
        }
        killer.target = p;
        killer.sig = sig;
        killer.command = ["kill", "-s", sig, String(pid)];
        killer.running = true;
    }

    function bytes(b: real): string {
        const gib = 1024 * 1024 * 1024;
        return b >= gib ? (b / gib).toFixed(b >= 10 * gib ? 0 : 1) + "G" : b >= 1024 * 1024 ? Math.round(b / (1024 * 1024)) + "M" : Math.round(b / 1024) + "K";
    }

    // a sample from the monitor: its cpu is in cores, shown here in per cent
    function take(rows: var): void {
        const out = [];
        const map = {};
        for (const r of rows) {
            const p = {
                pid: r.pid,
                ppid: r.ppid,
                name: r.name,
                state: r.state,
                cpu: r.cpu * 100,
                mem: r.mem,
                uid: r.uid,
                own: r.own
            };
            out.push(p);
            map[p.pid] = p;
        }
        byPid = map;
        list = out;

        if (picked > 0) {
            const p = map[picked];
            if (p) {
                cpuHistory = cpuHistory.concat([p.cpu]).slice(-historyLength);
                memHistory = memHistory.concat([p.mem]).slice(-historyLength);
            }
        }
    }

    // read in C++ (plugin ProcessMonitor), only while a pane is on screen
    ProcessMonitor {
        id: monitor

        everything: true
        running: root.listeners > 0 && root.viewers > 0
        interval: Math.max(1000, root.interval)
        onUpdated: if (root.listeners > 0)
            root.take(channels)
    }

    // the shell's own pid, the one process not to signal: read once
    Process {
        running: root.listeners > 0 && root.shellPid < 0
        command: ["sh", "-c", "echo $PPID"]
        stdout: StdioCollector {
            onStreamFinished: root.shellPid = parseInt(text) || -1
        }
    }

    Process {
        id: cmdline

        property int forPid: -1

        onRunningChanged: if (!running && root.cmdlinePending > 0) {
            const p = root.cmdlinePending;
            root.cmdlinePending = -1;
            if (p === root.picked)
                Qt.callLater(() => root.readCmdline(p));
        }
        stdout: StdioCollector {
            onStreamFinished: if (cmdline.forPid === root.picked)
                root.pickedCommand = text.trim()
        }
    }

    Process {
        id: killer

        property var target
        property string sig

        stderr: StdioCollector {
            id: killErr
        }
        onExited: code => {
            const p = target;
            if (code !== 0) {
                Toasts.show("Signal refused", `${p.name} (${p.pid}) wouldn't take SIG${sig}: ${killErr.text.trim() || "gone"}`, "block", "warn", -1, "app:processes");
                return;
            }
            const hard = sig === "KILL";
            Sounds.over(hard ? "rod-scram" : "rod-in");
            Logger.info("processes", `SIG${sig} to ${p.name} (${p.pid})`);
            Toasts.show(hard ? "Process scrammed" : "Signal sent", `${p.name} (${p.pid}) · SIG${sig}`, "bolt", hard ? "warn" : "ok", -1, "app:processes");
        }
    }

    IpcHandler {
        target: "processes"

        // the processes window: search, sort by CPU, memory, name or PID, tree
        // by parent, signals to your own processes (KILL is held); also the
        // FUEL CHANNELS panel's key
        function toggle(): void {
            ShellApps.find("processes").toggle();
        }
        function open(): void {
            ShellApps.find("processes").open();
        }
        function close(): void {
            root.windowOpen = false;
        }
    }
}
