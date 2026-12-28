// services/Enclosures.qml
import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The files put on something the shell keeps: on a work order
// (services/ShiftLog.qml), on an entry of the shift calendar
// (services/Agenda.qml).
//
//   Enclosures {
//       id: papers
//       folder: "shiftlog-files"
//       from: "app:shiftlog"
//       take: (owner, file) => root.addFile(owner, file)
//   }
//   const no = papers.put(order.id, "/home/me/report.pdf");
//
// They are copies, in a folder of their own in the shell's state dir, each
// in one of its own there so that it keeps its name: the owner keeps the
// `file` it is given, "my7at0k3x/report.pdf", and asks here for its path.
// `take` is called once the copy is whole, and false from it (its owner
// went meanwhile) takes the copy away again. One taken off goes to the
// desktop's trash: what it was copied from is never touched, but may be
// long gone. components/EnclosureRow.qml shows one. A third word given to
// put() comes back to `take` as it is: what the owner wants to know then.
Scope {
    id: root

    // the folder's name in the state dir
    required property string folder
    // whose toasts these are
    property string from: ""
    property var take: (owner, file, word) => false

    readonly property string dir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/" + folder
    readonly property string script: Quickshell.shellDir + "/services/enclosures.sh"
    // the largest file taken, in bytes: a report or a log, not a disk image
    readonly property int most: 100000000

    // What a list read from a file holds of them. (Nothing that would lead
    // out of the folder: the list may be another machine's.)
    function clean(list: var): var {
        return Array.isArray(list) ? list.filter(f => typeof f === "string" && /^[a-z0-9]+\/[^\/\x00-\x1f\x7f]+$/.test(f) && !/\/\.\.?$/.test(f)) : [];
    }
    function path(file: string): string {
        return dir + "/" + file;
    }
    function name(file: string): string {
        return file.slice(file.indexOf("/") + 1);
    }
    // its size in bytes, -1 when its copy is not here (put on another
    // machine: the names alone are carried between them)
    function size(file: string): real {
        return FileFacts.plainSize(path(file));
    }

    // A path as it may be given: from a file manager, from a terminal
    function whole(given: string): string {
        const p = String(given ?? "").replace(/^file:\/\/(?=\/)/, "");
        return p.startsWith("~/") ? Quickshell.env("HOME") + p.slice(1) : p;
    }
    // why a file can't be put on anything, or ""
    function fault(p: string): string {
        if (!p.startsWith("/"))
            return "give the file's full path";
        if (!FileFacts.exists(p))
            return "no such file: " + p;
        const size = FileFacts.plainSize(p);
        // (a folder, a pipe, a device)
        if (size < 0)
            return "not a file: " + p;
        return size > most ? "over " + most / 1000000 + " MB, the most that is kept: " + p : "";
    }

    // Copy a file onto an owner: "" as it starts, else why not
    function put(owner: string, given: string, word): string {
        const p = whole(given);
        const no = fault(p);
        if (no)
            return no;
        // (a letter no list of names would hold is not in its copy's)
        const name = p.slice(p.lastIndexOf("/") + 1).replace(/[\x00-\x1f\x7f]/g, "_");
        jobs = [...jobs,
            {
                owner: owner,
                path: p,
                word: word,
                file: Date.now().toString(36) + Math.random().toString(36).slice(2, 7) + "/" + name
            }
        ];
        next();
        return "";
    }
    // the same for what was picked or dropped in a window, where a toast
    // says what did not get on
    function putAll(owner: string, paths: var): void {
        for (const p of paths) {
            const no = put(owner, p);
            if (no)
                refuse(no);
        }
    }
    function refuse(why: string): void {
        Logger.warn("enclosures", "not attached: " + why);
        Toasts.show("Not attached", why, "error", "error", -1, from);
    }
    // taken off: into the trash (left where it is when there is none)
    function drop(file: string): void {
        if (clean([file]).length > 0)
            Quickshell.execDetached(["sh", script, "drop", dir, file]);
    }
    // in the program for its kind
    function open(file: string): void {
        Files.open(path(file), true);
    }

    // one copy at a time
    property var jobs: []
    function next(): void {
        if (copier.running || jobs.length === 0)
            return;
        copier.job = jobs[0];
        jobs = jobs.slice(1);
        copier.command = ["sh", script, "keep", dir, copier.job.file, copier.job.path];
        copier.running = true;
    }
    Process {
        id: copier

        property var job: null

        stderr: StdioCollector {
            id: said
        }
        onExited: code => {
            if (code !== 0)
                root.refuse(said.text.trim().split("\n").pop() || "it could not be copied: " + job.path);
            else if (root.take(job.owner, job.file, job.word))
                Sounds.play("lever-on");
            else
                root.drop(job.file);
            root.next();
        }
    }
}
