// modules/files/FileActions.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services

// Everything the file manager can do, in one table: the keys, the right-
// click menu, the header's buttons and the key legend all read it, so a
// menu row shows the key that really does the same thing.
//
// An action is { id, text, glyph, key, vim, group, sub, where(c), enabled(c),
// checked(c), run(c) }:
//   key    the plain key, as it is written in the menu ("Ctrl+Shift+N");
//          it works whether vim keys are on or not
//   vim    the vim key or chord ("dd", "gg", "A"), only with files.vimKeys
//   group  rows of one group sit together in a menu, a line between groups
//   sub    the submenu the row is put in ("New", "Sort by", "View")
//   where  the contexts it is offered in; enabled greys it out there
// and c, the context, is what it acts on:
//   { pane, kind, paths, n, row, dir, place }
// kind is "file", "folder" or "multi" (what is picked), "background" (the
// folder itself), "trash", "trashbg" (the same two in the trash) or "place"
// (a row of the places).
QtObject {
    id: root

    // FilesPane: here/there, ask(), the prompts and panels
    required property var win
    // the ids of the only ones there are (the file picker's few); empty:
    // all of them
    property var only: []
    readonly property var table: only.length > 0 ? all.filter(a => only.includes(a.id)) : all

    readonly property bool vim: Config.files.vimKeys

    function context(pane: var, background: bool): var {
        const inTrash = pane.inTrash;
        const paths = background ? [] : pane.picked;
        const row = paths.length === 1 ? pane.rowOf(paths[0]) : null;
        let kind = "background";
        if (paths.length > 1)
            kind = "multi";
        else if (row)
            kind = row.dir ? "folder" : "file";
        if (inTrash)
            kind = paths.length > 0 ? "trash" : "trashbg";
        return {
            pane: pane,
            kind: kind,
            paths: paths,
            n: paths.length,
            row: row,
            // the folder a paste or a new file lands in
            dir: kind === "folder" ? row.path : pane.path,
            place: null
        };
    }
    function placeContext(pane: var, place: var): var {
        return {
            pane: pane,
            // (a file among the picker's places is none to go into)
            kind: place.from === "opened" ? "opened" : "place",
            paths: place.path ? [place.path] : [],
            n: 1,
            row: null,
            dir: place.path ?? "",
            place: place
        };
    }

    readonly property var picked: ["file", "folder", "multi"]
    readonly property var one: ["file", "folder"]
    readonly property var anywhere: ["file", "folder", "multi", "background"]
    readonly property var everywhere: ["file", "folder", "multi", "background", "trash", "trashbg"]
    function count(c: var, one: string, many: string): string {
        return c.n > 1 ? many.replace("%n", c.n) : one;
    }
    readonly property var archiveEnds: [".zip", ".tar", ".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.zst", ".tar.bz2", ".tbz2", ".7z", ".rar", ".jar", ".gz", ".xz", ".zst", ".bz2"]
    function isArchive(c: var): bool {
        if (c.kind !== "file")
            return false;
        const n = c.row.name.toLowerCase();
        return archiveEnds.some(e => n.endsWith(e));
    }
    // are the archive tools there: asked once, as the window opens
    readonly property var tools: Files.ops.archiveTools()

    readonly property var all: [
        // ---- moving about (the keys only) ------------------------------
        {
            id: "down",
            text: "Down",
            vim: "j",
            key: "Down",
            group: "move",
            where: [],
            run: c => c.pane.step(1, false)
        },
        {
            id: "up",
            text: "Up",
            vim: "k",
            key: "Up",
            group: "move",
            where: [],
            run: c => c.pane.step(-1, false)
        },
        {
            id: "parent",
            text: "Up a folder",
            vim: "h",
            key: "Backspace",
            also: "Alt+Up",
            group: "move",
            where: [],
            run: c => c.pane.up()
        },
        {
            id: "back",
            text: "Back",
            key: "Alt+Left",
            vim: "H",
            group: "move",
            where: [],
            run: c => c.pane.goBack()
        },
        {
            id: "forward",
            text: "Forward",
            key: "Alt+Right",
            vim: "L",
            group: "move",
            where: [],
            run: c => c.pane.goForward()
        },
        {
            id: "first",
            text: "First row",
            vim: "gg",
            key: "Home",
            group: "move",
            where: [],
            run: c => c.pane.jump(0)
        },
        {
            id: "last",
            text: "Last row",
            vim: "G",
            key: "End",
            group: "move",
            where: [],
            run: c => c.pane.jump(c.pane.count - 1)
        },
        {
            id: "halfDown",
            text: "Half a page down",
            vim: "Ctrl+D",
            key: "PgDown",
            group: "move",
            where: [],
            run: c => c.pane.page(1)
        },
        {
            id: "halfUp",
            text: "Half a page up",
            vim: "Ctrl+U",
            key: "PgUp",
            group: "move",
            where: [],
            run: c => c.pane.page(-1)
        },
        {
            id: "otherSide",
            text: "The other pane",
            key: "Tab",
            group: "move",
            where: [],
            run: c => root.win.swap()
        },
        {
            id: "path",
            text: "Type a path",
            key: "Ctrl+L",
            group: "move",
            where: [],
            run: c => c.pane.typePath()
        },
        {
            id: "find",
            text: "Search this folder",
            key: "Ctrl+F",
            vim: "/",
            group: "move",
            where: [],
            run: c => c.pane.startSearch(false)
        },
        {
            id: "findNext",
            text: "Next match",
            vim: "n",
            group: "move",
            where: [],
            run: c => c.pane.nextMatch(1)
        },
        {
            id: "findPrev",
            text: "Previous match",
            vim: "N",
            group: "move",
            where: [],
            run: c => c.pane.nextMatch(-1)
        },
        // ---- opening ---------------------------------------------------
        {
            id: "open",
            text: "Open",
            glyph: "open_in_new",
            key: "Enter",
            vim: "l",
            group: "open",
            where: ["file", "folder", "place"],
            run: c => {
                if (c.kind === "place")
                    root.win.goPlace(c.place, c.pane);
                else
                    c.pane.openRow(c.row ?? c.pane.rowAt(c.pane.current));
            }
        },
        {
            id: "openWith",
            text: "Open with…",
            glyph: "apps",
            key: "Shift+Enter",
            vim: "o",
            group: "open",
            where: ["file"],
            run: c => root.win.openWith(c.paths[0])
        },
        {
            id: "edit",
            text: "Open in the editor",
            glyph: "code",
            key: "Ctrl+E",
            vim: "e",
            group: "open",
            where: root.anywhere,
            shown: c => Config.editor.enabled,
            run: c => c.pane.edit()
        },
        {
            // two files picked, or one against what git holds of it
            id: "compare",
            text: "Compare",
            textFor: c => c.n === 2 ? "Compare the two" : "Compare with git HEAD",
            glyph: "difference",
            group: "open",
            where: ["file", "multi"],
            shown: c => c.n === 1 || c.n === 2,
            run: c => ChannelCheck.show(c.paths[0], c.n === 2 ? c.paths[1] : "", "")
        },
        {
            id: "otherPane",
            text: "Open in the other pane",
            glyph: "vertical_split",
            key: "Ctrl+Enter",
            group: "open",
            where: ["folder", "place"],
            enabled: c => c.dir !== "",
            run: c => {
                root.win.other(c.pane).go(c.dir, false, "");
            }
        },
        {
            // the terminal docked under the panes, which the editor calls
            // its VTY; "Terminal here" is a window of the launcher's
            id: "vty",
            text: "Open VTY here",
            glyph: "bottom_panel_open",
            group: "open",
            where: root.anywhere.concat(["place"]),
            shown: c => c.kind !== "place" || c.dir.startsWith("/"),
            run: c => root.win.openVty(c.dir)
        },
        {
            id: "terminal",
            text: "Terminal here",
            glyph: "terminal",
            key: "Ctrl+Shift+T",
            vim: "t",
            group: "open",
            where: root.anywhere.concat(["place"]),
            shown: c => c.kind !== "place" || c.dir.startsWith("/"),
            run: c => Files.terminal(c.dir)
        },
        {
            id: "dock",
            text: "Docked terminal",
            glyph: "bottom_panel_open",
            key: "Ctrl+T",
            also: "F4",
            group: "open",
            where: [],
            run: c => root.win.toggleTerminal()
        },
        {
            id: "restore",
            text: "Restore",
            textFor: c => root.count(c, "Restore", "Restore %n"),
            glyph: "restore_from_trash",
            key: "Enter",
            vim: "u",
            group: "open",
            where: ["trash"],
            run: c => Files.restore(c.paths)
        },
        // ---- the clipboard ------------------------------------------------
        {
            id: "cut",
            text: "Cut",
            textFor: c => root.count(c, "Cut", "Cut %n"),
            glyph: "content_cut",
            key: "Ctrl+X",
            vim: "dd",
            group: "clip",
            where: root.picked,
            run: c => {
                Files.copy(c.paths, true);
                Sounds.play("tick");
            }
        },
        {
            id: "copy",
            text: "Copy",
            textFor: c => root.count(c, "Copy", "Copy %n"),
            glyph: "content_copy",
            key: "Ctrl+C",
            vim: "yy",
            group: "clip",
            where: root.picked,
            run: c => {
                Files.copy(c.paths, false);
                Sounds.play("tick");
            }
        },
        {
            id: "paste",
            text: "Paste",
            textFor: c => c.kind === "folder" ? "Paste into" : Files.clip.paths.length > 1 ? "Paste " + Files.clip.paths.length : "Paste",
            glyph: "content_paste",
            key: "Ctrl+V",
            vim: "p",
            group: "clip",
            where: root.anywhere,
            enabled: c => Files.clip.paths.length > 0,
            run: c => Files.paste(c.dir)
        },
        {
            id: "copyPath",
            text: "Copy path",
            textFor: c => root.count(c, "Copy path", "Copy %n paths"),
            glyph: "link",
            key: "Ctrl+Shift+C",
            vim: "yp",
            group: "clip",
            where: ["file", "folder", "multi", "background", "place", "opened"],
            shown: c => c.kind !== "place" || c.dir !== "trash:",
            enabled: c => c.kind !== "place" || c.dir !== "",
            run: c => {
                const t = c.n > 0 && c.kind !== "place" ? c.paths.join("\n") : c.dir;
                Quickshell.clipboardText = t;
                Toasts.show("Path copied", t.split("\n")[0] + (c.n > 1 ? " · and " + (c.n - 1) + " more" : ""), "link", "info", 2500);
            }
        },
        {
            id: "copyOver",
            text: "Copy to the other pane",
            glyph: "arrow_forward",
            key: "F5",
            group: "clip",
            where: root.picked,
            enabled: c => root.win.other(c.pane).path !== c.pane.path && !root.win.other(c.pane).inTrash,
            run: c => Files.transfer(c.paths, root.win.other(c.pane).path, false)
        },
        {
            id: "moveOver",
            text: "Move to the other pane",
            glyph: "drive_file_move",
            key: "F6",
            group: "clip",
            where: root.picked,
            enabled: c => root.win.other(c.pane).path !== c.pane.path && !root.win.other(c.pane).inTrash,
            run: c => Files.transfer(c.paths, root.win.other(c.pane).path, true)
        },
        // ---- making and changing ------------------------------------------
        {
            id: "rename",
            text: "Rename",
            glyph: "edit",
            key: "F2",
            vim: "r",
            group: "edit",
            where: root.one,
            run: c => c.pane.startEdit("rename")
        },
        {
            id: "newFile",
            text: "File",
            legend: "New file",
            glyph: "note_add",
            key: "Ctrl+N",
            vim: "a",
            group: "edit",
            sub: "New",
            where: ["background"],
            run: c => c.pane.startEdit("newfile")
        },
        {
            id: "newFolder",
            text: "Folder",
            legend: "New folder",
            glyph: "create_new_folder",
            key: "Ctrl+Shift+N",
            vim: "A",
            group: "edit",
            sub: "New",
            where: ["background"],
            run: c => c.pane.startEdit("newdir")
        },
        {
            id: "extract",
            text: "Extract here",
            glyph: "unarchive",
            key: "Ctrl+Shift+X",
            group: "edit",
            where: ["file"],
            shown: c => root.tools.extract && root.isArchive(c),
            run: c => Files.ops.extract(c.paths[0], c.pane.path)
        },
        {
            id: "extractOver",
            text: "Extract to the other pane",
            glyph: "unarchive",
            group: "edit",
            where: ["file"],
            shown: c => root.tools.extract && root.isArchive(c),
            enabled: c => !root.win.other(c.pane).inTrash,
            run: c => Files.ops.extract(c.paths[0], root.win.other(c.pane).path)
        },
        {
            id: "compress",
            text: "Compress…",
            glyph: "archive",
            key: "Ctrl+Shift+A",
            group: "edit",
            where: root.picked,
            shown: c => root.tools.compress,
            run: c => c.pane.startEdit("compress")
        },
        {
            id: "trash",
            text: "Move to trash",
            textFor: c => root.count(c, "Move to trash", "Move %n to trash"),
            glyph: "delete",
            tone: "hazard",
            // (the Delete key is the one below's where the window can ask
            // first: fuel handling. The file picker has only the trash.)
            key: root.win.ask ? "Shift+Delete" : "Delete",
            vim: "D",
            group: "gone",
            where: root.picked,
            // (the file picker keeps an eye on what it sends there)
            run: c => root.win.trash ? root.win.trash(c.paths) : Files.trash(c.paths)
        },
        {
            id: "delete",
            text: "Delete permanently",
            textFor: c => root.count(c, "Delete permanently", "Delete %n permanently"),
            glyph: "delete_forever",
            tone: "accent",
            // asked first, CANCEL lit (DeletePrompt.qml)
            key: "Delete",
            group: "gone",
            where: ["file", "folder", "multi", "trash"],
            run: c => root.win.ask("delete", c.paths)
        },
        {
            id: "emptyTrash",
            text: "Empty the trash",
            glyph: "delete_sweep",
            tone: "accent",
            group: "gone",
            where: ["trashbg", "trash"],
            enabled: c => c.pane.count > 0,
            run: c => root.win.ask("empty", [])
        },
        {
            id: "undo",
            text: "Undo",
            textFor: c => Files.ops.undoWords !== "" ? Files.ops.undoWords : "Undo",
            glyph: "undo",
            key: "Ctrl+Z",
            vim: "u",
            group: "gone",
            where: ["background", "trashbg"],
            // (the file picker takes back only what was trashed from it)
            enabled: c => root.win.mayUndo ?? Files.ops.undoWords !== "",
            run: c => root.win.undo ? root.win.undo() : Files.undo()
        },
        // ---- picking --------------------------------------------------------
        {
            id: "toggle",
            text: "Pick the row",
            key: "Space",
            group: "select",
            where: [],
            run: c => c.pane.toggleCurrent()
        },
        {
            id: "range",
            text: "Pick a range",
            vim: "v",
            key: "Shift+arrows",
            group: "select",
            where: [],
            run: c => c.pane.startRange()
        },
        {
            id: "selectAll",
            text: "Select all",
            glyph: "select_all",
            key: "Ctrl+A",
            vim: "V",
            group: "select",
            where: ["background", "trashbg", "multi"],
            run: c => c.pane.selectAll()
        },
        {
            id: "invert",
            text: "Invert the selection",
            glyph: "flip",
            key: "Ctrl+I",
            group: "select",
            where: ["background", "multi"],
            run: c => c.pane.invert()
        },
        {
            id: "findTree",
            text: "Search subfolders",
            legend: "Search the folders under this one",
            glyph: "travel_explore",
            key: "Ctrl+Shift+F",
            vim: "g/",
            group: "select",
            where: ["background"],
            run: c => c.pane.startSearch(true)
        },
        {
            id: "findInside",
            text: "Search inside files",
            legend: "Search the text of the files here and under",
            glyph: "manage_search",
            key: "Ctrl+Alt+F",
            group: "select",
            where: ["background"],
            run: c => c.pane.startInside()
        },
        // ---- the view -----------------------------------------------------
        {
            id: "sortName",
            text: "Name",
            key: "Ctrl+1",
            legend: "Sort by name",
            group: "view",
            sub: "Sort by",
            where: ["background", "trashbg"],
            checked: c => c.pane.sortBy === "name",
            run: c => c.pane.sortSet("name")
        },
        {
            id: "sortSize",
            text: "Size",
            legend: "Sort by size",
            key: "Ctrl+2",
            group: "view",
            sub: "Sort by",
            where: ["background", "trashbg"],
            checked: c => c.pane.sortBy === "size",
            run: c => c.pane.sortSet("size")
        },
        {
            id: "sortTime",
            text: "Changed",
            legend: "Sort by time changed",
            key: "Ctrl+3",
            group: "view",
            sub: "Sort by",
            where: ["background", "trashbg"],
            checked: c => c.pane.sortBy === "time",
            run: c => c.pane.sortSet("time")
        },
        {
            id: "sortType",
            text: "Type",
            legend: "Sort by type",
            key: "Ctrl+4",
            group: "view",
            sub: "Sort by",
            where: ["background", "trashbg"],
            checked: c => c.pane.sortBy === "type",
            run: c => c.pane.sortSet("type")
        },
        {
            id: "sortReversed",
            text: "Reversed",
            legend: "Reverse the order",
            key: "Ctrl+0",
            group: "view2",
            sub: "Sort by",
            where: ["background", "trashbg"],
            checked: c => c.pane.reversed,
            run: c => c.pane.reversed = !c.pane.reversed
        },
        {
            id: "foldersFirst",
            text: "Folders first",
            group: "view2",
            sub: "Sort by",
            where: ["background", "trashbg"],
            checked: c => c.pane.foldersFirst,
            run: c => Files.option("foldersFirst", !Config.files.foldersFirst)
        },
        {
            id: "grid",
            text: "Grid",
            legend: "Grid or list",
            glyph: "grid_view",
            key: "Ctrl+G",
            group: "view",
            sub: "View",
            where: ["background", "trashbg"],
            checked: c => c.pane.grid,
            run: c => {
                c.pane.grid = !c.pane.grid;
                Sounds.play("tick");
            }
        },
        {
            id: "hidden",
            text: "Hidden files",
            glyph: "visibility",
            key: "Ctrl+H",
            vim: ".",
            group: "view",
            sub: "View",
            where: ["background"],
            checked: c => c.pane.showHidden,
            run: c => {
                c.pane.showHidden = !c.pane.showHidden;
                Sounds.play("tick");
            }
        },
        {
            id: "refresh",
            text: "Read again",
            glyph: "refresh",
            key: "Ctrl+R",
            group: "view",
            where: ["background", "trashbg"],
            run: c => c.pane.refresh()
        },
        // a PDF under the cursor: its preview's page turned (keys only,
        // never in a menu; with Alt, since PgDown alone moves the cursor)
        {
            id: "previewNext",
            text: "Next page of a PDF's preview",
            key: "Alt+PgDown",
            group: "view",
            where: [],
            enabled: c => root.win.preview.live && root.win.preview.isPdf && root.win.preview.pdfPages > 1,
            run: c => root.win.preview.turn(1)
        },
        {
            id: "previewPrev",
            text: "Page before, in a PDF's preview",
            key: "Alt+PgUp",
            group: "view",
            where: [],
            enabled: c => root.win.preview.live && root.win.preview.isPdf && root.win.preview.pdfPages > 1,
            run: c => root.win.preview.turn(-1)
        },
        // ---- places ---------------------------------------------------------
        {
            id: "mount",
            text: "Mount",
            glyph: "usb",
            group: "place",
            where: ["place"],
            shown: c => !!c.place.volume && !c.place.path,
            run: c => root.win.goPlace(c.place, c.pane)
        },
        {
            id: "unmount",
            text: "Unmount",
            glyph: "eject",
            group: "place",
            where: ["place"],
            shown: c => !!c.place.volume && !!c.place.path,
            run: c => root.win.unmount(c.place, false)
        },
        {
            id: "eject",
            text: "Eject the drive",
            glyph: "eject",
            group: "place",
            where: ["place"],
            shown: c => !!c.place.volume && !!c.place.drive && (c.place.drive.ejectable || c.place.drive.removable),
            run: c => root.win.unmount(c.place, true)
        },
        {
            id: "emptyPlace",
            text: "Empty the trash",
            glyph: "delete_sweep",
            tone: "accent",
            group: "place",
            where: ["place"],
            shown: c => c.place.path === "trash:",
            enabled: c => root.win.placesView?.trashFull ?? true,
            run: c => root.win.ask("empty", [])
        },
        {
            id: "namePlace",
            text: "Rename its label…",
            glyph: "edit",
            group: "place",
            where: ["place"],
            shown: c => c.place.from === "station",
            run: c => root.win.editStation(c.place.path)
        },
        {
            id: "offStation",
            text: "Remove from the station",
            glyph: "remove",
            group: "place",
            where: ["place"],
            shown: c => c.place.from === "station",
            run: c => Files.removeFromStation(c.place.path)
        },
        {
            id: "station",
            text: "The station's places…",
            glyph: "tune",
            group: "place",
            where: ["place"],
            shown: c => c.place.from === "station",
            run: c => root.win.editStation("")
        },
        {
            id: "unmark",
            text: "Remove the bookmark",
            glyph: "bookmark_remove",
            group: "place",
            where: ["place"],
            shown: c => Files.bookmarks.some(b => b.path === c.place.path),
            run: c => Files.unmark(c.place.path)
        },
        {
            id: "mark",
            text: "Bookmark this folder",
            glyph: "bookmark_add",
            key: "Ctrl+D",
            group: "props",
            where: ["folder", "background"],
            shown: c => !Files.bookmarks.some(b => b.path === c.dir),
            run: c => Files.mark(c.dir)
        },
        {
            id: "toStation",
            text: "Add to the station",
            glyph: "add",
            group: "props",
            where: ["folder", "background", "place"],
            shown: c => c.dir.startsWith("/") && !Files.inStation(c.dir),
            run: c => Files.addToStation(c.dir)
        },
        {
            id: "forget",
            text: "Forget this folder",
            glyph: "history_toggle_off",
            group: "props",
            where: ["place"],
            shown: c => c.place.from === "recent",
            run: c => Files.forgetRecent(c.place.path)
        },
        // (the picker's own: its recent files)
        {
            id: "forgetFile",
            text: "Take off the list",
            glyph: "history_toggle_off",
            group: "props",
            where: ["opened"],
            run: c => root.win.forgetFile(c.place.path)
        },
        {
            id: "forgetFiles",
            text: "Clear the list",
            glyph: "playlist_remove",
            group: "props",
            where: ["opened"],
            run: c => root.win.forgetFile("")
        },
        // ---- the rest ------------------------------------------------------
        {
            id: "props",
            text: "Properties",
            glyph: "info",
            key: "Alt+Enter",
            vim: "i",
            group: "props",
            where: ["file", "folder", "multi", "background", "trash", "place"],
            shown: c => c.kind !== "place" || c.dir.startsWith("/"),
            run: c => root.win.showProps(c.n > 0 ? c.paths : [c.pane.path])
        },
        {
            // (the same, from the menu bar)
            id: "places",
            text: "The station's places…",
            glyph: "tune",
            group: "window",
            where: [],
            run: c => root.win.editStation("")
        },
        {
            id: "settings",
            text: "Settings…",
            legend: "The file manager's settings",
            glyph: "settings",
            key: "Ctrl+,",
            group: "window",
            where: [],
            run: c => root.win.sheet = "settings"
        },
        {
            id: "menu",
            text: "The menu",
            key: "Menu",
            also: "Shift+F10",
            vim: "m",
            group: "window",
            where: [],
            run: c => root.win.menuAtCursor(c.pane)
        },
        {
            id: "legend",
            text: "This list of keys",
            key: "F1",
            vim: "?",
            group: "window",
            where: [],
            run: c => root.win.legendOpen = !root.win.legendOpen
        },
        {
            id: "close",
            text: "Close the window",
            key: "Ctrl+W",
            also: "Ctrl+Q",
            vim: "q",
            group: "window",
            where: [],
            run: c => root.win.dismissed()
        }
    ]

    function byId(id: string): var {
        return table.find(a => a.id === id);
    }
    function offered(a: var, c: var): bool {
        return a.where.includes(c.kind) && (!a.shown || a.shown(c));
    }
    function usable(a: var, c: var): bool {
        return !a.enabled || !!a.enabled(c);
    }
    function label(a: var, c: var): string {
        return a.textFor ? a.textFor(c) : a.text;
    }
    // the key a row shows: the vim one beside the plain one when vim keys
    // are on
    function keysOf(a: var): string {
        const k = a.key ?? "";
        return vim && a.vim ? (k !== "" ? a.vim + "  " + k : a.vim) : k;
    }
    // the icon of each submenu's row
    readonly property var subGlyphs: ({
            "New": "add",
            "Sort by": "sort",
            "View": "visibility"
        })
    // a menu for a context: actions, "-" between groups, and
    // { title, glyph, items } for a submenu
    function menuFor(c: var): var {
        const out = [];
        const subs = {};
        let group = "";
        for (const a of table) {
            if (!offered(a, c))
                continue;
            if (group !== "" && a.group !== group && out.length > 0 && out[out.length - 1] !== "-")
                out.push("-");
            group = a.group;
            if (a.sub) {
                if (!subs[a.sub]) {
                    subs[a.sub] = {
                        title: a.sub,
                        glyph: root.subGlyphs[a.sub] ?? "",
                        items: [],
                        last: a.group
                    };
                    out.push(subs[a.sub]);
                }
                const s = subs[a.sub];
                if (s.last !== a.group)
                    s.items.push("-");
                s.last = a.group;
                s.items.push(a);
            } else
                out.push(a);
        }
        while (out.length > 0 && out[out.length - 1] === "-")
            out.pop();
        return out;
    }
    function run(id: string, c: var): bool {
        const a = byId(id);
        if (!a || (a.where.length > 0 && !offered(a, c)) || !usable(a, c))
            return false;
        a.run(c);
        return true;
    }

    // ---- keys ---------------------------------------------------------------
    readonly property var keyNames: ({
            "Enter": [Qt.Key_Return, Qt.Key_Enter],
            "Delete": [Qt.Key_Delete],
            "Backspace": [Qt.Key_Backspace],
            "Space": [Qt.Key_Space],
            "Tab": [Qt.Key_Tab, Qt.Key_Backtab],
            "Menu": [Qt.Key_Menu],
            "Up": [Qt.Key_Up],
            "Down": [Qt.Key_Down],
            "Left": [Qt.Key_Left],
            "Right": [Qt.Key_Right],
            "Home": [Qt.Key_Home],
            "End": [Qt.Key_End],
            "PgUp": [Qt.Key_PageUp],
            "PgDown": [Qt.Key_PageDown],
            "F1": [Qt.Key_F1],
            "F2": [Qt.Key_F2],
            "F4": [Qt.Key_F4],
            "F5": [Qt.Key_F5],
            "F6": [Qt.Key_F6],
            "F10": [Qt.Key_F10]
        })
    function matches(spec: string, event: var): bool {
        if (!spec || spec.includes("arrows"))
            return false;
        const parts = spec.split("+");
        const name = parts.pop();
        const want = (parts.includes("Ctrl") ? Qt.ControlModifier : 0) | (parts.includes("Shift") ? Qt.ShiftModifier : 0) | (parts.includes("Alt") ? Qt.AltModifier : 0);
        const have = event.modifiers & (Qt.ControlModifier | Qt.ShiftModifier | Qt.AltModifier);
        if (want !== have)
            return false;
        const ks = keyNames[name];
        if (ks)
            return ks.includes(event.key);
        return name.length === 1 && event.key === name.charCodeAt(0);
    }

    // the chord typed so far ("g", "d", "y"), shown in the pane's foot
    property string pending: ""
    property Timer chord: Timer {
        interval: 600
        onTriggered: root.pending = ""
    }
    // the plain keys that only move the cursor are FilePane's own (they
    // need the view); everything else in the table is tried here. True if
    // the key was taken.
    function key(event: var, pane: var): bool {
        const c = context(pane, false);
        const bg = context(pane, true);
        const tryRun = a => {
            // an action for what is picked first, then for the folder
            for (const cc of [c, bg])
                if ((a.where.length === 0 || offered(a, cc)) && usable(a, cc)) {
                    a.run(cc);
                    return true;
                }
            return false;
        };
        const mods = event.modifiers & (Qt.ControlModifier | Qt.AltModifier);
        if (vim) {
            // Ctrl+D / Ctrl+U, vim's half pages
            for (const a of table)
                if (a.vim && a.vim.startsWith("Ctrl+") && matches(a.vim, event)) {
                    pending = "";
                    return tryRun(a);
                }
            const t = event.text;
            if (!mods && t.length === 1 && t > " ") {
                const cand = pending + t;
                const hits = table.filter(a => a.vim === cand);
                for (const a of hits)
                    if (tryRun(a)) {
                        pending = "";
                        chord.stop();
                        return true;
                    }
                if (table.some(a => a.vim && a.vim.length > cand.length && a.vim.startsWith(cand))) {
                    pending = cand;
                    chord.restart();
                    return true;
                }
                // a key that is nothing in vim mode is swallowed: only "/"
                // starts a search there
                pending = "";
                return true;
            }
        }
        for (const a of table) {
            if (["down", "up", "first", "last", "halfDown", "halfUp"].includes(a.id))
                continue;
            if (matches(a.key, event) || matches(a.also, event)) {
                if (tryRun(a))
                    return true;
            }
        }
        return false;
    }

    // the legend: [{ head }, { text, key, vim }]
    readonly property var legend: {
        const heads = {
            move: "Moving about",
            open: "Opening",
            clip: "Cut, copy, paste",
            edit: "Making and changing",
            gone: "Trash and undo",
            select: "Picking and searching",
            view: "The view",
            props: "The rest",
            window: "The rest"
        };
        const out = [];
        let head = "";
        for (const a of table) {
            if (!a.key && !a.vim)
                continue;
            if (!root.vim && !a.key)
                continue;
            const h = heads[a.group] ?? "";
            if (h !== "" && h !== head) {
                out.push({
                    head: h
                });
                head = h;
            }
            out.push({
                text: a.legend ?? a.text,
                key: (a.key ?? "") + (a.also ? " · " + a.also : ""),
                vim: root.vim ? (a.vim ?? "") : ""
            });
        }
        return out;
    }
}
