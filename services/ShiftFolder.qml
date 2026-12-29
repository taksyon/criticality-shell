// services/ShiftFolder.qml
import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// The shift log's work orders kept the same on every machine through a
// shared folder (shiftlog.syncFolder), one that Syncthing or the like
// carries between them (services/ShiftLog.qml has one, `folder`).
//
// Each machine writes its whole set to a file of its own there,
// shiftlog-<host>.json, and merges in every other's (ShiftLog.takeSets, the
// merge SYNC through git uses). A file has one writer, so two machines that
// changed the log while apart leave no conflict copies: both read both, and
// the merge comes out the same on each. Beside the orders it says which
// pictures its archive holds ("pictures"), and the pictures themselves are
// in shots/ there (services/ShiftShots.qml).
//
// It goes by itself: at the start, a moment after an order changes here,
// and when a file in the folder changes (watched, not polled). Those runs
// are `quiet`: the SYNC key shows how the last one went, not that one is
// under way. The key, and `shiftlog sync`, run it at once. A run that did
// not go is not tried again by itself until something is different, but for
// a look every few minutes: the folder may be there by then.
//
// services/shiftlog-folder.sh reads and writes the files.
Scope {
    id: root

    // the shift log
    required property var book
    readonly property string path: book.syncFolder
    readonly property string script: Quickshell.shellDir + "/services/shiftlog-folder.sh"

    // a run under way, and nobody asked for it
    property bool busy: false
    property bool quiet: false
    // something changed meanwhile: another run after this one
    property bool again: false
    // the folder this run is of (the setting may change meanwhile)
    property string at: ""
    // this machine's file there, by the script's word
    property string mine: ""
    // the set last known to be in it, and the folder's files as the last
    // run that went well began
    property string sent: ""
    property var seen: []
    property var seenNow: []
    // what the last run that did not go was tried on: "" after one that did
    property string tried: ""
    // of this run: orders came in; what the others' files say of themselves;
    // the ones that could not be read
    property bool moved: false
    property var others: []
    property var garbled: []

    // Start a run: "" when it started, else why not (as ShiftLog.sync)
    function run(byHand: bool): string {
        if (busy) {
            if (!byHand)
                again = true;
            if (!byHand || !quiet)
                return "already syncing";
            // (one is under way by itself: this is now the one asked for)
            quiet = false;
            book.syncBegin();
            return "";
        }
        quiet = !byHand;
        tried = state();
        if (!path.startsWith("/"))
            return end("refused", "shiftlog.syncFolder is not a full path: " + path);
        const no = book.unread() || (byHand ? book.refused() : book.unwritable());
        if (no)
            return end("refused", no);
        busy = true;
        again = false;
        at = path;
        if (byHand)
            book.syncBegin();
        seenNow = files();
        // (not there when last looked at: watched from when it is)
        if (dir.status !== "ready")
            dir.refresh();
        reader.command = command("read", []);
        reader.running = true;
        guard.restart();
        return "";
    }
    function end(state: string, said: string): string {
        guard.stop();
        busy = false;
        // (nothing new, and nobody asked: the key goes on saying when
        // something last was)
        if (quiet && state === "current" && (book.syncState === "synced" || book.syncState === "current"))
            book.syncSaid = said;
        else
            book.syncEnd(state, said);
        quiet = false;
        if (again) {
            again = false;
            soon.restart();
        }
        return said;
    }
    function command(mode: string, more: var): var {
        return ["timeout", "-k", "5", String(Math.ceil(guard.interval / 1000) + 5), "sh", script, mode, at, ...more];
    }

    // the log's files in the folder, as [name, when, size]
    function files(): var {
        const out = [];
        for (let i = 0; i < dir.count; i++) {
            const f = dir.get(i);
            if (!f.dir)
                out.push([f.name, Number(f.time), f.size]);
        }
        return out;
    }
    function theirs(list: var): string {
        return JSON.stringify(list.filter(f => f[0] !== mine));
    }
    // (the archive's pictures are known a moment after the log)
    readonly property bool ready: book.loaded && book.pictures.surveyed
    // something to carry, either way
    function due(): bool {
        return ready && (text() !== sent || theirs(files()) !== theirs(seen));
    }
    // the folder, or this machine's file in it, taken away since
    function lost(): bool {
        return dir.status === "ready" ? mine !== "" && !files().some(f => f[0] === mine) : dir.status !== "reading";
    }
    // all a run goes by: the same again would go the same way
    function state(): string {
        return JSON.stringify([text(), dir.status, files()]);
    }
    // this machine's set as its file holds it
    function text(): string {
        return JSON.stringify({
            orders: book.sortForFile(book.orders),
            scrapped: book.scrapped.slice().sort((x, y) => x.id < y.id ? -1 : 1),
            // (left out while the archive can't be read: the others then
            // know that they don't know)
            pictures: book.pictures.archived ?? undefined
        }, null, 1) + "\n";
    }

    // what the script read
    function take(answer: string): void {
        // (given up on meanwhile)
        if (!busy)
            return;
        const parts = answer.split(/^--- /m);
        const head = parts[0].split("\n", 1)[0];
        // (its last word, when it could not)
        const wrong = /(?:^|\n)E (.*)\n?$/.exec(answer);
        if (wrong)
            return void end("refused", wrong[1]);
        if (!head.startsWith("P "))
            return void end("failed", "the sync script said nothing it should: " + (head || "no answer"));
        if (parts.pop() !== "end\n")
            return void end("failed", "the sync script's answer was cut short");
        mine = head.slice(2);
        const sets = [], said = [], bad = [];
        let own = "";
        for (const p of parts.slice(1)) {
            const nl = p.indexOf("\n");
            const m = /^file (\d+) (.+)$/.exec(p.slice(0, nl));
            // (a line of a garbled file's, which is named for the rest of it)
            if (!m)
                continue;
            // (the script ends each with a newline of its own)
            const body = p.slice(nl + 1, -1);
            const set = book.setOf(body);
            if (m[2] === mine)
                own = body;
            else if (set)
                said.push(m[2].slice(9, -5) + " as of " + Qt.formatDateTime(new Date(Number(m[1]) * 1000), "d MMM hh:mm"));
            else
                bad.push(m[2]);
            // (its own garbled is written again: the log here is the truth)
            if (set)
                sets.push(set);
        }
        const took = book.takeSets(sets);
        if (took.why !== "")
            return void end("refused", took.why);
        moved = took.moved;
        others = said;
        garbled = bad;
        const now = text();
        writer.text = now;
        if (now === own)
            return finish(false);
        writer.command = command("write", [mine]);
        writer.stdinEnabled = true;
        writer.running = true;
        guard.restart();
    }
    function wrote(answer: string): void {
        if (!busy)
            return;
        const line = answer.split("\n", 1)[0];
        if (line === "S written")
            return finish(true);
        end("failed", line.startsWith("E ") ? line.slice(2) : "the sync script said nothing it should: " + (line || "no answer"));
    }
    function finish(written: bool): void {
        // (of the folder the setting named then: another one has had nothing)
        if (at === path) {
            sent = writer.text;
            seen = seenNow;
        }
        tried = "";
        // (the folder is there, and may say what it did not)
        book.pictures.stir();
        // (changed here while it was being written)
        if (due())
            again = true;
        if (garbled.length > 0)
            return void end("failed", garbled.join(", ") + (garbled.length === 1 ? " is not a shift log (not JSON): left out" : " are not shift logs (not JSON): left out"));
        end(written || moved ? "synced" : "current", others.length > 0 ? others.join(", ") : "no other machine's file is there yet");
    }

    // a run by itself, a moment after the last change
    function stir(): void {
        if (path !== "")
            soon.restart();
    }
    onPathChanged: {
        sent = "";
        seen = [];
        tried = "";
        stir();
    }
    Component.onCompleted: stir()
    Connections {
        target: root.book

        function onLoadedChanged(): void {
            root.stir();
        }
        function onOrdersChanged(): void {
            root.stir();
        }
        function onScrappedChanged(): void {
            root.stir();
        }
    }
    Connections {
        target: root.book.pictures

        function onSurveyedChanged(): void {
            root.stir();
        }
        function onArchivedChanged(): void {
            root.stir();
        }
    }
    Timer {
        id: soon

        interval: 1000
        onTriggered: {
            if (root.path !== "" && (root.due() || root.ready && root.lost()) && root.state() !== root.tried)
                root.run(false);
        }
    }
    // (only while the last run did not go)
    Timer {
        interval: 300000
        repeat: true
        running: root.path !== "" && root.tried !== "" && !root.busy
        onTriggered: {
            root.tried = "";
            root.stir();
        }
    }

    DirModel {
        id: dir

        path: root.path.startsWith("/") ? root.path : ""
        kinds: ["shiftlog-*.json"]
        onRevisionChanged: root.stir()
    }
    Process {
        id: reader

        stdout: StdioCollector {
            onStreamFinished: root.take(text)
        }
    }
    Process {
        id: writer

        property string text: ""

        stdinEnabled: true
        onStarted: {
            write(text);
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: root.wrote(text)
        }
    }
    // (a folder on a mount that has stopped answering: given up)
    Timer {
        id: guard

        interval: 30000
        onTriggered: {
            root.end("failed", "the folder took over 30 s to answer");
            for (const p of [reader, writer])
                if (p.running)
                    p.signal(15);
        }
    }
}
