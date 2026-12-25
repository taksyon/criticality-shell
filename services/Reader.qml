// services/Reader.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// DOCUMENT CONTROL, the Markdown reader (modules/reader): the file it has
// open, read and written whole through a FileView, what is being made of
// it (the draft), and whether its window is up. The page is the draft
// laid out (components/Markdown.qml) or, with EDIT, its plain text to
// type in; SAVE writes it to the file. What was typed and not saved is
// kept through READ and EDIT, the window shut and open again, and a
// change to the file from elsewhere: only SAVE and REVERT end it.
//   crit-shell ipc call reader toggle | open | close | file <path>
Singleton {
    id: root

    property bool windowOpen: false
    // the file open ("" for none) and what is in it, as last read or saved
    property string path: ""
    property string text: ""
    // the text as it stands here: the file's, until something is typed
    property string draft: ""
    property bool editing: false
    readonly property bool dirty: path !== "" && draft !== text
    // the file was looked for (false from a file asked for to its answer)
    property bool read: false
    // there is no such file yet (SAVE makes it)
    property bool missing: false
    // why the file could not be read or written ("" when it could)
    property string fault: ""
    // a file asked for and not opened, the draft here being unsaved
    // ("" once that is saved or reverted)
    property string refused: ""
    // the pane on show (ReaderPane.qml says so), for the rig's probe
    property Item pane: null

    onDirtyChanged: if (!dirty)
        refused = ""

    // Open the window, on a file when one is given (~ is the home
    // folder, and a path that starts nowhere starts there). With unsaved
    // typing here another file is not opened: a stray call must not cost
    // what was typed, so the window comes up on the draft and says why.
    function show(file: string): void {
        const f = expand(String(file ?? "").trim());
        if (f !== "" && f !== path) {
            if (dirty) {
                refused = f;
            } else {
                editing = false;
                fault = "";
                read = false;
                missing = false;
                text = "";
                draft = "";
                path = f;
            }
        }
        Windows.summon("reader", false);
    }
    function expand(f: string): string {
        const home = Quickshell.env("HOME") ?? "";
        if (f.startsWith("file://"))
            f = decodeURIComponent(f.slice(7));
        if (f === "" || f.startsWith("/"))
            return f;
        return f === "~" ? home : home + "/" + (f.startsWith("~/") ? f.slice(2) : f);
    }
    function edit(on: bool): void {
        editing = on;
    }
    // (only what was typed: a file that could not be read is not
    // written over with the nothing that was read of it)
    function save(): void {
        if (!dirty)
            return;
        fault = "";
        file.setText(draft);
    }
    // drop what was typed: the draft is the file's text again
    function revert(): void {
        draft = text;
    }
    // the file was read (or is not there): a draft nobody typed in follows it
    function took(t: string): void {
        const typed = dirty;
        read = true;
        text = t;
        if (!typed)
            draft = t;
    }

    FileView {
        id: file

        path: root.path
        printErrors: false
        atomicWrites: true
        watchChanges: true
        onLoaded: {
            root.missing = false;
            root.fault = "";
            root.took(file.text());
        }
        onLoadFailed: err => {
            // (a file not there is no fault: a new one, SAVE makes it)
            root.missing = err === FileViewError.FileNotFound;
            root.fault = root.missing ? "" : FileViewError.toString(err);
            root.took("");
        }
        onSaved: {
            root.missing = false;
            root.text = file.text();
        }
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
        // open it on a Markdown file (a path, from home unless it starts
        // with /, or a file:// URL); not while what is typed is unsaved
        function file(path: string): void {
            root.show(path);
        }
    }
}
