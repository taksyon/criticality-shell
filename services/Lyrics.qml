// services/Lyrics.qml
pragma Singleton

import QtQuick
import Criticality
import Quickshell
import Quickshell.Io
import qs.config

// The lyrics of the track on the tape deck, as its source gives them: a
// sheet of lines (LyricSheet reads them), and which line is being sung. Three
// ways in. Pushed over IPC, which holds until the track changes. The player's
// own, the MPRIS metadata field `xesam:asText`: plain text or LRC, read at
// each change of the metadata, since a player may send it a moment after the
// track. And for applesauce, its own address (`/api/v1/lyrics` on
// dashboard.media.applesaucePort), asked once a track, which has the times of
// each word. Of the last two the richer is shown (word times over line times
// over none), and with nothing between them the one already up stays, so a
// second answer with the same lines changes nothing on the glass.
//
// All of it waits for the deck to be in view (Players.watched) and for
// dashboard.media.lyrics: nothing is read, asked or timed otherwise. The
// line is not polled for: a timer is set for the moment the next line (or
// word) begins, and set again when the position is read anew (the deck's
// own tick, a seek), on a pause and on a change of rate.
//   crit-shell ipc call lyrics set <text> | clear | status
Singleton {
    id: root

    readonly property bool wanted: Config.dashboard.media.lyrics
    // the deck is up and lyrics are on: the only time anything here works
    readonly property bool running: wanted && Players.watched
    readonly property var player: Players.active
    readonly property bool isApplesauce: /applesauce/i.test(String(player?.dbusName ?? ""))

    // The track, by what stays the same when it is played again: its
    // address where the player gives one, its title, artist and album.
    readonly property string track: {
        const p = player;
        if (!p)
            return "";
        const url = p.metadata["xesam:url"];
        return [typeof url === "string" ? url : "", p.trackTitle, p.trackArtist, p.trackAlbum].join("\u001f");
    }

    // { track, sheet, n } each: what was pushed, what the player carries
    // (with the `text` it was read from), what applesauce answered (`sheet`
    // null: it had none, and is not asked again for this track). `n` is a
    // number of its own for each sheet read: the one that is up is known by
    // it (`shown`), not by the object, which is not the same one at every
    // reading of a property.
    property var pushed: null
    property var carried: null
    property var fetched: null

    readonly property var blank: ({
            synced: "none",
            lines: []
        })
    // what the deck shows, and where it came from: "ipc", "player",
    // "applesauce" or ""
    property var sheet: blank
    property string source: ""
    property int shown: 0
    property int read: 0
    readonly property var lines: sheet.lines
    // "word", "line" or "none"
    readonly property string synced: sheet.synced
    // the track that is being asked after, "" when none is
    property string asking: ""
    // "ready" (there are lines), "loading" (an answer is awaited) or "none"
    readonly property string state: lines.length > 0 ? "ready" : asking !== "" ? "loading" : "none"
    // the lines have times and the source a clock to go by: the deck
    // follows the singing. Otherwise the text is only there to be read.
    readonly property bool following: running && synced !== "none" && lines.length > 0 && Players.timecode
    // the line being sung (-1 before the first, and when not following),
    // and how many of its words have begun (only with word times)
    property int current: -1
    property int sung: 0

    function rank(s: var): int {
        return !s || s.lines.length === 0 ? 0 : s.synced === "word" ? 3 : s.synced === "line" ? 2 : 1;
    }

    // Which sheet is up. A pushed one before all; else the one already up
    // unless the other is richer.
    function choose(): void {
        const t = track;
        const mine = c => c && c.track === t && rank(c.sheet) > 0 ? c : null;
        let pick = mine(pushed), from = "ipc";
        if (!pick) {
            const a = mine(carried), b = mine(fetched);
            const keepB = source === "applesauce" ? rank(b?.sheet) >= rank(a?.sheet) : rank(b?.sheet) > rank(a?.sheet);
            pick = keepB ? b : a;
            from = keepB ? "applesauce" : "player";
        }
        source = pick ? from : "";
        const n = pick?.n ?? 0;
        if (shown !== n) {
            shown = n;
            sheet = pick ? pick.sheet : blank;
            current = -1;
            sung = 0;
        }
        sync();
    }

    // Read what there is for the track on the deck now.
    function refresh(): void {
        if (!running)
            return;
        const t = track;
        if (pushed && pushed.track !== t)
            pushed = null;
        const given = player?.metadata["xesam:asText"];
        const text = typeof given === "string" ? given : "";
        // (read again only when the text itself is another: a metadata
        // change for the same track mostly brings the same one)
        if (!carried || carried.track !== t || carried.text !== text)
            carried = {
                track: t,
                text: text,
                sheet: text.trim() ? LyricSheet.fromText(text) : null,
                n: ++read
            };
        if (fetched && fetched.track !== t)
            fetched = null;
        if (asking !== "" && asking !== t)
            drop();
        if (isApplesauce && t !== "" && !fetched && asking === "")
            ask(t, 0);
        choose();
    }

    // ---- applesauce ---------------------------------------------------------

    // every request has a number: an answer to an old one is dropped
    property int turn: 0
    property int tries: 0

    function drop(): void {
        turn++;
        asking = "";
        again.stop();
    }

    function ask(t: string, tried: int): void {
        const now = ++turn;
        asking = t;
        tries = tried;
        asked++;
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || now !== root.turn)
                return;
            if (!root.running || root.track !== t) {
                root.asking = "";
                return;
            }
            const got = xhr.status === 200 ? LyricSheet.fromApplesauce(xhr.responseText) : root.blank;
            // (an answer for another song: applesauce had not moved on yet)
            const other = got.id && /\/\d+$/.test(t.split("\u001f")[0]) && !t.split("\u001f")[0].endsWith("/" + got.id);
            if (got.lines.length > 0 && !other) {
                root.asking = "";
                root.fetched = {
                    track: t,
                    sheet: got,
                    n: ++root.read
                };
                root.choose();
            } else if (tried < 1) {
                // none, or it failed in passing: once more in a while
                again.restart();
            } else {
                root.asking = "";
                root.fetched = {
                    track: t,
                    sheet: null,
                    n: ++root.read
                };
            }
        };
        xhr.open("GET", "http://127.0.0.1:" + Config.dashboard.media.applesaucePort + "/api/v1/lyrics");
        xhr.send();
    }

    Timer {
        id: again

        interval: 4000
        onTriggered: {
            if (root.running && root.asking !== "" && root.asking === root.track)
                root.ask(root.asking, root.tries + 1);
            else
                root.asking = "";
        }
    }

    // ---- following the track ------------------------------------------------

    // The metadata comes in a burst at a track change, and the lyrics
    // perhaps after it: read once it has been still for a moment.
    Timer {
        id: settle

        interval: 250
        onTriggered: root.refresh()
    }

    onTrackChanged: {
        if (running)
            settle.restart();
        else if (shown !== 0) {
            // not in view: nothing is read, but the old track's lines go
            shown = 0;
            sheet = blank;
            source = "";
            current = -1;
            sung = 0;
        }
    }
    onRunningChanged: {
        if (running) {
            refresh();
            return;
        }
        settle.stop();
        wake.stop();
        drop();
        if (!wanted) {
            pushed = null;
            carried = null;
            fetched = null;
            choose();
        }
    }
    onFollowingChanged: sync()

    Connections {
        target: root.running ? root.player : null

        function onMetadataChanged(): void {
            settle.restart();
        }
        function onRateChanged(): void {
            root.sync();
        }
    }
    Connections {
        target: Players
        enabled: root.following

        // the deck's tick read the position anew, or the source sought
        function onPositionChanged(): void {
            root.sync();
        }
        function onPlayingChanged(): void {
            root.sync();
        }
    }

    // Where the singing is, and a timer for when that next changes.
    function sync(): void {
        wake.stop();
        if (!following) {
            current = -1;
            sung = 0;
            return;
        }
        const pos = Players.positionNow();
        const rows = lines;
        // (from the line it was at: mostly that one or the next)
        let i = current >= 0 && current < rows.length && rows[current].start <= pos ? current : -1;
        while (i + 1 < rows.length && rows[i + 1].start <= pos)
            i++;
        let next = i + 1 < rows.length ? rows[i + 1].start : -1;
        let n = 0;
        if (synced === "word" && i >= 0) {
            const words = rows[i].words;
            while (n < words.length && words[n].start <= pos)
                n++;
            if (n < words.length && (next < 0 || words[n].start < next))
                next = words[n].start;
        }
        current = i;
        sung = n;
        if (next < 0 || !Players.playing)
            return;
        wake.interval = Math.max(30, Math.ceil((next - pos) * 1000 / (player?.rate || 1)) + 8);
        wake.start();
    }

    Timer {
        id: wake

        onTriggered: root.sync()
    }
    // a timer is set for the next line or word (a check reads it, and
    // `asked`: how many times applesauce was asked)
    readonly property bool waiting: wake.running
    property int asked: 0

    // ---- IPC -----------------------------------------------------------------

    function push(text: string): string {
        if (!wanted)
            return "lyrics are off (dashboard.media.lyrics)";
        if (!player)
            return "no source on the deck";
        const got = LyricSheet.fromText(text);
        if (got.lines.length === 0)
            return "no lines in that";
        pushed = {
            track: track,
            sheet: got,
            n: ++read
        };
        choose();
        return got.lines.length + " lines, " + (got.synced === "none" ? "untimed" : "timed by the " + got.synced);
    }

    IpcHandler {
        target: "lyrics"

        // give the track on the tape deck its lyrics: plain text, a line to a line, or LRC ([mm:ss.xx]words); they hold until the track changes
        function set(text: string): string {
            return root.push(text);
        }
        // take the lyrics given by `set` away again
        function clear(): void {
            root.pushed = null;
            root.choose();
        }
        // the deck's lyrics: whether there are any, where from, how many lines and the one being sung
        function status(): string {
            if (!root.wanted)
                return "off";
            const from = {
                ipc: "set over IPC",
                player: "from the player",
                applesauce: "from applesauce"
            }[root.source] ?? "";
            if (root.state !== "ready")
                return root.state + (Players.watched ? "" : " (read when the deck is in view)");
            return "ready, " + from + ", " + root.lines.length + " lines, " + (root.synced === "none" ? "untimed" : "timed by the " + root.synced) + (root.current >= 0 ? ", at line " + (root.current + 1) + ": " + root.lines[root.current].text : "");
        }
    }
}
