// services/DriveOut.qml
import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// One drive on its way out: what UNMOUNT, EJECT and LOCK do about whatever
// is still using it, so that the unmount is not refused. Drives makes one
// for each and keeps it while it goes on (Drives.outs); the drives panel
// shows its `stage` and asks its question.
//
//   unsaved   files on it have edits the editor has not saved: asks (save(),
//             cancel()), and goes on by itself once none has
//   saving    they are being saved
//   closing   the editor's language servers there are stopped, and shells
//             sitting at a prompt in one of its folders are hung up
//   held      something else is using it (`holders`): asks (close(),
//             cancel()), and goes on by itself once that has finished
//   writing   what was written to it is still on its way (`left`, the
//             most it can be, in bytes)
//   out       unmounting, locking, powering off
//
// Nothing is forced. A lazy unmount would look like success with programs
// still writing to the drive, and it would be pulled half written; a
// program is ended only when the user says so, politely first (SIGTERM),
// and killed only when asked again after that did nothing (`stubborn`).
Scope {
    id: out

    // the drive, and its volumes that are to go out
    required property var drive
    required property var volumes
    // and then: lock the encrypted ones, power the drive off
    property bool locks: false
    property bool power: false
    // called at the end of it all, or never
    property var then: null

    property string stage: ""
    readonly property bool asks: stage === "unsaved" || stage === "held"
    // unsaved: the files. held: who (DriveHolders' entries, less the shells
    // that have a program of theirs in the list)
    property var files: []
    property var holders: []
    property bool stubborn: false
    // the unmount was refused, and nobody to be seen has it: the system's,
    // or another user's
    readonly property bool unseen: stage === "held" && holders.length === 0
    // someone in the list can be ended from here
    readonly property bool closable: holders.some(h => !h.own && !h.vital)
    readonly property bool copying: holders.some(h => h.how === "writes")
    property real left: 0

    readonly property var folders: volumes.reduce((all, v) => all.concat(v.mountPoints), [])
    // the drive's record is made anew at each look at UDisks
    readonly property bool there: Drives.drives.some(d => d.path === drive.path)
    onThereChanged: if (!there && stage !== "out")
        end(false)

    // it is over: done, or it stays in
    signal ended(bool done)

    // in words, for the panel and the toast
    readonly property string verb: power ? "EJECT" : "UNMOUNT"
    readonly property string heading: {
        if (stage === "unsaved")
            return files.length === 1 ? "A FILE ON IT IS NOT SAVED" : files.length + " FILES ON IT ARE NOT SAVED";
        if (unseen)
            return "SOMETHING OF THE SYSTEM'S HAS IT OPEN";
        return copying ? "STILL BEING WRITTEN TO" : "IN USE";
    }
    readonly property var lines: stage === "unsaved" ? files.map(f => ({
                name: f.slice(f.lastIndexOf("/") + 1),
                does: ""
            })) : holders.map(h => ({
                name: h.own ? "This shell" : h.name,
                does: does(h)
            }))
    readonly property string note: {
        if (stage === "unsaved")
            return "Your edits stay in the editor if you cancel.";
        if (unseen)
            return "It may be another user's program, or a check that is about to end.";
        const by = verb === "EJECT" ? "It ejects by itself" : "It unmounts by itself";
        return by + (holders.length === 1 ? " once that is done." : " once those are done.") + (copying && closable ? " Stopped, a copy is left unfinished." : "");
    }
    readonly property string answer: {
        const it = holders.length === 1 ? "IT" : "THEM";
        if (stage === "unsaved")
            return "SAVE AND " + verb;
        if (unseen)
            return "TRY AGAIN";
        return !closable ? "" : (stubborn ? "KILL " : copying ? "STOP " : "CLOSE ") + it + " AND " + verb;
    }
    function does(h: var): string {
        const file = h.path.slice(h.path.lastIndexOf("/") + 1);
        if (h.own)
            return "has " + file + " open: close it there";
        const what = {
            writes: "is writing " + file,
            reads: "has " + file + " open",
            runs: "runs from it",
            sits: "is in " + (folders.includes(h.path) ? "its top folder" : file)
        }[h.how] ?? "";
        return what + (h.vital ? ", and is part of the session" : "");
    }

    property int looks: 0
    property int refusals: 0
    property bool over: false

    function end(done: bool): void {
        if (over)
            return;
        over = true;
        ended(done);
    }
    function cancel(): void {
        if (asks)
            end(false);
    }

    // ---- 1: edits not saved ------------------------------------------------
    function edited(): var {
        return Procedures.openFiles.filter(f => f.modified && folders.some(at => Procedures.inside(f.path, at))).map(f => f.path);
    }
    function begin(): void {
        files = edited();
        if (files.length > 0)
            ask("unsaved");
        else
            servers();
    }
    function save(): void {
        if (stage !== "unsaved")
            return;
        stage = "saving";
        slow.restart();
        Procedures.saveIn(folders);
    }
    Connections {
        target: out.stage === "unsaved" || out.stage === "saving" ? Procedures : null

        function onOpenFilesChanged(): void {
            out.files = out.edited();
            if (out.files.length === 0)
                out.servers();
        }
    }
    // (a save that fails says why in a toast of the editor's)
    Timer {
        id: slow

        interval: 8000
        onTriggered: if (out.stage === "saving")
            out.ask("unsaved")
    }

    function ask(what: string): void {
        const first = stage !== what;
        stage = what;
        if (first)
            Drives.asked(out);
    }

    // ---- 2: whoever is there -----------------------------------------------
    function servers(): void {
        stage = "closing";
        looks = 0;
        if (folders.length === 0) {
            unmount(0);
            return;
        }
        // (a moment for the file manager's terminal, which is just being
        // sent home: Drives.leaving)
        Procedures.vacate(folders, () => out.lookIn(250));
    }
    function lookIn(ms: int): void {
        again.interval = ms;
        again.restart();
    }
    DriveHolders {
        id: eyes

        onFound: list => out.saw(list)
    }
    function saw(list: var): void {
        if (over || (stage !== "closing" && stage !== "held"))
            return;
        looks++;
        const idle = list.filter(h => h.idle);
        for (const h of idle)
            eyes.signal(h.pid, h.start, 1);
        // a shell that waits for a program there goes without saying
        const rest = list.filter(h => !h.idle);
        const programs = rest.filter(h => !h.shell);
        holders = programs.length > 0 ? programs : rest.length > 0 ? rest : list;
        if (list.length === 0) {
            write();
            return;
        }
        // Closing takes a moment, and so does what only passes by (a
        // thumbnail being made): nobody is asked about those. A copy is
        // known for what it is at once.
        if (stage === "closing" && looks < 5 && !(copying && looks > 1)) {
            lookIn(300);
            return;
        }
        ask("held");
        lookIn(1500);
    }
    Timer {
        id: again

        onTriggered: if (!out.over)
            eyes.scan(out.folders)
    }
    // the user's word, whichever was asked
    function yes(): void {
        if (stage === "unsaved")
            save();
        else
            close();
    }
    function close(): void {
        if (stage !== "held")
            return;
        if (holders.length === 0) {
            // nobody to be seen: only try it again
            refusals = 0;
            write();
            return;
        }
        const hard = stubborn;
        for (const h of holders)
            if (!h.own && !h.vital)
                eyes.signal(h.pid, h.start, hard ? 9 : h.shell ? 1 : 15);
        Logger.info("drives", `${hard ? "killed" : "told to end"}: ${holders.map(h => h.name).join(", ")}`);
        stubborn = true;
        // (some save what they have first)
        stage = "closing";
        looks = hard ? 0 : -8;
        lookIn(300);
    }

    // ---- 3: what is still being written ------------------------------------
    // The unmount would wait for it as well, but without a word, and past
    // its call's time limit on a slow stick.
    function write(): void {
        stage = "writing";
        again.stop();
        left = eyes.unwritten();
        flush.running = true;
    }
    Process {
        id: flush

        command: ["sync", "-f", ...out.folders]
        onExited: if (!out.over)
            out.unmount(0)
    }
    Timer {
        running: out.stage === "writing"
        interval: 500
        repeat: true
        onTriggered: out.left = eyes.unwritten()
    }

    // ---- 4: out --------------------------------------------------------------
    function unmount(i: int): void {
        stage = "out";
        const v = volumes.filter(v => v.mountPoints.length > 0)[i];
        if (!v) {
            lock(0);
            return;
        }
        Drives.call(v.device, "unmount", v.unlocked ? v.clear : v.path, "Filesystem", "Unmount", "a{sv}", ["0"], () => {
            Logger.info("drives", `unmounted ${v.device}`);
            out.unmount(i + 1);
        }, why => {
            // someone came after the last look: look again
            if (!/busy/i.test(why) || !out.there) {
                out.end(false);
                return false;
            }
            out.refusals++;
            out.holders = [];
            out.stage = "closing";
            out.looks = 0;
            if (out.refusals < 3)
                out.lookIn(700);
            else
                out.ask("held");
            return true;
        });
    }
    function lock(i: int): void {
        const v = locks ? volumes.filter(v => v.unlocked)[i] : null;
        if (!v) {
            off();
            return;
        }
        Drives.call(v.device, "lock", v.path, "Encrypted", "Lock", "a{sv}", ["0"], () => out.lock(i + 1), () => {
            out.end(false);
            return false;
        });
    }
    function off(): void {
        const how = !power ? "" : drive.canPowerOff ? "PowerOff" : drive.ejectable ? "Eject" : "";
        if (how === "") {
            end(true);
            return;
        }
        Drives.call(drive.path, "eject", drive.path, "Drive", how, "a{sv}", ["0"], () => out.end(true), () => {
            out.end(false);
            return false;
        });
    }
}
