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
// and neither file is ever written.
//   crit-shell ipc call diff toggle | open <a> [b] | revision <file> <rev> | close
Singleton {
    id: root

    property bool open: false
    // channel A, channel B ("" for A against `revision`), the revision
    property string left: ""
    property string right: ""
    property string revision: ""
    // one column instead of two
    property bool unified: false

    readonly property DiffModel model: DiffModel {
        active: root.open
        left: root.left
        right: root.right
        revision: root.right === "" ? root.revision : ""
        unified: root.unified
    }

    // a path as typed: ~ and file:// URLs taken, trailing slashes kept
    function plain(p: string): string {
        p = (p ?? "").trim();
        if (p.startsWith("file://"))
            p = decodeURIComponent(p.slice(7));
        if (p === "~" || p.startsWith("~/"))
            p = Quickshell.env("HOME") + p.slice(1);
        return p;
    }
    // a and b compared (b "" for a against the revision); "" and "" leave
    // what was there
    function show(a: string, b: string, rev: string): void {
        Windows.summon("diff", false);
        if (a !== "") {
            left = plain(a);
            right = plain(b);
            revision = (rev ?? "").trim();
            model.reload();
        }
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
