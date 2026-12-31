// services/Handover.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The shift handover: what the shift before left, said once as you log in
// (modules/handover shows it, on a plate out of the bottom frame). Three
// lines, each leading to its place: the work orders that hang open (the
// shift log), what is left on the checklist (its plate), and the windows
// of the annunciator that tripped since the login before this one.
//
// It comes once a login, not when the shell is restarted inside one
// (services/Login.qml tells the two apart), only if handover.atLogin is on,
// and only if a line has something to say. Over IPC it comes whenever it
// is asked for.
//
// The same plate lists what is new in the shell (services/News.qml: the
// entries of assets/NEWS.md since the build that ran before), and comes
// by itself for that after a rebuild, at whatever start of the shell
// finds entries it has not shown (handover.news). Then it is `quiet`: a
// rebuild restarts the shell under whatever is being typed, so the plate
// leaves the keyboard alone until the pointer comes to it.
//
// When this login began, and the one before it, are kept in
// $XDG_STATE_HOME/criticality/handover.json:
//
//   { "began": 1798600000000, "since": 1798500000000 }
//
//   crit-shell ipc call handover toggle | open | close
//   crit-shell ipc call handover status
//   crit-shell ipc call handover news           what is new, as text
//   crit-shell ipc call handover tryOut <id>    an entry's lines onto the
//                                               checklist ("all": every one)
Singleton {
    id: root

    readonly property bool armed: true

    // when this login began, and when the one before it did (epoch ms; 0:
    // not known, the first login this was kept for)
    property real began: 0
    property real since: 0
    property bool loaded: false
    // the plate is out on some screen (its own word, for the rig and IPC)
    property bool out: false
    // why it came: "login" by itself as you logged in, "news" by itself
    // with what is new after a rebuild, "" asked for
    property string cause: ""
    // it came by itself inside a login, where somebody may be typing: it
    // takes no keys until the pointer is on it
    readonly property bool quiet: cause === "news" && Login.restarted

    // from when the annunciator's trips count: the login before this one,
    // or this one where that is not known
    readonly property real from: since > 0 ? since : began

    // The annunciator's windows that tripped since then, the newest first,
    // each once: [{ key, legend, at, warn, detail }]. Read from its
    // history, so a function and not a property: nothing follows the
    // history while nobody reads this.
    function trips(): var {
        const seen = {}, out = [];
        const all = Alarms.history;
        for (let i = all.length - 1; i >= 0; i--) {
            const h = all[i];
            if (h.at < from)
                break;
            if (h.ev !== "trip" || seen[h.key])
                continue;
            seen[h.key] = true;
            out.push({
                key: h.key,
                legend: h.legend,
                at: h.at,
                warn: h.warn === true,
                detail: h.detail ?? ""
            });
        }
        return out;
    }

    // the work orders that hang open, as the shift log sorts them (the
    // most pressing first)
    function hanging(): var {
        return ShiftLog.sortedOrders().filter(o => o.open);
    }

    function stamp(at: real): string {
        return Qt.formatDateTime(new Date(at), "ddd d MMM hh:mm");
    }

    // The plate's lines, in its order: [{ key, legend, icon, count, says,
    // detail, tone }]. `count` 0 is a line with nothing to say; `tone` is
    // "alarm", "warn" or "" (the colour of its figure).
    function lines(): var {
        const orders = hanging();
        const left = Checklist.items.filter(i => !i.done);
        const tripped = trips();
        const standing = Alarms.standing, unacked = Alarms.unacked;
        const urgent = orders.filter(o => o.priority === "urgent").length;
        return [
            {
                key: "orders",
                legend: "Work orders",
                icon: "menu_book",
                count: orders.length,
                says: orders.length === 0 ? "None open" : orders.length + " open" + (urgent > 0 ? ", " + urgent + " urgent" : ""),
                detail: orders.slice(0, 3).map(o => o.title).join(" · ") + (orders.length > 3 ? " · and " + (orders.length - 3) + " more" : ""),
                tone: urgent > 0 ? "warn" : ""
            },
            {
                key: "checklist",
                legend: "Checklist",
                icon: "checklist",
                count: left.length,
                says: Checklist.total === 0 ? "Nothing on it" : left.length === 0 ? "All done" : left.length + " left of " + Checklist.total,
                detail: left.slice(0, 3).map(i => i.text).join(" · ") + (left.length > 3 ? " · and " + (left.length - 3) + " more" : ""),
                tone: ""
            },
            {
                key: "alarms",
                legend: "Annunciator",
                icon: "warning",
                // (a window still lit from longer ago has something to
                // say too)
                count: tripped.length > 0 ? tripped.length : unacked + standing,
                says: (tripped.length === 0 ? "No alarm" : tripped.length === 1 ? "1 alarm" : tripped.length + " alarms") + " since " + stamp(from) + (unacked > 0 ? ", " + unacked + " not acknowledged" : standing > 0 ? ", " + standing + " standing" : ""),
                detail: tripped.slice(0, 4).map(t => t.legend).join(" · ") + (tripped.length > 4 ? " · and " + (tripped.length - 4) + " more" : ""),
                tone: tripped.some(t => !t.warn) || Alarms.severe ? "alarm" : tripped.length + unacked + standing > 0 ? "warn" : ""
            }
        ];
    }

    // a line has something to say
    function anything(): bool {
        return lines().some(l => l.count > 0);
    }

    // where a line leads: the shift log's work orders, the checklist's
    // plate, the annunciator's board on the bar
    function lead(key: string): bool {
        switch (key) {
        case "orders":
            ShiftLog.show("", "orders");
            return true;
        case "checklist":
            ShellState.checklistRequested(false);
            return true;
        case "alarms":
            ShellState.showRequested("alarms");
            return true;
        }
        return false;
    }

    function show(toggle: bool): void {
        cause = "";
        ShellState.handoverRequested(toggle);
    }

    // By itself, once the frame is up and the lists are read (the
    // annunciator's first round is still on its way: the line follows it
    // while the plate is out): at a new login with something to hand
    // over, and at any start that finds news not yet shown.
    Timer {
        id: greeter

        property int tries: 0

        interval: 1500
        repeat: true
        onTriggered: {
            tries++;
            if (!(ShiftLog.loaded && Checklist.loaded && Alarms.ready && News.loaded) && tries < 8)
                return;
            stop();
            const login = !Login.restarted && Config.handover.atLogin && root.anything();
            const news = Config.handover.news && News.pending;
            if (!login && !news)
                return;
            root.cause = login ? "login" : "news";
            ShellState.handoverRequested(false);
        }
    }

    // (the shell's own: read at the start only)
    StateFile {
        id: store

        name: "handover.json"
        tag: "handover"
        follow: false
        onTaken: (value, outside) => {
            const kept = value && typeof value === "object" ? value : {};
            if (outside || Login.restarted) {
                // the same login: as it was (a shell from before this was
                // kept has no word on when the login began)
                root.began = Number(kept.began) || Date.now();
                root.since = Number(kept.since) || 0;
            } else {
                root.since = Number(kept.began) || 0;
                root.began = Date.now();
            }
            if (!root.loaded) {
                root.loaded = true;
                if (Number(kept.began) !== root.began || Number(kept.since || 0) !== root.since)
                    store.save({
                        began: root.began,
                        since: root.since
                    });
                greeter.start();
            }
        }
    }

    IpcHandler {
        target: "handover"

        // Put the shift handover's plate out, or away.
        function toggle(): void {
            root.show(true);
        }
        // Put the shift handover's plate out: open work orders, what is left on the checklist, the alarms since the login before.
        function open(): void {
            root.show(false);
        }
        function close(): void {
            ShellState.handoverCloseRequested();
        }
        // What the shift handover says, a line each: the work orders open, the checklist, the alarms since the login before.
        function status(): string {
            return root.lines().map(l => l.legend + ": " + l.says + (l.detail !== "" ? " (" + l.detail + ")" : "")).join("\n");
        }
        // What is new in the shell since the build that ran before (the entries of NEWS.md not shown yet), a paragraph each: date, id, heading, what it is about, what to try. With nothing new it says so and gives the last five.
        function news(): string {
            if (News.trouble !== "")
                return News.trouble;
            if (News.fresh.length > 0)
                return (News.pending ? "new since the build before:\n" : "new since the build before (shown already):\n") + News.told(News.fresh);
            return "nothing new since " + News.seen + "; the latest:\n" + News.told(News.listed());
        }
        // Put an entry's lines on the checklist as things to try, under its heading: by its id, or "all" for every entry the plate lists.
        function tryOut(id: string): string {
            if (id !== "all" && !News.entry(id))
                return "no entry " + id;
            const n = id === "all" ? News.tryAll() : News.tryOut(id);
            return n === 0 ? (Checklist.refusal !== "" ? Checklist.refusal : "on the checklist already") : n + (n === 1 ? " line" : " lines") + " on the checklist";
        }
    }
}
