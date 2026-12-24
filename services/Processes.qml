// services/Processes.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// EVERY PROCESS, for the processes window (modules/processes): what the fuel
// channels (services/Channels.qml) show the top eight of, in full. Read from
// /proc only while something shows it (`listeners`), every `interval` ms:
// one `cat` of every /proc/<pid>/stat and one `stat` for the owners, parsed
// here. CPU is worked out from the ticks between two reads (100% a whole
// core, as top counts it); memory is the resident set.
//
// The one picked keeps a history (its CPU and memory, a sample a read) for
// as long as it stays picked. Any signal can be sent to the user's own
// processes with kill(1); not to anyone else's, and not to the shell.
//   crit-shell ipc call processes toggle | open | close
Singleton {
    id: root

    property bool windowOpen: false
    property int listeners: 0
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

    // from the reader's first line
    property int myUid: -1
    property int shellPid: -1
    property int clockTicks: 100
    property int pageSize: 4096

    // pid -> {ticks, start} from the read before, and when it was
    property var last: ({})
    property real lastAt: 0

    readonly property var signalNames: ["TERM", "INT", "HUP", "STOP", "CONT", "USR1", "USR2", "KILL"]

    onListenersChanged: if (listeners <= 0) {
        list = [];
        byPid = {};
        last = {};
        lastAt = 0;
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

    function parse(text: string): void {
        const now = Date.now();
        const parts = text.split("\n--owners--\n");
        const lines = parts[0].split("\n");
        const head = lines.shift().split(" ");
        shellPid = parseInt(head[0]);
        myUid = parseInt(head[1]);
        clockTicks = parseInt(head[2]) || 100;
        pageSize = parseInt(head[3]) || 4096;

        const owners = {};
        for (const l of (parts[1] ?? "").split("\n")) {
            const sp = l.indexOf(" ");
            if (sp > 0)
                owners[l.slice(6, sp)] = parseInt(l.slice(sp + 1));
        }

        const dt = lastAt > 0 ? (now - lastAt) / 1000 : 0;
        const seen = {};
        const out = [];
        const map = {};
        for (const l of lines) {
            // "pid (comm) state ppid ...": the comm may hold spaces and
            // brackets, so the fields are counted from its last ')'
            const close = l.lastIndexOf(")");
            if (close < 0)
                continue;
            const open = l.indexOf(" (");
            const pid = parseInt(l.slice(0, open));
            const f = l.slice(close + 2).split(" ");
            if (!(pid > 0) || f.length < 22)
                continue;
            const ticks = Number(f[11]) + Number(f[12]);
            const start = f[19];
            seen[pid] = {
                ticks: ticks,
                start: start
            };
            const before = last[pid];
            const cpu = dt > 0 && before && before.start === start ? Math.max(0, (ticks - before.ticks) / clockTicks / dt * 100) : 0;
            const uid = owners[pid] ?? -1;
            const p = {
                pid: pid,
                ppid: parseInt(f[1]),
                name: l.slice(open + 2, close),
                state: f[0],
                cpu: cpu,
                mem: Number(f[21]) * pageSize,
                uid: uid,
                own: uid === myUid && pid !== shellPid
            };
            out.push(p);
            map[pid] = p;
        }
        last = seen;
        lastAt = now;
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

    Timer {
        running: root.listeners > 0
        interval: Math.max(1000, root.interval)
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!reader.running)
            reader.running = true
    }

    // $PPID is the shell itself: the one process not to signal
    Process {
        id: reader

        command: ["sh", "-c", "echo \"$PPID $(id -u) $(getconf CLK_TCK) $(getconf PAGESIZE)\"; cat /proc/[0-9]*/stat 2>/dev/null; echo --owners--; stat -c '%n %u' /proc/[0-9]* 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: if (root.listeners > 0)
                root.parse(text)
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
