// services/Units.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The systemd units, for the units window (modules/units): every unit the
// system's manager and the user's own know of, the one picked, its status
// and the tail of its journal, followed while the window is open.
//
// Restart, stop, start and reset-failed go through systemctl: a user unit
// straight to the user's manager, a system unit to the system's, which
// asks polkit (the shell's own agent puts up the prompt). Never sudo.
//   crit-shell ipc call units toggle | open | close | show <unit>
Singleton {
    id: root

    property bool windowOpen: false

    // { name, user, load, active, sub, description }, failed first, then by name
    property var units: []
    // the unit picked: its name and whose manager it is under
    property string picked: ""
    property bool pickedUser: false
    readonly property var pickedUnit: units.find(u => u.name === picked && u.user === pickedUser) ?? null

    // `systemctl status`, as text
    property string status: ""
    // the journal's last lines, oldest first
    property var journal: []
    readonly property int journalKeep: 400

    // an action under way: "restart", "stop", ... ("" for none)
    property string busy: ""

    readonly property int failedCount: units.filter(u => u.active === "failed").length

    function refresh(): void {
        sysList.got = null;
        userList.got = null;
        sysList.running = true;
        userList.running = true;
    }

    // open the window on a unit; a name with no manager given is looked
    // for among the system's units first
    function show(name: string, user: var): void {
        let n = String(name).trim();
        if (n !== "" && !n.includes("."))
            n += ".service";
        // (through its keeper: open elsewhere, it comes to you)
        Windows.summon("units", false);
        if (n === "")
            return;
        if (user === undefined || user === null) {
            const u = units.find(x => x.name === n);
            user = u ? u.user : false;
        }
        pick(n, !!user);
    }

    function pick(name: string, user: bool): void {
        if (picked === name && pickedUser === user)
            return;
        picked = name;
        pickedUser = user;
        status = "";
        restartFollow();
        readStatus();
    }

    onWindowOpenChanged: restartFollow()

    // journalctl -f keeps its first command while running: stop it, then
    // start it again on the picked unit with an empty journal
    function restartFollow(): void {
        follow.running = false;
        journal = [];
        if (windowOpen && picked !== "")
            Qt.callLater(() => {
                if (root.windowOpen && root.picked !== "" && !follow.running) {
                    follow.command = ["setpriv", "--pdeathsig", "TERM", "journalctl", "--no-pager", "-q", "-o", "short-iso", "-n", "200", "-f", root.pickedUser ? "--user-unit" : "-u", root.picked];
                    root.journal = [];
                    follow.running = true;
                }
            });
    }

    function readStatus(): void {
        if (picked === "")
            return;
        statusProc.running = false;
        statusProc.command = ["systemctl"].concat(pickedUser ? ["--user"] : []).concat(["status", "--no-pager", "-n", "0", "--", picked]);
        statusProc.running = true;
    }

    // restart | stop | start | reset-failed, on the picked unit
    function act(verb: string): void {
        if (picked === "" || busy !== "")
            return;
        busy = verb;
        actProc.unit = picked;
        actProc.user = pickedUser;
        actProc.verb = verb;
        actProc.command = ["systemctl"].concat(pickedUser ? ["--user"] : []).concat([verb, "--", picked]);
        actProc.running = true;
    }

    // "UNIT LOAD ACTIVE SUB DESCRIPTION" lines (the plain list leaves out
    // the ● marker on failed ones; strip it anyway)
    function parse(text: string, user: bool): var {
        const out = [];
        for (const line of text.split("\n")) {
            const f = line.replace(/^[●*\s]+/, "").split(/\s+/);
            if (f.length < 4 || f[0] === "")
                continue;
            out.push({
                name: f[0],
                user: user,
                load: f[1],
                active: f[2],
                sub: f[3],
                description: f.slice(4).join(" ")
            });
        }
        return out;
    }

    function merge(): void {
        if (sysList.got === null || userList.got === null)
            return;
        // both read as they were last time: nothing to sort, and no new
        // list for the window to lay out again
        if (!sysList.fresh && !userList.fresh)
            return;
        const rank = u => u.active === "failed" ? 0 : u.active === "activating" || u.active === "deactivating" || u.active === "reloading" ? 1 : u.active === "active" ? 2 : 3;
        units = sysList.got.concat(userList.got).sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name) || (a.user ? 1 : 0) - (b.user ? 1 : 0));
    }

    component Lister: Process {
        id: lister

        property bool user: false
        property var got: null
        // whether `got` differs from the read before; the text it was made
        // from, to tell
        property bool fresh: true
        property var kept: null
        property string lastText: ""

        command: ["systemctl"].concat(user ? ["--user"] : []).concat(["list-units", "--all", "--no-legend", "--plain", "--no-pager", "--full"])
        stdout: StdioCollector {
            onStreamFinished: {
                lister.fresh = text !== lister.lastText || lister.kept === null;
                if (lister.fresh) {
                    lister.lastText = text;
                    lister.kept = root.parse(text, lister.user);
                }
                lister.got = lister.kept;
                root.merge();
            }
        }
        onExited: code => {
            if (got === null) {
                fresh = true;
                kept = null;
                lastText = "";
                got = [];
                root.merge();
            }
        }
    }

    Lister {
        id: sysList
    }
    Lister {
        id: userList

        user: true
    }

    Process {
        id: statusProc

        stdout: StdioCollector {
            onStreamFinished: root.status = text.replace(/\s+$/, "")
        }
    }

    Process {
        id: actProc

        property string unit
        property bool user
        property string verb

        stderr: StdioCollector {
            id: actErr
        }
        onExited: code => {
            const v = verb;
            root.busy = "";
            if (code !== 0) {
                const why = actErr.text.trim().split("\n").pop() || ("systemctl " + v + " failed with " + code);
                // (the toast makes its own sound)
                Toasts.show("Unit not " + (v === "reset-failed" ? "reset" : v === "stop" ? "stopped" : v + "ed"), unit + " · " + why, "error", "error", -1, "app:units");
            } else {
                Sounds.play("ack");
            }
            root.refresh();
            if (root.picked === unit && root.pickedUser === user)
                root.readStatus();
        }
    }

    // the picked unit's journal: the last 200 lines, then followed while
    // the window is open (the reader dies with the shell)
    Process {
        id: follow

        stdout: SplitParser {
            onRead: line => {
                const j = root.journal.length >= root.journalKeep ? root.journal.slice(1) : root.journal.slice();
                j.push(line);
                root.journal = j;
            }
        }
    }

    // status changes while the window is open: read the list and the
    // picked unit's status again now and then
    readonly property alias poll: again
    Timer {
        id: again

        running: root.windowOpen && Idle.watched
        repeat: true
        interval: 3000
        triggeredOnStart: true
        onTriggered: {
            root.refresh();
            root.readStatus();
        }
    }

    IpcHandler {
        target: "units"

        // the units window: systemd units, system and user, failed first;
        // status, journal, restart, stop, start, reset-failed
        function toggle(): void {
            if (root.windowOpen)
                Windows.summon("units", true);
            else
                root.show("", null);
        }
        function open(): void {
            root.show("", null);
        }
        function close(): void {
            root.windowOpen = false;
        }
        // open it on a unit ("nginx" means nginx.service; "user:foo.service"
        // for a user unit, "system:..." for the system's)
        function unit(unit: string): void {
            // (not "show": that is quickshell ipc's own word, and the call
            // never reaches the shell)
            const u = String(unit);
            if (u.startsWith("user:"))
                root.show(u.slice(5), true);
            else if (u.startsWith("system:"))
                root.show(u.slice(7), false);
            else
                root.show(u, null);
        }
    }
}
