// services/Reader.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// DOCUMENT CONTROL, the Markdown reader (modules/reader): the file it has
// open, read and written whole through a FileView, and whether its window
// is up. The page is shown laid out (components/Markdown.qml) or, with
// EDIT, as the plain text of the file to type in; SAVE writes it back.
//   crit-shell ipc call reader toggle | open | close | file <path>
Singleton {
    id: root

    property bool windowOpen: false
    // the file open ("" for none) and what is in it, as last read or saved
    property string path: ""
    property string text: ""
    // the edit box's text, while it differs from the file's
    property string draft: ""
    property bool editing: false
    readonly property bool dirty: editing && draft !== text
    // why the file could not be read or written ("" when it could)
    property string fault: ""
    // the pane on show (ReaderPane.qml says so), for the rig's probe
    property Item pane: null

    // Open the window, on a file when one is given (~ is the home
    // folder). A file asked for while another has unsaved edits is
    // opened all the same: the edits stay in the box until you leave
    // edit mode, so nothing typed is lost to a stray call.
    function show(file: string): void {
        const f = expand(String(file ?? "").trim());
        if (f !== "" && f !== path) {
            editing = false;
            fault = "";
            text = "";
            path = f;
        }
        Windows.summon("reader", false);
    }
    function expand(f: string): string {
        const home = Quickshell.env("HOME") ?? "";
        if (f.startsWith("file://"))
            f = decodeURIComponent(f.slice(7));
        return f === "~" ? home : f.startsWith("~/") ? home + f.slice(1) : f;
    }
    function edit(on: bool): void {
        if (on && !editing)
            draft = text;
        editing = on;
    }
    function save(): void {
        if (path === "")
            return;
        fault = "";
        file.setText(editing ? draft : text);
    }

    FileView {
        id: file

        path: root.path
        printErrors: false
        atomicWrites: true
        watchChanges: true
        onLoaded: {
            root.text = file.text();
            root.fault = "";
        }
        onLoadFailed: err => {
            // (a new file: SAVE makes it)
            root.text = "";
            root.fault = err === FileViewError.FileNotFound ? "" : FileViewError.toString(err);
        }
        onSaved: root.text = file.text()
        onSaveFailed: err => root.fault = "can't write: " + FileViewError.toString(err)
        onFileChanged: reload()
    }

    IpcHandler {
        target: "reader"

        // the Markdown reader's window
        function toggle(): void {
            if (root.windowOpen)
                Windows.summon("reader", true);
            else
                root.show("");
        }
        function open(): void {
            root.show("");
        }
        function close(): void {
            root.windowOpen = false;
        }
        // open it on a Markdown file (a path, ~ for home, or a file:// URL)
        function file(path: string): void {
            root.show(path);
        }
    }
}
