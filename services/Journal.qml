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
// a view of it is seen: the window, open and not hidden or on a workspace
// out of sight, or the box on the shift log's LOG tab (modules/shiftlog/
// DayFeed). Out of sight it is stopped, and seen again it goes on from the
// last line read (its cursor), so nothing is missed and nothing comes
// twice. Shut, a view's lines are let go. journalctl shows the user's own
// journal and, for a user in the systemd-journal, adm or wheel group, the
// system's too.
// The two views share the one follow, each with a buffer, a filter and a
// hold of its own (`lines`, `tail`). Every line read goes to each view that
// is open, seen or not, and a view that opens takes what the other holds:
// so the two are always at the same cursor, and either can go on alone.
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
    readonly property bool inView: open && windowShown && onView(windowToplevel)
    // Seen as the assistant's window is (services/Assistant.qml): on a
    // workspace that shows, or pinned, and not under another's
    // fullscreen; taken as seen where Hyprland can't say.
    function onView(t: HyprlandToplevel): bool {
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
    // the shift log's box: up, and seen (both said by it)
    property bool tailOpen: false
    property bool tailSeen: false
    // somebody sees the journal
    readonly property bool wanted: inView || (tailOpen && tailSeen)
    readonly property bool following: follow.running
    // how many times the follow was started (the rig counts them)
    property int starts: 0
    // why it stopped by itself ("": it did not)
    property string error: ""

    readonly property JournalModel lines: JournalModel {
        capacity: root.keep
    }

    // (as many as a first start reads: the window opening beside it takes
    // these for its own start)
    readonly property JournalModel tail: JournalModel {
        capacity: root.backlog
    }

    onWantedChanged: {
        if (wanted)
            start();
        else
            stop();
    }
    onOpenChanged: {
        if (open) {
            if (tailOpen)
                lines.takeFrom(tail);
            // (it may have stopped by itself under the other view)
            start();
            return;
        }
        lines.clear();
        lines.paused = false;
        rest();
    }
    onTailOpenChanged: {
        if (tailOpen) {
            if (open)
                tail.takeFrom(lines);
            start();
            return;
        }
        tail.clear();
        rest();
    }
    // (with no view left, why it stopped is nobody's to read)
    function rest(): void {
        if (!open && !tailOpen)
            error = "";
    }

    // stopped by us, and not gone yet: what it still says is left for the
    // next follow, which starts once it is gone
    property bool stopping: false

    function stop(): void {
        if (!follow.running)
            return;
        stopping = true;
        follow.running = false;
    }
    function start(): void {
        if (follow.running || !wanted)
            return;
        // journalctl keeps the command it started with: set it first
        const cursor = (open ? lines.cursor : "") || (tailOpen ? tail.cursor : "");
        const from = cursor ? ["--after-cursor=" + cursor] : ["--lines=" + backlog];
        follow.command = ["setpriv", "--pdeathsig", "TERM", "journalctl", "--follow", "--output=json", "--no-pager", "--quiet"].concat(from);
        error = "";
        starts++;
        follow.running = true;
    }

    Process {
        id: follow

        stdout: SplitParser {
            onRead: line => {
                if (root.stopping)
                    return;
                if (root.open)
                    root.lines.feed(line);
                if (root.tailOpen)
                    root.tail.feed(line);
            }
        }
        onExited: code => {
            const asked = root.stopping;
            root.stopping = false;
            if (!root.wanted)
                return;
            if (asked)
                Qt.callLater(root.start);
            else if (code !== 0)
                root.error = code === 127 ? "JOURNALCTL IS NOT INSTALLED" : "JOURNALCTL STOPPED (" + code + ")";
        }
    }
}
