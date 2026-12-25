// services/Journal.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Criticality

// The sequence of events recorder, the live journal (modules/journal):
// `journalctl --follow --output=json` read into a bounded buffer
// (JournalModel, C++), which also filters it. The follow runs only while
// the window is open and seen: shut, hidden, or on a workspace out of
// sight, it is stopped, and seen again it goes on from the last line read
// (its cursor), so nothing is missed and nothing comes twice. Shut, the
// lines are let go. journalctl shows the user's own journal and, for a
// user in the systemd-journal, adm or wheel group, the system's too.
//   crit-shell ipc call journal toggle | open | close
Singleton {
    id: root

    property bool open: false
    // the window is up and not hidden (its backing window shows)
    property bool windowShown: false
    // the window and its pane while it is up (modules/journal)
    property var window: null
    property var pane: null
    // how many lines are held at most
    readonly property int keep: 5000
    // the lines read before the follow, on a first start
    readonly property int backlog: 400

    readonly property string windowTitle: "Sequence of events"
    readonly property HyprlandToplevel windowToplevel: open ? Hypr.shellToplevel(windowTitle) : null
    // Seen as the assistant's window is (services/Assistant.qml): on a
    // workspace that shows, or pinned, and not under another's
    // fullscreen; taken as seen where Hyprland can't say.
    readonly property bool inView: {
        if (!open || !windowShown)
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
    readonly property bool following: follow.running
    // how many times the follow was started (the rig counts them)
    property int starts: 0
    // why it stopped by itself ("": it did not)
    property string error: ""

    readonly property JournalModel lines: JournalModel {
        capacity: root.keep
    }

    onInViewChanged: {
        if (inView)
            start();
        else
            follow.running = false;
    }
    onOpenChanged: if (!open) {
        follow.running = false;
        lines.clear();
        lines.paused = false;
        error = "";
    }

    function start(): void {
        if (follow.running)
            return;
        // journalctl keeps the command it started with: set it first
        const from = lines.cursor ? ["--after-cursor=" + lines.cursor] : ["--lines=" + backlog];
        follow.command = ["setpriv", "--pdeathsig", "TERM", "journalctl", "--follow", "--output=json", "--no-pager", "--quiet"].concat(from);
        error = "";
        starts++;
        follow.running = true;
    }

    Process {
        id: follow

        stdout: SplitParser {
            onRead: line => root.lines.feed(line)
        }
        onExited: code => {
            if (root.inView && code !== 0)
                root.error = code === 127 ? "JOURNALCTL IS NOT INSTALLED" : "JOURNALCTL STOPPED (" + code + ")";
        }
    }
}
