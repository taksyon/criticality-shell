// services/ChannelCheck.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// The channel check: two files compared, as an operator holds two
// redundant instrument channels side by side to see where they disagree
// (modules/diff). Either two paths, or one file against a git revision of
// it (HEAD unless another is named). The comparing is git's and the
// DiffModel's, off the GUI thread; it runs only while the window is open,
// and neither file is ever written. A file read against git is first put
// to services/GitTrust: a repository that names programs of its own
// (filters, hooks, an fsmonitor, submodules) is held, nothing of git's runs
// in it, and the pane says to trust it in CONFIGURATION CONTROL.
//   crit-shell ipc call diff toggle | open <a> <b> | revision <file> <rev> | close
Singleton {
    id: root

    property bool open: false
    // channel A, channel B ("" for A against `revision`), the revision
    property string left: ""
    property string right: ""
    property string revision: ""
    // one column instead of two
    property bool unified: false

    // A against git needs its repository trusted; `cleared` is the
    // clearance GitTrust gave, for exactly this A, revision and asking
    // (`key`), `held` the top folder of one it held ("" none)
    readonly property bool needsTrust: right === "" && left !== ""
    readonly property string key: left + "\n" + revision + "\n" + gen
    property string cleared: ""
    property string held: ""
    property int asking: 0
    // goes up on every asking, so an answer to an older one clears nothing
    property int gen: 0
    // (the model starts git on a 0 ms timer whenever an input changes; its
    // inputs and its active flag are bound to the clearance so that a new
    // revision, a reopened window or a reload never runs on an old one)
    readonly property bool clear: !needsTrust || cleared === key

    readonly property DiffModel model: DiffModel {
        active: root.open && root.clear
        // (an A not yet passed is no A: the model runs nothing for it)
        left: root.clear ? root.left : ""
        right: root.right
        revision: root.right === "" && root.clear ? root.revision : ""
        unified: root.unified
    }

    // a path as typed: ~ and file:// URLs taken, trailing slashes kept
    function plain(p: string): string {
        p = (p ?? "").trim();
        if (p.startsWith("file://"))
            p = decodeURIComponent(p.slice(7));
        if (p === "~" || p.startsWith("~/"))
            p = Quickshell.env("HOME") + p.slice(1);
        // (one that is not whole is the home folder's, as the PDF reader
        // and the Markdown reader take it, never the shell's own folder's)
        return p === "" || p.startsWith("/") ? p : Quickshell.env("HOME") + "/" + p;
    }
    // ask GitTrust for A's repository, then compare (F5 comes here too, so
    // a filter put in since is caught)
    function reload(): void {
        // (taken back at once, before the model's timer can fire)
        cleared = "";
        gen++;
        if (!needsTrust || !open) {
            held = "";
            model.reload();
            return;
        }
        const a = left, k = key;
        const cut = a.replace(/\/+$/, "").lastIndexOf("/");
        const up = cut < 0 ? "." : cut === 0 ? "/" : a.slice(0, cut);
        asking++;
        // (A itself first, for a folder, which the model reads in; a file
        // is not a folder git can start in, so then the folder it is in)
        GitTrust.ask(a, r => {
            if (!r.error)
                root.judged(k, r);
            else
                GitTrust.ask(up, r2 => root.judged(k, r2));
        });
    }
    function judged(k: string, r: var): void {
        asking--;
        if (root.key !== k || !root.needsTrust)
            return;
        // (not in a repository: the model runs only rev-parse, which runs
        // nothing of a repository's, and says so itself)
        if (r.error || r.trusted) {
            root.held = "";
            root.cleared = k;
        } else {
            root.cleared = "";
            root.held = r.top;
        }
    }
    onLeftChanged: reload()
    onRightChanged: reload()
    onRevisionChanged: reload()
    onOpenChanged: reload()
    Connections {
        target: GitTrust

        function onTrustsChanged(): void {
            if (root.held !== "")
                root.reload();
        }
    }

    // a and b compared (b "" for a against the revision); "" and "" leave
    // what was there
    function show(a: string, b: string, rev: string): void {
        Windows.summon("diff", false);
        if (a !== "") {
            left = plain(a);
            right = plain(b);
            revision = (rev ?? "").trim();
            reload();
        }
    }

    // Back after a restart of the shell (ShellApp.resumes): the two sides,
    // compared again as the window opens. With either gone since, neither:
    // A left alone would be compared with git.
    function resume(c: var): void {
        const a = String(c.left ?? ""), b = String(c.right ?? "");
        unified = c.unified === true;
        if (a === "" || !FileFacts.exists(a) || (b !== "" && !FileFacts.exists(b)))
            return;
        left = a;
        right = b;
        revision = String(c.revision ?? "");
    }

    IpcHandler {
        target: "diff"

        // the channel check: two files, or a file and a git revision of
        // it, side by side with what changed lit
        function toggle(): void {
            if (root.open)
                Windows.summon("diff", true);
            else
                root.show("", "", "");
        }
        // compare a with b ("" for a against git HEAD)
        function open(a: string, b: string): void {
            root.show(a, b, "");
        }
        // compare a file with what it was at a git revision
        function revision(file: string, rev: string): void {
            root.show(file, "", rev);
        }
        // close the window
        function close(): void {
            root.open = false;
        }
    }
}
