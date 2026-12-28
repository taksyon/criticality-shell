// services/Reader.qml
pragma Singleton

import QtQuick
import Criticality
import Quickshell
import Quickshell.Io

// DOCUMENT CONTROL, the Markdown reader (modules/reader): the file it has
// open, read and written whole through a FileView, what is being made of
// it (the draft), and whether its window is up. The page is the draft
// laid out (components/Markdown.qml) or, with EDIT, its plain text to
// type in; SAVE writes it to the file. What was typed and not saved is
// kept through READ and EDIT, the window shut and open again, and a
// change to the file from elsewhere: only SAVE and REVERT end it, and SAVE
// writes over such a change only when it is pressed again. A box of a task
// list pressed on the page is typing too.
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
    readonly property bool dirty: path !== "" && (draft !== text || returned)
    // the file was looked for (false from a file asked for to its answer)
    property bool read: false
    // there is no such file yet (SAVE makes it)
    property bool missing: false
    // why the file could not be read or written ("" when it could)
    property string fault: ""
    // a file asked for and not opened, the draft here being unsaved
    // ("" once that is saved or reverted)
    property string refused: ""
    // the file was changed elsewhere since what is unsaved here was begun:
    // SAVE says so once (`warned`) before it writes over that
    property bool overtaken: false
    property bool warned: false
    // what the FileView reads: the path, or nothing for a file that is
    // not one to read (`unfit`)
    property string source: ""
    // the most a file may hold: the page is laid out whole, in the shell
    readonly property int most: 4 * 1024 * 1024
    // the pane on show (ReaderPane.qml says so), for the rig's probe
    property Item pane: null

    onDirtyChanged: if (!dirty) {
        refused = "";
        overtaken = false;
        warned = false;
    }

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
                source = "";
                path = f;
                admit();
                if (fault === "" && FileFacts.exists(f))
                    FilePicker.opened("reader", f);
            }
        }
        Windows.summon("reader", false);
    }
    // Why `f` is not read here ("" when it is). Whatever is at the path is
    // looked at before it is opened: a pipe would hold the shell until
    // somebody wrote to it, a device such as /dev/zero never ends, and a
    // file of hundreds of megabytes would be laid out whole. A file that
    // is not there is fine: SAVE makes it.
    function unfit(f: string): string {
        if (!FileFacts.exists(f))
            return "";
        const size = FileFacts.plainSize(f);
        if (size < 0)
            return "not a file to read";
        return size > most ? "too large to read here (" + Math.ceil(size / 1048576) + " MiB, " + Math.round(most / 1048576) + " at most)" : "";
    }
    // read the file at `path`, or say why not
    function admit(): void {
        const why = unfit(path);
        if (why === "") {
            source = path;
            return;
        }
        source = "";
        fault = why;
        missing = false;
        took("");
    }
    // What comes back with the window after a restart of the shell
    // (ShellApp.carries): the file, READ or EDIT, and what was typed and
    // not saved, up to a length that is still written at once (over it the
    // window coming back says that it was not kept).
    readonly property int mostDraft: 256 * 1024
    // a draft given back, the file it is of not read yet: it is typing
    // whatever it holds, all of the text deleted too
    property bool returned: false
    function carried(): var {
        const c = {
            path: path,
            editing: editing
        };
        if (dirty) {
            if (draft.length <= mostDraft)
                c.draft = draft;
            else
                c.long = true;
        }
        return c;
    }
    // (a file gone since is not opened, unless there is typing for it)
    function resume(c: var): void {
        const f = String(c.path ?? "");
        const typed = typeof c.draft === "string";
        if (!f.startsWith("/") || path !== "" || !(typed || FileFacts.exists(f)))
            return;
        path = f;
        admit();
        if (typed) {
            draft = c.draft;
            // (one that can't be read has been answered for already)
            returned = !read;
        }
        editing = c.editing === true;
        if (c.long === true)
            Toasts.show("Draft not kept", `What was typed in ${f.slice(f.lastIndexOf("/") + 1)} and not saved was over ${mostDraft / 1024} KiB, more than is kept over a restart of the shell. The file is as it was last saved.`, "edit_off", "warn", -1);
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
        // (nor is a pipe or a device written to)
        if (!dirty || source === "")
            return;
        if (overtaken && !warned) {
            warned = true;
            return;
        }
        fault = "";
        file.setText(draft);
    }
    // drop what was typed: the draft is the file's text again
    function revert(): void {
        returned = false;
        draft = text;
    }
    // the file was read (or is not there): a draft nobody typed in follows it
    function took(t: string): void {
        const typed = dirty;
        if (typed && read && !returned && t !== text)
            overtaken = true;
        warned = false;
        returned = false;
        read = true;
        text = t;
        if (!typed)
            draft = t;
    }

    FileView {
        id: file

        path: root.source
        printErrors: false
        atomicWrites: true
        watchChanges: true
        onLoaded: {
            root.missing = false;
            root.fault = "";
            root.took(file.text());
        }
        onLoadFailed: err => {
            // (nothing was asked for: the fault shown is `unfit`'s)
            if (root.source === "")
                return;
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
        // (it may have grown past the most, or be something else now)
        onFileChanged: {
            if (root.unfit(root.path) === "")
                reload();
            else
                root.admit();
        }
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
