// modules/files/FilesPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// FUEL HANDLING: the shell's file manager (services/Files).
//   - The PLACES down the left: home, the trash ("Spent fuel"), the XDG
//     directories, the folders last visited, the drives (services/Drives,
//     with a key to unmount each) and the GTK bookmarks.
//   - Two DIRECTORIES side by side (FilePane.qml): the pointer coming into
//     one, or Tab, gives it the keys; drag between them to copy (Shift to
//     move), or F5 to copy and F6 to move what is picked to the other.
//   - The header is the editor's: the core, the menu key sliding the menu
//     bar out (FilesMenuBar.qml), the job's keys, and at the right the
//     name over the job line: what is running and how far.
// Everything it can do is in FileActions.qml's table, which the keys, the
// right-click menu (FilesMenu.qml), the menu bar and the key legend (F1)
// read. The plain keys, in a pane: arrows, Enter to open, Backspace or
// Alt+Up to go up, Alt+Left/Right back and forward, Space to pick, Shift
// with the arrows for a range, Ctrl+A all, Ctrl+I the others, Ctrl+C/X/V,
// Ctrl+Shift+C the path, F2 rename, Ctrl+N a new file, Ctrl+Shift+N a new
// folder, Delete to the trash, Shift+Delete for good (asked first,
// DeletePrompt.qml), Ctrl+Z undo,
// Ctrl+H hidden files, Ctrl+G grid, Ctrl+L the path, Ctrl+F or just typing
// to search, Ctrl+Shift+F to search the folders under this one, Shift+Enter
// to choose what opens a file, Alt+PgDown/PgUp the pages of a PDF's preview,
// Alt+Enter a file's properties, Ctrl+E (or EDIT)
// the picked files in the text editor (Procedures), Menu or Shift+F10 the
// menu. With files.vimKeys on, vim's keys too (h j k l, gg, G, /, yy, dd, p,
// v, r, a, A, D, u, m...), and typing no longer searches.
// Escape backs out of whatever is open, then of the search, then of the
// selection; it never closes the window. Ctrl+W or Ctrl+Q (q in vim mode)
// does.
// The TERMINAL docks under the directories (FilesTerminal.qml): F4, Ctrl+`
// bring it up and put it away from anywhere in the window (Ctrl+T too,
// from the panes); it follows the pane last used. Ctrl+Shift+T (or a middle click on a
// folder) opens the launcher's terminal there instead, in a window.
//   crit-shell ipc call files toggle | open [dir] | close
Item {
    id: root

    // Ctrl+W: for the window it is in to go
    signal dismissed

    property int activeSide: 0
    readonly property var panes: [leftPane, rightPane]
    readonly property var here: panes[activeSide]
    readonly property var there: panes[1 - activeSide]

    // ---- the keys go with the pointer (HoverFocus) ----------------------------
    // not while something is up over the panes, half typed in one of them, or
    // pulled out of one (its keys say copy or move until it is let go; the
    // selection box may be pulled out of its pane as well)
    readonly property bool held: menu.visible || menuBar.open || asking !== "" || sheet !== "" || legendOpen || jobsOpen || props.open || chooser.visible || clash.open || leftPane.halfTyped || rightPane.halfTyped || leftPane.dragOn || rightPane.dragOn || leftPane.boxOn || rightPane.boxOn
    // The pane last put to use (a press, a key), or that the pointer stayed
    // in: what the preview, the deck and the disks go by. The way from the
    // right pane to the places is over the left one: a pane only crossed
    // gives the keys back as the pointer leaves it, so a place opens in the
    // pane they came from.
    property int workSide: 0
    readonly property var work: panes[workSide]
    // The one put to use alone: the docked terminal follows it. (To follow
    // the pointer it would drop a line half typed for a look at the other.)
    property int usedSide: 0
    function use(side: int): void {
        workSide = side;
        usedSide = side;
    }
    // the keys are in the docked terminal (kept while the window is without)
    property bool inDock: false
    // The keys are in the places (FilesPlaces): the pointer came into the
    // side column. The arrows walk them and Enter opens one in the pane the
    // keys came from, which has them again then.
    readonly property bool inPlaces: placesList.hasKeys
    function keysIn(side: int): void {
        activeSide = side;
        inDock = false;
    }
    function pointInto(pane: var): void {
        pane.takeKeys();
        stay.restart();
    }
    function pointOut(pane: var): void {
        stay.stop();
        if (pane !== here || activeSide === workSide)
            return;
        activeSide = workSide;
        if (!held)
            here.takeKeys();
    }
    Timer {
        id: stay

        interval: 800
        onTriggered: root.workSide = root.activeSide
    }
    readonly property alias menu: menu
    readonly property alias actions: actions
    // the menu bar is out, beside the header's menu key
    property alias menuOut: header.menuOut
    // round it all, as the editor's, so the two headers sit alike
    readonly property real margin: Tokens.t(14)
    readonly property alias placesView: placesList
    // the sample deck under the places (for the rig to read while it is away)
    readonly property alias deck: deck
    readonly property alias preview: preview
    // narrow: the places as icons; narrower: one pane (two need some 430
    // of text-sized room each)
    readonly property bool slim: width < Tokens.t(1000)
    readonly property bool single: width < Tokens.t(640)

    FileActions {
        id: actions

        win: root
    }
    FilesMenu {
        id: menu

        actions: actions
    }

    function other(pane: var): var {
        return pane === leftPane ? rightPane : leftPane;
    }
    function swap(): void {
        activeSide = 1 - activeSide;
        use(activeSide);
        here.focusView();
    }
    function toggleTerminal(): void {
        // (it comes up in the folder of the pane that is lit)
        if (!dock.open)
            use(activeSide);
        dock.open = !dock.open;
    }
    // up (or as it is) with its shell in `dir`, till the pane it follows goes
    // to another folder
    function openVty(dir: string): void {
        if (!dock.goTo(dir))
            Toasts.show("The VTY is busy", "A program is running in it: it stays in its folder.", "terminal", "info", 3000);
    }
    function menuAtCursor(pane: var): void {
        pane.menuAtCursor();
    }
    // a place's own menu, at x, y of item
    function placeMenu(pane: var, place: var, item: Item, x: real, y: real, touch: bool): void {
        menu.openFor(actions.placeContext(pane, place), item, x, y, touch, false);
    }

    // ---- the prompts: along the foot, and the one before a delete ------------
    // "" | "delete" (asked over the panes, DeletePrompt.qml) | "empty" (the
    // trash, held) | "notrash" (a volume refused the trash: delete instead,
    // held) | "run" (an executable)
    property string asking: ""
    property var askPaths: []
    // what a delete would take, for its question: [{ name, dir }], and where
    property var askRows: []
    property string askWhere: ""
    property var askSum: null
    property int askTicket: 0
    function ask(what: string, paths: var): void {
        askPaths = paths ?? [];
        if ((what === "delete" || what === "notrash" || what === "run") && askPaths.length === 0)
            return;
        if (what === "delete") {
            askRows = askPaths.map(p => {
                const r = here.rowOf(p);
                return {
                    name: r?.name ?? p.slice(p.lastIndexOf("/") + 1),
                    dir: !!r?.dir
                };
            });
            const dirs = askPaths.map(p => Files.dirOf(p));
            askWhere = here.inTrash ? "in the trash" : dirs.every(d => d === dirs[0]) ? "in " + here.shortDir(dirs[0]) : "";
        }
        asking = what;
        askSum = null;
        if (askTicket !== 0)
            Files.ops.stop(askTicket);
        askTicket = 0;
        if (what === "delete" || what === "notrash")
            askTicket = Files.ops.measure(askPaths);
        if (what === "run")
            runKey.forceActiveFocus();
        else if (what === "delete")
            deletePrompt.takeKeys();
        else
            deleteHold.forceActiveFocus();
        Sounds.play("tick");
    }
    function askRun(path: string): void {
        ask("run", [path]);
    }
    function unask(): void {
        if (askTicket !== 0)
            Files.ops.stop(askTicket);
        askTicket = 0;
        asking = "";
        here.focusView();
    }
    Connections {
        target: Files.ops

        function onMeasured(ticket: int, sum: var): void {
            if (ticket !== root.askTicket)
                return;
            root.askSum = sum;
            if (sum.done)
                root.askTicket = 0;
        }
    }
    Connections {
        target: Files

        // asked to open again while open: the pane keys go to goes there
        function onStartPathChanged(): void {
            if (Files.startPath === "")
                return;
            root.use(root.activeSide);
            root.here.go(Files.startPath, false, Files.startOn);
            Files.startOn = "";
            Files.startPath = "";
        }
        function onTrashRefused(paths: var, id: int): void {
            if (!FilePicker.trashJobs.includes(id))
                root.ask("notrash", paths);
        }
    }

    // ---- panels over the panes ------------------------------------------------
    property bool legendOpen: false
    property bool jobsOpen: false
    // the sheet laid over the panes: "" | "settings" (FilesSettings.qml) |
    // "station" (StationEditor.qml)
    property string sheet: ""
    // the station's places, over the panes; `naming` the one whose name is
    // wanted
    property string stationNaming: ""
    function editStation(naming: string): void {
        Sounds.play("tick");
        // (the plus again puts it away)
        const again = sheet === "station" && naming === "";
        stationNaming = "";
        stationNaming = naming;
        sheet = again ? "" : "station";
    }
    // (a moment later: the panes are switched on again first)
    onSheetChanged: if (sheet === "")
        Qt.callLater(() => here.focusView())
    onLegendOpenChanged: if (legendOpen)
        legend.forceActiveFocus()
    else
        here.focusView()
    onJobsOpenChanged: if (jobsOpen)
        jobs.forceActiveFocus()
    else
        here.focusView()
    function showProps(paths: var): void {
        props.show(paths);
    }
    function openWith(path: string): void {
        chooser.show(path, false);
    }

    // ---- places (FilesPlaces.qml) ------------------------------------------
    // (FileActions' menu of a place asks the window for these)
    function goPlace(place: var, pane: var): void {
        placesList.goPlace(place, pane);
    }
    function unmount(place: var, eject: bool): void {
        placesList.unmount(place, eject);
    }

    // what comes back with the window after a restart (AppWindow.shows):
    // the folder and the row of each pane, and which has the keys (the
    // sorts and the like are in files.json). Not the terminal: its shell
    // went with the old one.
    function leaves(): var {
        return {
            side: activeSide,
            panes: panes.map(p => ({
                        path: p.path,
                        at: p.currentPath,
                        // (its folder's filter: what a search of the folders
                        // under it, or inside files, found is not looked
                        // for again)
                        search: p.finding || p.inside ? "" : p.search
                    }))
        };
    }
    function takes(c: var): void {
        for (const [i, p] of panes.entries()) {
            const to = String(c.panes?.[i]?.path ?? "");
            if (to === "trash:" || (to.startsWith("/") && FileFacts.exists(to)))
                p.go(to, true, String(c.panes[i].at ?? ""));
            else
                continue;
            p.search = String(c.panes[i].search ?? "");
        }
        // (gone since: not an empty pane on nothing)
        for (const p of panes)
            if (p.path !== "trash:" && !FileFacts.exists(p.path))
                p.go(Files.home, false, "");
        activeSide = c.side === 1 ? 1 : 0;
        use(activeSide);
        here.focusView();
    }

    Component.onCompleted: {
        // as it was left, unless asked for somewhere
        leftPane.recall(Files.view.panes?.[0]);
        rightPane.recall(Files.view.panes?.[1]);
        if (Files.startPath !== "")
            leftPane.go(Files.startPath, false, Files.startOn);
        else if (/^(\/|~)/.test(Config.files.startIn))
            leftPane.go(Config.files.startIn, true, "");
        Files.startOn = "";
        Files.startPath = "";
        leftPane.focusView();
        Files.pane = root;
    }
    Component.onDestruction: if (Files.pane === root)
        Files.pane = null

    Item {
        id: body

        anchors.fill: parent
        Keys.onPressed: event => {
            const k = event.key;
            // a prompt open: its keys only, and Tab stays in it
            if (root.asking !== "") {
                if (k === Qt.Key_Escape || k === Qt.Key_N)
                    root.unask();
                else if (root.asking === "delete")
                    // (its own keys, once it has them back)
                    deletePrompt.takeKeys();
                else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
                    const keys = [cancelKey, deleteHold, runKey, runTermKey, runEditKey].filter(b => b.visible);
                    const at = keys.findIndex(b => b.activeFocus);
                    keys[(at + (k === Qt.Key_Tab ? 1 : keys.length - 1)) % keys.length].forceActiveFocus();
                }
                event.accepted = true;
                return;
            }
            if (k === Qt.Key_Escape) {
                // (a pane has backed out of its own things already)
                if (root.legendOpen)
                    root.legendOpen = false;
                else if (root.jobsOpen)
                    root.jobsOpen = false;
                else if (root.sheet !== "")
                    root.sheet = "";
                else
                    root.here.focusView();
            } else if ((event.modifiers & Qt.ControlModifier) && (k === Qt.Key_W || k === Qt.Key_Q))
                root.dismissed();
            else if (k === Qt.Key_F1)
                root.legendOpen = !root.legendOpen;
            else if (k === Qt.Key_Tab || k === Qt.Key_Backtab)
                root.swap();
            else
                return;
            event.accepted = true;
        }

        // ---- header ------------------------------------------------------
        // the editor's own (PaneHeader): the core and the menu key at the
        // left, the menu bar sliding out beside it, the name at the right
        // over the job line (what is running and how far, or what is on the
        // clipboard, or how the last job went), all amber while a job runs.
        // All the window does is in the menus; the keys here are only for
        // the job: stop it, take it back, the list of jobs.
        PaneHeader {
            id: header

            readonly property var job: Files.ops.active
            readonly property bool busy: job.id !== undefined

            x: root.margin
            y: root.margin
            width: parent.width - root.margin * 2
            height: implicitHeight
            keyName: "filesMenuKey"
            title: "FUEL HANDLING"
            tone: busy ? Colours.hazard : Colours.coolant
            // whichever is further on: many small files or one big one
            progress: !busy || !(job.bytesTotal > 0 || job.itemsTotal > 1) ? -1 : Math.max(job.bytesTotal > 0 ? job.bytesDone / job.bytesTotal : 0, job.itemsTotal > 0 ? job.itemsDone / job.itemsTotal : 0)
            line: {
                const j = header.job;
                if (header.busy) {
                    if (j.state === "waiting")
                        return j.words + " · waiting for an answer";
                    let s = j.words + (j.state === "cancelling" ? " · stopping" : "");
                    if (j.itemsTotal > 1)
                        s += " · " + j.itemsDone + " of " + j.itemsTotal;
                    if (j.bytesTotal > 0)
                        s += " · " + root.here.size(j.bytesDone) + " of " + root.here.size(j.bytesTotal);
                    if (j.current && j.itemsTotal > 1)
                        s += " · " + j.current;
                    if (Files.ops.pending > 0)
                        s += " · " + Files.ops.pending + " waiting";
                    return s;
                }
                if (Files.clip.paths.length > 0)
                    return Files.clip.paths.length + (Files.clip.cut ? " CUT" : " COPIED") + " · CTRL+V TO PLACE";
                const last = Files.ops.log[0];
                if (last)
                    return last.words + (last.cancelled ? " · cancelled" : last.failures.length > 0 ? " · " + last.failures.length + " failed" : " · done");
                return "";
            }
            // a job done and nothing wrong with it: said, without the lamp
            quiet: !busy && Files.clip.paths.length === 0 && !(Files.ops.log[0]?.failures.length > 0) && !Files.ops.log[0]?.cancelled
            keys: [
                SetButton {
                    visible: header.busy
                    glyph: "cancel"
                    text: root.slim ? "" : "CANCEL"
                    implicitWidth: root.slim ? Tokens.t(40) : Math.max(Tokens.t(64), (contentItem.children[0]?.implicitWidth ?? 0) + Tokens.t(22))
                    tip: header.busy ? (header.job.current || header.job.words) : ""
                    implicitHeight: Tokens.t(30)
                    tone: Colours.hazard
                    onClicked: {
                        Files.ops.cancel(header.job.id);
                        root.here.focusView();
                    }
                },
                SetButton {
                    visible: !header.busy && Files.ops.undoWords !== ""
                    glyph: "undo"
                    text: root.slim ? "" : "UNDO"
                    implicitWidth: root.slim ? Tokens.t(40) : Math.max(Tokens.t(64), (contentItem.children[0]?.implicitWidth ?? 0) + Tokens.t(22))
                    implicitHeight: Tokens.t(30)
                    tip: Files.ops.undoWords + " (Ctrl+Z)"
                    onClicked: {
                        Files.undo();
                        root.here.focusView();
                    }
                },
                SetButton {
                    visible: Files.ops.log.length > 0
                    glyph: "list"
                    tip: "The jobs: what was copied, moved and deleted"
                    text: root.slim ? "" : "JOBS"
                    implicitWidth: root.slim ? Tokens.t(40) : Math.max(Tokens.t(64), (contentItem.children[0]?.implicitWidth ?? 0) + Tokens.t(22))
                    implicitHeight: Tokens.t(30)
                    tone: Files.ops.log.length > 0 && Files.ops.log[0].failures.length > 0 ? Colours.accent : Colours.coolant
                    onClicked: root.jobsOpen = !root.jobsOpen
                }
            ]

            FilesMenuBar {
                id: menuBar

                objectName: "filesMenuBar"
                width: implicitWidth
                actions: root.actions
                pane: root.here
                onTaken: root.menuOut = false
            }
        }

        // ---- places ------------------------------------------------------
        Rectangle {
            id: side

            x: root.margin
            y: header.y + header.height + Tokens.t(10)
            width: root.slim ? Tokens.t(46) : sideEdge.drawn
            height: parent.height - y - prompt.height - dock.height - root.margin
            color: Colours.display
            border.color: Colours.displayEdge
            border.width: 1

            FilesPlaces {
                id: placesList

                x: 1
                y: 1
                width: parent.width - 2
                height: parent.height - 2 - (deck.visible ? deck.height : 0) - (preview.visible ? preview.height : 0)
                win: root
                onHasKeysChanged: if (hasKeys)
                    root.inDock = false

                // the pointer coming in gives the places the keys (the
                // preview and the deck under them are looked at, and take
                // none)
                HoverFocus {
                    when: !root.held
                    onEntered: placesList.takeKeys()
                }
            }
            // the sample deck, under the places: a sound or a video under
            // the cursor (the places give it room, keeping a few rows)
            FilesDeck {
                id: deck

                x: 1
                y: parent.height - 1 - height
                width: parent.width - 2
                height: implicitHeight
                visible: !root.slim && deck.wanted && parent.height >= height + Tokens.t(120)
                pane: root.work
            }
            // the preview, over the deck: a picture or a video's poster
            // (the places keep a few rows; without room it is away, and
            // reads nothing)
            FilesPreview {
                id: preview

                x: 1
                y: parent.height - 1 - (deck.visible ? deck.height : 0) - height
                width: parent.width - 2
                height: implicitHeight
                visible: !root.slim && preview.wanted && parent.height >= height + (deck.visible ? deck.height : 0) + Tokens.t(120)
                pane: root.work
            }
            FocusEdge {
                objectName: "placesEdge"
                on: root.inPlaces
                tone: Colours.displayCoolant
            }
        }

        // its edge, to drag (not while it is icons). The panes keep some
        // 300 of text-sized room each
        SideEdge {
            id: sideEdge

            visible: !root.slim
            x: side.x + side.width
            y: side.y
            width: Tokens.t(12)
            height: side.height + dock.height
            kept: Files.view.side ?? 0
            room: Math.min(Tokens.t(480), root.width - root.margin * 2 - Tokens.t(620))
            onChosen: width => Files.keepSide(width)
        }

        // ---- the two directories -------------------------------------------
        Item {
            id: paneArea

            x: side.x + side.width + Tokens.t(12)
            y: side.y
            width: parent.width - x - root.margin
            height: side.height
        }
        FilePane {
            id: leftPane

            x: paneArea.x
            y: paneArea.y
            width: root.single ? paneArea.width : Math.round((paneArea.width - Tokens.t(8)) / 2)
            height: paneArea.height
            visible: !root.single || active
            enabled: root.sheet === ""
            z: active ? 1 : 0
            side: 0
            actions: actions
            win: root
            active: root.activeSide === 0
            lit: active && !root.inDock && !root.inPlaces
            onActivated: root.keysIn(0)
            onUsed: root.use(0)
            // (a place, a menu's row or a swipe took it there)
            onPathChanged: if (active)
                root.use(0)
        }
        FilePane {
            id: rightPane

            x: root.single ? paneArea.x : leftPane.x + leftPane.width + Tokens.t(8)
            y: paneArea.y
            width: root.single ? paneArea.width : paneArea.x + paneArea.width - x
            height: paneArea.height
            visible: !root.single || active
            enabled: root.sheet === ""
            z: active ? 1 : 0
            side: 1
            actions: actions
            win: root
            active: root.activeSide === 1
            lit: active && !root.inDock && !root.inPlaces
            onActivated: root.keysIn(1)
            onUsed: root.use(1)
            onPathChanged: if (active)
                root.use(1)
        }

        // PROPERTIES, over the pane keys are not in
        FileProps {
            id: props

            x: root.single ? paneArea.x : root.there.x
            y: paneArea.y
            width: root.single ? paneArea.width : root.there.width
            height: paneArea.height
            z: 5
            fmt: leftPane
            onClosed: root.here.focusView()
        }
        // the key legend
        FilesLegend {
            id: legend

            visible: root.legendOpen
            x: paneArea.x
            y: paneArea.y
            width: paneArea.width
            height: paneArea.height
            z: 6
            actions: actions
            onClosed: root.legendOpen = false
        }
        // the jobs that ended, and what each could not do
        FilesJobs {
            id: jobs

            visible: root.jobsOpen
            x: paneArea.x
            y: paneArea.y
            width: paneArea.width
            height: paneArea.height
            z: 6
            fmt: leftPane
            onClosed: root.jobsOpen = false
        }
        // the settings, or the station's places, over the panes
        Loader {
            x: paneArea.x
            y: paneArea.y
            width: paneArea.width
            height: paneArea.height
            z: 6
            active: root.sheet !== ""
            sourceComponent: root.sheet === "station" ? stationSheet : settingsSheet
            onLoaded: item.forceActiveFocus()
        }
        Component {
            id: settingsSheet

            FilesSettings {
                onClosed: root.sheet = ""
            }
        }
        Component {
            id: stationSheet

            StationEditor {
                win: root
                naming: root.stationNaming
                onClosed: root.sheet = ""
            }
        }
        // a name that is taken: asked over both panes
        ClashPrompt {
            id: clash

            x: paneArea.x
            y: paneArea.y
            width: paneArea.width
            height: paneArea.height
            z: 8
            fmt: leftPane
            onAnswered: root.here.focusView()
        }
        // before anything is deleted for good: asked over the whole window
        DeletePrompt {
            id: deletePrompt

            anchors.fill: parent
            z: 9
            open: root.asking === "delete"
            rows: root.askRows
            where: root.askWhere
            sum: root.askSum
            fmt: leftPane
            onCancelled: root.unask()
            onConfirmed: {
                if (root.here.inTrash)
                    Files.purge(root.askPaths);
                else
                    Files.remove(root.askPaths);
                root.unask();
            }
        }
        OpenWith {
            id: chooser

            x: paneArea.x
            y: paneArea.y
            width: paneArea.width
            height: paneArea.height
            z: 7
            onClosed: root.here.focusView()
        }

        // ---- the disks, beside the docked terminal --------------------------
        FilesStorage {
            x: side.x
            y: dock.y + Tokens.t(8)
            width: side.width
            height: Math.max(0, dock.height - Tokens.t(8))
            visible: !root.slim && height >= Tokens.t(90)
            pane: root.work
            busy: header.busy
        }

        // ---- the terminal, docked ------------------------------------------
        FilesTerminal {
            id: dock

            x: paneArea.x
            y: side.y + side.height
            width: paneArea.width
            height: implicitHeight
            directory: root.panes[root.usedSide].inTrash ? Files.home : root.panes[root.usedSide].path
            hovers: true
            held: root.held
            lit: root.inDock
            onHasKeysChanged: if (hasKeys)
                root.inDock = true
            // the directories keep a few rows at least
            maxHeight: Math.max(minHeight, parent.height - side.y - prompt.height - root.margin - Tokens.t(160))
            onOpenChanged: if (!open) {
                root.inDock = false;
                root.here.focusView();
            }
        }
        Shortcut {
            sequences: ["F4", "Ctrl+`"]
            onActivated: root.toggleTerminal()
        }

        // ---- the prompt: the trash emptied (held), or what to do with a program ----
        Item {
            id: prompt

            x: root.margin
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.margin
            width: parent.width - root.margin * 2
            height: !asked ? 0 : Math.max(Tokens.t(48), promptText.implicitHeight + Tokens.t(8))
            visible: asked
            clip: true

            // (a delete is asked over the panes, not here)
            readonly property bool asked: root.asking !== "" && root.asking !== "delete"
            readonly property bool holding: root.asking === "empty" || root.asking === "notrash"

            Column {
                id: promptText

                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - promptKeys.width - Tokens.t(16)
                spacing: Tokens.t(2)

                Txt {
                    width: parent.width
                    label: true
                    color: root.asking === "run" ? Colours.coolant : Colours.accent
                    font.pixelSize: Tokens.font.small
                    elide: Text.ElideRight
                    text: root.asking === "empty" ? "Empty the trash · cannot be undone" : root.asking === "notrash" ? "This volume has no trash · delete for good instead? · cannot be undone" : root.asking === "run" ? "A program · run it?" : ""
                }
                Txt {
                    width: parent.width
                    elide: Text.ElideMiddle
                    font.pixelSize: Tokens.font.small
                    text: {
                        if (root.asking === "empty")
                            return "Everything in it, on every drive that is mounted";
                        if (root.asking === "run")
                            return leftPane.shortDir(root.askPaths[0] ?? "");
                        const n = root.askPaths.length;
                        const what = n === 1 ? leftPane.shortDir(root.askPaths[0]) : n + " picked";
                        const s = root.askSum;
                        return what + "  ·  " + (s ? s.items + (s.items === 1 ? " item · " : " items · ") + leftPane.size(s.bytes) + (s.done ? "" : " · counting…") : "counting…");
                    }
                }
            }
            Row {
                id: promptKeys

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(10)

                SetButton {
                    id: runKey

                    visible: root.asking === "run"
                    implicitHeight: Tokens.t(34)
                    glyph: "play_arrow"
                    text: "RUN"
                    onClicked: {
                        Quickshell.execDetached({
                            command: [root.askPaths[0]],
                            workingDirectory: Files.dirOf(root.askPaths[0])
                        });
                        root.unask();
                    }
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
                SetButton {
                    id: runTermKey

                    visible: root.asking === "run"
                    implicitHeight: Tokens.t(34)
                    glyph: "terminal"
                    text: "IN A TERMINAL"
                    onClicked: {
                        const t = Config.launcher.terminal;
                        Quickshell.execDetached({
                            command: [...(t.length > 0 ? t : ["xdg-terminal-exec"]), root.askPaths[0]],
                            workingDirectory: Files.dirOf(root.askPaths[0])
                        });
                        root.unask();
                    }
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
                SetButton {
                    id: runEditKey

                    visible: root.asking === "run" && Config.editor.enabled
                    implicitHeight: Tokens.t(34)
                    glyph: "code"
                    text: "EDIT"
                    onClicked: {
                        Procedures.show(root.askPaths[0]);
                        root.unask();
                    }
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
                SetButton {
                    id: cancelKey

                    implicitHeight: Tokens.t(34)
                    text: "CANCEL  ESC"
                    onClicked: root.unask()
                    Keys.onReturnPressed: clicked()
                    Keys.onEnterPressed: clicked()
                }
                HoldButton {
                    id: deleteHold

                    visible: prompt.holding
                    implicitHeight: Tokens.t(44)
                    implicitWidth: Tokens.t(250)
                    accent: Colours.accent
                    label: root.asking === "empty" ? "EMPTY" : "DELETE"
                    detail: "FOR GOOD · HOLD (OR ENTER)"
                    icon: "delete_forever"
                    onActivated: {
                        if (root.asking === "empty")
                            Files.emptyTrash();
                        else
                            Files.remove(root.askPaths);
                        root.unask();
                    }
                }
            }
        }
    }
}
