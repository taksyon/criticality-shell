// services/Safety.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// The safety record: days since the last unplanned shutdown, for the sign
// on the plant power panel.
//
// An unplanned shutdown is the machine going down with the shell still up:
// the power went, it froze, the battery ran flat. The log knows (the
// session before never wrote its stop, and the machine has booted since:
// Logger.previousEnd), so this needs logging on; with it off, the count
// only ever runs up. A shell that crashed or was killed doesn't count.
//
// Kept in $XDG_STATE_HOME/criticality/safety.json: when the count began,
// the last trip, how many there have been and the longest run between two.
Singleton {
    id: root

    readonly property real day: 86400000

    // ms since the epoch; 0 for none
    property real since: 0
    property real lastTrip: 0
    // the log line that told of the last trip, so a reload doesn't count it twice
    property string lastKey: ""
    property int trips: 0
    // the longest run so far, in days
    property int best: 0
    // this session came up after one: true for a minute, or until the
    // annunciator's window is acknowledged
    property bool tripped: false

    property bool loaded: false
    property bool settled: false

    readonly property real origin: lastTrip > 0 ? lastTrip : since
    readonly property int days: origin > 0 ? Math.max(0, Math.floor((Time.now.getTime() - origin) / day)) : 0
    readonly property int record: Math.max(best, days)

    function settle(): void {
        if (settled || !loaded || !Logger.started)
            return;
        settled = true;
        const now = Date.now();
        let changed = false;
        if (since <= 0) {
            since = now;
            changed = true;
        }
        if (Logger.previousEnd === "machine" && Logger.previousLast && Logger.previousLast !== lastKey) {
            const parsed = new Date(Logger.previousLast.replace(" ", "T")).getTime();
            const when = isNaN(parsed) ? now : Math.min(now, parsed);
            best = Math.max(best, Math.floor(Math.max(0, when - origin) / day));
            lastTrip = when;
            lastKey = Logger.previousLast;
            trips += 1;
            tripped = true;
            clear.start();
            changed = true;
            Logger.info("safety", `unplanned shutdown at ${Logger.previousLast}: the count starts again (${trips} so far, longest run ${best} d)`);
        }
        // (not from inside the file's own load handler)
        if (changed)
            Qt.callLater(() => store.setText(JSON.stringify({
                    since: root.since,
                    lastTrip: root.lastTrip,
                    lastKey: root.lastKey,
                    trips: root.trips,
                    best: root.best
                })));
    }

    Timer {
        id: clear

        interval: 60000
        onTriggered: root.tripped = false
    }

    Connections {
        target: Logger

        function onStartedChanged(): void {
            root.settle();
        }
    }

    FileView {
        id: store

        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/safety.json"
        printErrors: false
        onLoaded: {
            try {
                const s = JSON.parse(text());
                root.since = Number(s.since) || 0;
                root.lastTrip = Number(s.lastTrip) || 0;
                root.lastKey = String(s.lastKey ?? "");
                root.trips = Number(s.trips) || 0;
                root.best = Number(s.best) || 0;
            } catch (err) {}
            root.loaded = true;
            root.settle();
        }
        onLoadFailed: {
            root.loaded = true;
            root.settle();
        }
    }
}
