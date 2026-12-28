// services/Spreadsheet.qml
pragma Singleton

import QtQuick
import Criticality
import Quickshell
import Quickshell.Io

// HEAT BALANCE, the spreadsheet (modules/spreadsheet): the sheet it has
// open, the CSV file that is of, and whether its window is up. The cells,
// the formulas, undo and the reading and writing are the plugin's
// (CellSheet); this says which file, and never lets one go with unsaved
// work in it: another is not opened over it (`refused`), and what is not
// saved is kept with the window shut and over a restart of the shell.
//   crit-shell ipc call spreadsheet toggle | open | close | file <path>
Singleton {
    id: root

    property bool windowOpen: false
    readonly property alias sheet: cells
    readonly property string path: cells.path
    readonly property string name: path.slice(path.lastIndexOf("/") + 1)
    // Another file (or a new sheet, "new") was asked for and not opened,
    // the one here being unsaved ("" once it is saved or reverted).
    property string refused: ""
    // the pane on show (SpreadsheetPane.qml says so), for the rig's probe
    property Item pane: null
    readonly property var kinds: ["csv", "tsv", "tab", "txt"]

    CellSheet {
        id: cells

        onRevisionChanged: if (!dirty)
            root.refused = ""
    }

    // Open the window, on a file when one is given (~ is the home folder,
    // and a path that starts nowhere starts there).
    function show(file: string): void {
        const f = expand(String(file ?? "").trim());
        if (f !== "" && f !== path) {
            if (cells.dirty) {
                refused = f;
            } else {
                refused = "";
                cells.open(f);
                if (FileFacts.plainSize(f) >= 0)
                    FilePicker.opened("spreadsheet", f);
            }
        }
        Windows.summon("spreadsheet", false);
    }
    // an empty sheet, of no file yet
    function fresh(): void {
        if (cells.dirty)
            refused = "new";
        else
            cells.open("");
    }
    // write the sheet to its file, or ask where when it has none
    function save(): void {
        if (path === "")
            saveAs();
        else
            cells.save();
    }
    function saveAs(): void {
        if (cells.locked || cells.loading)
            return;
        FilePicker.ask({
            caller: "spreadsheet",
            owner: root,
            mode: "save",
            title: "Save the sheet",
            path: path,
            name: name !== "" ? name : "sheet.csv",
            ending: "csv",
            kinds: kinds,
            kindsName: "Separated values"
        }, answer => {
            if (answer.ok)
                cells.saveAs(answer.path);
        });
    }
    function expand(f: string): string {
        const home = Quickshell.env("HOME") ?? "";
        if (f.startsWith("file://"))
            f = decodeURIComponent(f.slice(7));
        if (f === "" || f.startsWith("/"))
            return f;
        return f === "~" ? home : home + "/" + (f.startsWith("~/") ? f.slice(2) : f);
    }

    // What comes back with the window after a restart of the shell
    // (ShellApp.carries): the file, the columns' widths, and what was done
    // and not saved, up to a length that is still written at once.
    readonly property int mostDraft: 256 * 1024
    function carried(): var {
        const c = {
            path: path,
            widths: cells.widths()
        };
        if (cells.revision >= 0 && cells.dirty) {
            const text = cells.draft(mostDraft);
            if (typeof text === "string")
                c.draft = text;
            else
                c.long = true;
        }
        return c;
    }
    // (a file gone since is not opened, unless there is work for it)
    function resume(c: var): void {
        const f = String(c.path ?? "");
        const typed = typeof c.draft === "string";
        if (path !== "" || cells.dirty || (f !== "" && !f.startsWith("/")))
            return;
        if (typed)
            cells.resume(f, c.draft);
        else if (f !== "" && FileFacts.exists(f))
            cells.open(f);
        if (path === f)
            cells.setWidths(c.widths ?? {});
        if (c.long === true)
            Toasts.show("Changes not kept", `What was changed in ${f === "" ? "the new sheet" : f.slice(f.lastIndexOf("/") + 1)} and not saved was over ${mostDraft / 1024} KiB, more than is kept over a restart of the shell.`, "edit_off", "warn", -1);
    }

    IpcHandler {
        target: "spreadsheet"

        // the spreadsheet's window
        function toggle(): void {
            if (root.windowOpen)
                Windows.summon("spreadsheet", true);
            else
                root.show("");
        }
        function open(): void {
            root.show("");
        }
        function close(): void {
            root.windowOpen = false;
        }
        // open it on a CSV or TSV file (a path, from home unless it starts
        // with /, or a file:// URL); not while there are unsaved changes
        function file(path: string): void {
            root.show(path);
        }
    }
}
