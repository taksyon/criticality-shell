// services/Channels.qml
pragma Singleton

import QtQuick
import Quickshell
import Criticality
import qs.config

// The fuel channels: the processes carrying the load, heaviest first (the
// plugin's ProcessMonitor, what `top` shows). Sampled only while something
// shows them (`listeners`, counted up and down by whatever does).
//
// A channel can have its rod put in: SIGTERM to the process, and SIGKILL if
// it is asked again of one that stayed up. Only the user's own processes.
Singleton {
    id: root

    property int listeners: 0
    // "cpu" or "mem"
    property string sortBy: "cpu"

    readonly property var list: monitor.channels
    readonly property int total: monitor.total
    // the one working hardest, whatever the list is sorted by
    readonly property var hottest: list.reduce((a, c) => !a || c.cpu > a.cpu ? c : a, null)

    // pids already sent SIGTERM
    property var rodded: ({})

    onListenersChanged: if (listeners <= 0)
        rodded = ({})

    // "term", "kill", or "" when the signal didn't go
    function insertRod(channel: var): string {
        if (!channel?.own)
            return "";
        const force = !!rodded[channel.pid];
        if (!monitor.signalProcess(channel.pid, force)) {
            Toasts.show("Rod jammed", `${channel.name} (${channel.pid}) is gone, or wouldn't take the signal`, "block", "warn", -1);
            return "";
        }
        const r = Object.assign({}, rodded);
        r[channel.pid] = true;
        rodded = r;
        Sounds.over(force ? "rod-scram" : "rod-in");
        Logger.info("channels", `${force ? "SIGKILL" : "SIGTERM"} to ${channel.name} (${channel.pid})`);
        Toasts.show(force ? "Channel scrammed" : "Rod inserted", `${channel.name} (${channel.pid}) · ${force ? "SIGKILL" : "SIGTERM"}`, "vertical_align_bottom", force ? "warn" : "ok", -1);
        monitor.refresh();
        return force ? "kill" : "term";
    }

    function bytes(b: real): string {
        const gib = 1024 * 1024 * 1024;
        return b >= gib ? (b / gib).toFixed(b >= 10 * gib ? 0 : 1) + "G" : Math.round(b / (1024 * 1024)) + "M";
    }

    readonly property alias reader: monitor
    ProcessMonitor {
        id: monitor

        running: root.listeners > 0 && Idle.watched
        interval: Config.plant.interval
        limit: Math.max(3, Math.min(16, Config.plant.channels))
        sortBy: root.sortBy
    }
}
