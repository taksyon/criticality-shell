// modules/files/FilesPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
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
//   - Two DIRECTORIES side by side (FilePane.qml): Tab goes from one to
//     the other; drag between them to copy (Shift to move), or F5 to copy
//     and F6 to move what is picked to the other.
//   - The header is the editor's: the core, the menu key sliding the menu
//     bar out (FilesMenuBar.qml), the title. The KEYS at the right act on
//     what is picked in the pane keys go to, and the line under them is
//     the job running: how far it is, and a key to stop it.
// Everything it can do is in FileActions.qml's table, which the keys, the
// right-click menu (FilesMenu.qml), the menu bar, the buttons and the key
// legend (F1) read. The plain keys, in a pane: arrows, Enter to open, Backspace or
// Alt+Up to go up, Alt+Left/Right back and forward, Space to pick, Shift
// with the arrows for a range, Ctrl+A all, Ctrl+I the others, Ctrl+C/X/V,
// Ctrl+Shift+C the path, F2 rename, Ctrl+N a new file, Ctrl+Shift+N a new
// folder, Delete to the trash, Shift+Delete for good (held), Ctrl+Z undo,
// Ctrl+H hidden files, Ctrl+G grid, Ctrl+L the path, Ctrl+F or just typing
// to search, Ctrl+Shift+F to search the folders under this one, Shift+Enter
// to choose what opens a file, Alt+Enter its properties, Ctrl+E (or EDIT)
// the picked files in the text editor (Procedures), Menu or Shift+F10 the
// menu. With files.vimKeys on, vim's keys too (h j k l, gg, G, /, yy, dd, p,
// v, r, a, A, D, u, m...), and typing no longer searches.
// Escape backs out of whatever is open, then of the search, then of the
// selection; it never closes the window. Ctrl+W or Ctrl+Q (q in vim mode)
// does.
// The TERMINAL docks under the directories (FilesTerminal.qml): F4, Ctrl+`
// bring it up and put it away from anywhere in the window (Ctrl+T too,
// from the panes); it follows the pane keys go to. Ctrl+Shift+T (or a middle click on a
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
    readonly property alias menu: menu
    readonly property alias actions: actions
    // the menu bar is out, beside the header's menu key
    property bool menuOut: false
    readonly property alias placesView: placesList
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
        here.focusView();
    }
    function toggleTerminal(): void {
        dock.open = !dock.open;
    }
    function menuAtCursor(pane: var): void {
        pane.menuAtCursor();
    }
    // a place's own menu, at x, y of item
    function placeMenu(pane: var, place: var, item: Item, x: real, y: real, touch: bool): void {
        menu.openFor(actions.placeContext(pane, place), item, x, y, touch, false);
    }
    // where a pane has been, newest first
    function historyMenu(pane: var, item: Item): void {
        const list = pane.back.slice().reverse().slice(0, 14).map((p, i) => ({
                    text: pane.shortDir(p),
                    glyph: "history",
                    where: [],
                    run: c => {
                        // back that many steps
                        for (let k = 0; k <= i; k++)
                            pane.goBack();
                    }
                }));
        if (list.length > 0)
            menu.openItems(list, pane, item, 0, item.height);
    }

    // ---- the prompt along the foot ------------------------------------------
    // "" | "delete" (held) | "empty" (the trash, held) | "notrash" (a volume
    // refused the trash: delete instead, held) | "run" (an executable)
    property string asking: ""
    property var askPaths: []
    property var askSum: null
    property int askTicket: 0
    function ask(what: string, paths: var): void {
        askPaths = paths ?? [];
        if ((what === "delete" || what === "notrash" || what === "run") && askPaths.length === 0)
            return;
        asking = what;
        askSum = null;
        if (askTicket !== 0)
            Files.ops.stop(askTicket);
        askTicket = 0;
        if (what === "delete" || what === "notrash")
            askTicket = Files.ops.measure(askPaths);
        if (what === "run")
            runKey.forceActiveFocus();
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
            root.here.go(Files.startPath, false, "");
            Files.startPath = "";
        }
        function onTrashRefused(paths: var): void {
            root.ask("notrash", paths);
        }
    }

    // ---- panels over the panes ------------------------------------------------
    property bool legendOpen: false
    property bool jobsOpen: false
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
        chooser.show(path);
    }

    // ---- places ---------------------------------------------------------------
    // what is in the trash, for the count beside Spent fuel (read off the
    // GUI thread again after each job)
    DirModel {
        id: trashCount

        path: "trash:"
        showHidden: true
    }
    Connections {
        target: Files

        function onFinished(words: string, cmd: var, code: int): void {
            trashCount.refresh();
        }
    }
    // an unmounted volume clicked in the places: go there once it mounts
    property string mountWanted: ""
    Connections {
        target: Drives

        function onDrivesChanged(): void {
            if (root.mountWanted === "")
                return;
            for (const d of Drives.drives)
                for (const v of d.volumes)
                    if (v.device === root.mountWanted && v.mountPoints.length > 0) {
                        root.mountWanted = "";
                        root.here.go(v.mountPoints[0], false, "");
                        root.here.focusView();
                        return;
                    }
        }
    }
    function goPlace(place: var, pane: var): void {
        if (place.volume && !place.path) {
            mountWanted = place.volume.device;
            Drives.mount(place.volume, false);
            Sounds.play("tick");
            return;
        }
        pane.go(place.path, false, "");
        pane.focusView();
        Sounds.play("tick");
    }
    // a volume out: the panes leave it first (a folder being shown keeps
    // nothing open, but the docked terminal's shell sitting in it would)
    function unmount(place: var, eject: bool): void {
        for (const p of panes)
            if (place.path && (p.path === place.path || p.path.startsWith(place.path + "/")))
                p.go(Files.home, false, "");
        if (eject && place.drive)
            Drives.eject(place.drive);
        else
            Drives.unmount(place.volume);
        Sounds.play("tick");
    }
    // the places: [{ name, path, icon }], headed by kind
    readonly property var places: {
        const out = [
            {
                head: "Station"
            },
            {
                name: "Home",
                path: Files.home,
                icon: "home"
            },
            {
                name: "Root",
                path: "/",
                icon: "storage"
            },
            {
                name: "Spent fuel",
                path: "trash:",
                icon: "delete"
            }
        ].concat(Files.xdg);
        // every volume on a drive udisks lists (USB sticks and disks), the
        // unmounted ones too: a click on one mounts it and goes there
        const vols = [];
        for (const d of Drives.drives)
            for (const v of d.volumes) {
                for (const m of v.mountPoints)
                    vols.push({
                        name: v.label || Files.base(m) || m,
                        path: m,
                        icon: "usb",
                        volume: v,
                        drive: d
                    });
                if (v.mountPoints.length === 0 && v.mountable)
                    vols.push({
                        name: Drives.volumeName(v),
                        path: "",
                        icon: "usb_off",
                        volume: v,
                        drive: d
                    });
            }
        if (vols.length > 0)
            out.push({
                head: "Casks"
            }, ...vols);
        if (Files.bookmarks.length > 0)
            out.push({
                head: "Marked"
            }, ...Files.bookmarks);
        const recent = (Files.view.recent ?? []).filter(p => !Files.xdg.some(x => x.path === p) && !Files.bookmarks.some(b => b.path === p));
        if (recent.length > 0)
            out.push({
                head: "Recent"
            }, ...recent.map(p => ({
                        name: Files.base(p) || "/",
                        path: p,
                        icon: "history"
                    })));
        return out;
    }

    Component.onCompleted: {
        // as it was left, unless asked for somewhere
        leftPane.recall(Files.view.panes?.[0]);
        rightPane.recall(Files.view.panes?.[1]);
        if (Files.startPath !== "")
            leftPane.go(Files.startPath, false, "");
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
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: strip.y + strip.height

            readonly property var job: Files.ops.active
            readonly property bool busy: job.id !== undefined
            // the top line: the core, the menu key and its bar, the
            // title, the keys
            readonly property real lineHeight: Math.max(Tokens.t(44), tools.height, titles.implicitHeight)
            // the menu bar is out and won't fit beside the keys and the
            // title (a narrow window): they step aside for it (all they
            // do is in its menus)
            readonly property bool crowded: root.menuOut && bar.x - Tokens.t(10) - tools.width - menuSlot.x - Tokens.t(130) < menuBar.implicitWidth

            CoreView {
                id: core

                width: Tokens.t(40)
                height: width
                y: Math.round((header.lineHeight - height) / 2)
                activity: Plant.activity
                scram: Plant.overTemp
                showGlow: false
            }
            Key {
                id: menuKey

                objectName: "filesMenuKey"
                x: core.width + Tokens.t(10)
                y: Math.round((header.lineHeight - height) / 2)
                width: Tokens.t(34)
                icon: "menu"
                iconSize: 18
                latch: true
                lit: root.menuOut
                lamp: Colours.coolant
                onClicked: {
                    root.menuOut = !root.menuOut;
                    if (!root.menuOut)
                        menuBar.dismissAll();
                }
            }
            // the menu bar, sliding out to the right of the key (the
            // title gives way to it, down to t(120), or all the way with
            // the keys when crowded)
            Item {
                id: menuSlot

                x: menuKey.x + menuKey.width + Tokens.t(6)
                y: Math.round((header.lineHeight - height) / 2)
                width: root.menuOut ? Math.max(0, Math.min(menuBar.implicitWidth, header.crowded ? bar.x - x - Tokens.t(10) : tools.x - x - Tokens.t(130))) : 0
                height: menuBar.implicitHeight
                clip: true
                visible: width > 0

                Behavior on width {
                    NumberAnimation {
                        duration: Tokens.anim.normal
                        easing.type: Easing.OutCubic
                    }
                }

                FilesMenuBar {
                    id: menuBar

                    objectName: "filesMenuBar"
                    width: implicitWidth
                    actions: root.actions
                    pane: root.here
                    onTaken: root.menuOut = false
                }
            }
            Column {
                id: titles

                x: menuSlot.x + menuSlot.width + Tokens.t(10)
                width: Math.max(0, tools.x - x - Tokens.t(16))
                visible: !header.crowded
                y: Math.round((header.lineHeight - implicitHeight) / 2)
                spacing: Tokens.t(4)

                Txt {
                    width: parent.width
                    text: "FUEL HANDLING"
                    elide: Text.ElideRight
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.trackingWide
                }
            }
            // the keys a finger wants; the rest are in the menus
            Row {
                id: tools

                x: bar.x - Tokens.t(10) - width
                y: Math.round((header.lineHeight - height) / 2)
                visible: !header.crowded
                spacing: Tokens.t(6)
                Tool {
                    act: "copy"
                    text: root.slim ? "" : "COPY"
                }
                Tool {
                    act: "cut"
                    text: root.slim ? "" : "CUT"
                }
                Tool {
                    act: "paste"
                    text: root.slim ? "" : "PASTE"
                }
                Tool {
                    act: "newFolder"
                    text: root.slim ? "" : "FOLDER"
                }
                Tool {
                    act: "trash"
                    text: root.slim ? "" : "TRASH"
                    tone: Colours.hazard
                    visible: !root.here.inTrash
                }
                Tool {
                    act: "restore"
                    text: root.slim ? "" : "RESTORE"
                    visible: root.here.inTrash
                }
                Tool {
                    act: "dock"
                    text: root.slim ? "" : "TERMINAL"
                }
            }
            Rectangle {
                id: bar

                x: parent.width - width
                width: Tokens.t(4)
                height: parent.height
                color: header.busy ? Colours.hazard : Colours.coolant
            }
            // the job strip: what is running and how far, or what is on
            // the clipboard, or what the last job can be taken back from
            // (as tall with its keys as without, so the header keeps
            // still as they come and go), the width of the window under
            // the title and the keys
            Item {
                id: strip

                y: header.lineHeight + Tokens.t(6)
                width: bar.x - Tokens.t(10)
                height: Math.max(status.implicitHeight, Tokens.t(26))

                Txt {
                    id: status

                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width - stripKeys.width - Tokens.t(10))
                    elide: Text.ElideMiddle
                    label: true
                    color: header.busy ? Colours.hazard : Colours.coolant
                    font.pixelSize: Tokens.font.tiny
                    text: {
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
                        return "IDLE";
                    }
                }
                Row {
                    id: stripKeys

                    x: status.width + Tokens.t(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.t(6)

                    SetButton {
                        visible: header.busy
                        glyph: "cancel"
                        text: "CANCEL"
                        tip: header.busy ? (header.job.current || header.job.words) : ""
                        implicitHeight: Tokens.t(26)
                        tone: Colours.hazard
                        onClicked: {
                            Files.ops.cancel(header.job.id);
                            root.here.focusView();
                        }
                    }
                    SetButton {
                        visible: !header.busy && Files.ops.undoWords !== ""
                        glyph: "undo"
                        text: "UNDO"
                        implicitHeight: Tokens.t(26)
                        tip: Files.ops.undoWords + " (Ctrl+Z)"
                        onClicked: {
                            Files.undo();
                            root.here.focusView();
                        }
                    }
                    SetButton {
                        visible: Files.ops.log.length > 0
                        glyph: "list"
                        text: "JOBS"
                        implicitHeight: Tokens.t(26)
                        tone: Files.ops.log.length > 0 && Files.ops.log[0].failures.length > 0 ? Colours.accent : Colours.coolant
                        onClicked: root.jobsOpen = !root.jobsOpen
                    }
                }
                // how far, under the words
                Rectangle {
                    visible: header.busy && (header.job.bytesTotal > 0 || header.job.itemsTotal > 1)
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: -Tokens.t(3)
                    width: parent.width
                    height: Tokens.t(2)
                    color: Colours.alpha(Colours.hazard, 0.25)

                    Rectangle {
                        height: parent.height
                        // whichever is further on: many small files
                        // or one big one
                        width: parent.width * Math.max(0, Math.min(1, Math.max(header.job.bytesTotal > 0 ? header.job.bytesDone / header.job.bytesTotal : 0, header.job.itemsTotal > 0 ? header.job.itemsDone / header.job.itemsTotal : 0)))
                        color: Colours.hazard
                    }
                }
            }
        }

        // ---- places ------------------------------------------------------
        Rectangle {
            id: side

            x: Tokens.t(20)
            y: header.y + header.height + Tokens.t(16)
            width: root.slim ? Tokens.t(46) : Tokens.t(190)
            height: parent.height - y - prompt.height - dock.height - Tokens.t(20)
            color: Colours.display
            border.color: Colours.displayEdge
            border.width: 1

            ListView {
                id: placesList

                Coast {
                    target: placesList
                }

                anchors.fill: parent
                anchors.margins: 1
                clip: true
                model: root.places
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: T.ScrollBar {
                    width: Tokens.t(6)
                    visible: size < 1
                    contentItem: Rectangle {
                        color: Colours.edgeStrong
                    }
                }

                delegate: Item {
                    id: place

                    required property var modelData
                    readonly property bool isHead: modelData.head !== undefined
                    readonly property bool isHere: !isHead && modelData.path !== "" && root.here.path === modelData.path
                    readonly property bool mounted: !!modelData.volume && modelData.path !== ""
                    readonly property string doing: modelData.volume ? (Drives.busy[modelData.volume.device] ?? "") : ""

                    width: ListView.view.width
                    height: isHead ? (root.slim ? Tokens.t(10) : Tokens.t(26)) : Tokens.t(32)

                    Rectangle {
                        anchors.fill: parent
                        visible: !place.isHead
                        color: place.isHere ? Colours.alpha(Colours.coolant, 0.14) : placeHit.containsMouse ? Colours.surface1 : "transparent"
                    }
                    Rectangle {
                        visible: place.isHere
                        width: 2
                        height: parent.height
                        color: Colours.coolant
                    }
                    Txt {
                        visible: place.isHead && !root.slim
                        x: Tokens.t(10)
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Tokens.t(4)
                        label: true
                        font.pixelSize: Tokens.font.tiny
                        color: Colours.displayLabel
                        text: place.modelData.head ?? ""
                    }
                    Rectangle {
                        visible: place.isHead && root.slim
                        anchors.centerIn: parent
                        width: parent.width - Tokens.t(16)
                        height: 1
                        color: Colours.displayEdge
                    }
                    Icon {
                        visible: !place.isHead
                        x: root.slim ? Math.round((parent.width - width) / 2) : Tokens.t(10)
                        anchors.verticalCenter: parent.verticalCenter
                        size: 16
                        text: place.modelData.icon ?? ""
                        color: place.isHere ? Colours.coolant : Colours.displayLabel
                    }
                    Txt {
                        visible: !place.isHead && !root.slim
                        x: Tokens.t(34)
                        width: parent.width - x - Tokens.t(8) - (ejectKey.visible ? ejectKey.width : 0) - (binCount.visible ? binCount.width + Tokens.t(6) : 0)
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        font.pixelSize: Tokens.font.small
                        color: Colours.displayText
                        text: place.modelData.name ?? ""
                    }
                    MouseArea {
                        id: placeHit

                        anchors.fill: parent
                        enabled: !place.isHead
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton)
                                root.placeMenu(root.here, place.modelData, place, mouse.x, mouse.y, false);
                            else
                                root.goPlace(place.modelData, root.here);
                        }
                        onPressAndHold: mouse => root.placeMenu(root.here, place.modelData, place, mouse.x, mouse.y, true)
                    }
                    // how much is in the trash
                    Txt {
                        id: binCount

                        visible: place.modelData.path === "trash:" && !root.slim && trashCount.count > 0
                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.t(10)
                        anchors.verticalCenter: parent.verticalCenter
                        text: trashCount.count
                        font.pixelSize: Tokens.font.tiny
                        color: Colours.displayLabel
                    }
                    // a mounted volume: out with it
                    MouseArea {
                        id: ejectKey

                        visible: place.mounted && !root.slim
                        anchors.right: parent.right
                        width: Tokens.t(34)
                        height: parent.height
                        hoverEnabled: true
                        onClicked: root.unmount(place.modelData, false)

                        Icon {
                            anchors.centerIn: parent
                            size: 16
                            text: place.doing !== "" ? "progress_activity" : "eject"
                            color: parent.containsMouse ? Colours.hazard : Colours.displayLabel

                            RotationAnimation on rotation {
                                running: place.doing !== "" && ejectKey.visible
                                loops: Animation.Infinite
                                from: 0
                                to: 360
                                duration: 900
                            }
                        }
                    }
                    // a drop on a place: into it
                    DropArea {
                        anchors.fill: parent
                        enabled: !place.isHead && !!place.modelData.path
                        keys: ["crit-files"]
                        onDropped: drop => {
                            const src = drop.source;
                            if (!src || !place.modelData.path)
                                return;
                            if (place.modelData.path === "trash:")
                                Files.trash(src.paths);
                            else
                                Files.transfer(src.paths, place.modelData.path, src.move);
                            Sounds.play("drop");
                            drop.accept(Qt.CopyAction);
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: parent.containsDrag
                            color: "transparent"
                            border.color: Colours.coolant
                            border.width: 1
                        }
                    }
                }
            }
        }

        // ---- the two directories -------------------------------------------
        Item {
            id: paneArea

            x: side.x + side.width + Tokens.t(12)
            y: side.y
            width: parent.width - x - Tokens.t(20)
            height: side.height
        }
        FilePane {
            id: leftPane

            x: paneArea.x
            y: paneArea.y
            width: root.single ? paneArea.width : Math.round((paneArea.width - Tokens.t(8)) / 2)
            height: paneArea.height
            visible: !root.single || active
            z: active ? 1 : 0
            side: 0
            actions: actions
            win: root
            active: root.activeSide === 0
            onActivated: root.activeSide = 0
        }
        FilePane {
            id: rightPane

            x: root.single ? paneArea.x : leftPane.x + leftPane.width + Tokens.t(8)
            y: paneArea.y
            width: root.single ? paneArea.width : paneArea.x + paneArea.width - x
            height: paneArea.height
            visible: !root.single || active
            z: active ? 1 : 0
            side: 1
            actions: actions
            win: root
            active: root.activeSide === 1
            onActivated: root.activeSide = 1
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
        Rectangle {
            id: legend

            visible: root.legendOpen
            x: paneArea.x
            y: paneArea.y
            width: paneArea.width
            height: paneArea.height
            z: 6
            color: Colours.base
            border.width: 1
            border.color: Colours.coolant
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape || event.key === Qt.Key_F1 || event.text === "?" || event.key === Qt.Key_Q) {
                    root.legendOpen = false;
                    event.accepted = true;
                } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
                    legendFlick.contentY = Math.min(Math.max(0, legendFlick.contentHeight - legendFlick.height), legendFlick.contentY + Tokens.t(60));
                    event.accepted = true;
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
                    legendFlick.contentY = Math.max(0, legendFlick.contentY - Tokens.t(60));
                    event.accepted = true;
                } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
                    event.accepted = true;
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }
            Txt {
                id: legendHead

                x: Tokens.t(16)
                y: Tokens.t(12)
                text: "KEYS" + (actions.vim ? " · VIM KEYS ON" : "") + " · ESC CLOSES"
                label: true
                color: Colours.coolant
                font.pixelSize: Tokens.font.small
            }
            Flickable {
                id: legendFlick

                x: Tokens.t(16)
                y: legendHead.y + legendHead.height + Tokens.t(10)
                width: parent.width - Tokens.t(32)
                height: parent.height - y - Tokens.t(12)
                clip: true
                contentHeight: legendFlow.height
                boundsBehavior: Flickable.StopAtBounds

                Coast {
                    target: legendFlick
                }
                T.ScrollBar.vertical: T.ScrollBar {
                    width: Tokens.t(10)
                    visible: size < 1
                    contentItem: Rectangle {
                        implicitWidth: Tokens.t(6)
                        color: Colours.edgeStrong
                    }
                }
                Flow {
                    id: legendFlow

                    // the keys' column, wide enough for "Backspace · Alt+Up"
                    // at any text size
                    readonly property real keyW: Math.round(Tokens.font.tiny * 15)
                    readonly property int columns: Math.max(1, Math.floor(legendFlick.width / (keyW + Tokens.font.small * 14)))
                    readonly property real colW: Math.floor((legendFlick.width - Tokens.t(12)) / columns)

                    width: legendFlick.width
                    flow: Flow.LeftToRight

                    Repeater {
                        model: actions.legend

                        Item {
                            id: lrow

                            required property var modelData
                            readonly property bool isHead: modelData.head !== undefined

                            width: isHead ? legendFlow.width : legendFlow.colW
                            height: isHead ? Tokens.t(30) : Math.max(Tokens.t(24), ltext.implicitHeight + Tokens.t(6))

                            Txt {
                                visible: lrow.isHead
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: Tokens.t(4)
                                text: lrow.modelData.head ?? ""
                                label: true
                                font.pixelSize: Tokens.font.tiny
                                color: Colours.hazard
                            }
                            Txt {
                                id: lkey

                                visible: !lrow.isHead
                                width: legendFlow.keyW - Tokens.t(8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: (lrow.modelData.vim ? lrow.modelData.vim + (lrow.modelData.key ? "   " : "") : "") + (lrow.modelData.key ?? "")
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.tiny
                                color: Colours.coolant
                                elide: Text.ElideRight
                            }
                            Txt {
                                id: ltext

                                visible: !lrow.isHead
                                x: legendFlow.keyW
                                width: parent.width - x - Tokens.t(8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: lrow.modelData.text ?? ""
                                font.pixelSize: Tokens.font.small
                                color: Colours.text
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
        }
        // the jobs that ended, and what each could not do
        Rectangle {
            id: jobs

            visible: root.jobsOpen
            x: paneArea.x
            y: paneArea.y
            width: paneArea.width
            height: paneArea.height
            z: 6
            color: Colours.base
            border.width: 1
            border.color: Colours.coolant
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape || event.key === Qt.Key_Q)
                    root.jobsOpen = false;
                event.accepted = true;
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }
            Txt {
                id: jobsHead

                x: Tokens.t(16)
                y: Tokens.t(14)
                text: "JOBS · NEWEST FIRST · ESC CLOSES"
                label: true
                color: Colours.coolant
                font.pixelSize: Tokens.font.small
            }
            SetButton {
                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(16)
                y: Tokens.t(8)
                text: "CLEAR"
                onClicked: {
                    Files.ops.clearLog();
                    root.jobsOpen = false;
                }
            }
            ListView {
                id: jobsList

                x: Tokens.t(16)
                y: jobsHead.y + jobsHead.height + Tokens.t(14)
                width: parent.width - Tokens.t(32)
                height: parent.height - y - Tokens.t(12)
                clip: true
                model: Files.ops.log
                spacing: Tokens.t(8)
                boundsBehavior: Flickable.StopAtBounds

                Coast {
                    target: jobsList
                }
                T.ScrollBar.vertical: T.ScrollBar {
                    width: Tokens.t(10)
                    visible: size < 1
                    contentItem: Rectangle {
                        implicitWidth: Tokens.t(6)
                        color: Colours.edgeStrong
                    }
                }
                delegate: Column {
                    id: jrow

                    required property var modelData
                    readonly property bool bad: modelData.failures.length > 0

                    width: ListView.view.width - Tokens.t(12)
                    spacing: Tokens.t(2)

                    Txt {
                        width: parent.width
                        text: Qt.formatTime(jrow.modelData.at, "hh:mm:ss") + "  " + jrow.modelData.words + (jrow.modelData.cancelled ? " · cancelled" : jrow.bad ? " · " + jrow.modelData.failures.length + " failed" : " · done")
                        color: jrow.bad ? Colours.accent : jrow.modelData.cancelled ? Colours.hazard : Colours.text
                        font.pixelSize: Tokens.font.small
                        elide: Text.ElideMiddle
                    }
                    Repeater {
                        model: jrow.modelData.failures.slice(0, 40)

                        Txt {
                            required property var modelData

                            x: Tokens.t(16)
                            width: jrow.width - x
                            text: leftPane.shortDir(modelData.path) + "  ·  " + modelData.error
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                            wrapMode: Text.WrapAnywhere
                        }
                    }
                    Txt {
                        visible: jrow.modelData.failures.length > 40
                        x: Tokens.t(16)
                        text: "and " + (jrow.modelData.failures.length - 40) + " more"
                        color: Colours.label
                        font.pixelSize: Tokens.font.tiny
                    }
                }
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
            pane: root.here
            busy: header.busy
        }

        // ---- the terminal, docked ------------------------------------------
        FilesTerminal {
            id: dock

            x: paneArea.x
            y: side.y + side.height
            width: paneArea.width
            height: implicitHeight
            directory: root.here.inTrash ? Files.home : root.here.path
            // the directories keep a few rows at least
            maxHeight: Math.max(minHeight, parent.height - side.y - prompt.height - Tokens.t(20) - Tokens.t(160))
            onOpenChanged: if (!open)
                root.here.focusView()
        }
        Shortcut {
            sequences: ["F4", "Ctrl+`"]
            onActivated: root.toggleTerminal()
        }

        // ---- the prompt: a delete to hold, or what to do with a program ------
        Item {
            id: prompt

            x: Tokens.t(20)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: root.asking === "" ? 0 : Math.max(Tokens.t(48), promptText.implicitHeight + Tokens.t(8))
            visible: root.asking !== ""
            clip: true

            readonly property bool holding: root.asking === "delete" || root.asking === "empty" || root.asking === "notrash"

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
                    text: root.asking === "delete" ? "Delete for good · cannot be undone" : root.asking === "empty" ? "Empty the trash · cannot be undone" : root.asking === "notrash" ? "This volume has no trash · delete for good instead? · cannot be undone" : root.asking === "run" ? "A program · run it?" : ""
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
                        else if (root.here.inTrash && root.asking === "delete")
                            Files.purge(root.askPaths);
                        else
                            Files.remove(root.askPaths);
                        root.unask();
                    }
                }
            }
        }
    }

    component Tool: SetButton {
        required property string act
        readonly property var row: actions.byId(act)
        readonly property var ctx: actions.context(root.here, false)
        readonly property var bg: actions.context(root.here, true)
        readonly property var use: actions.offered(row, ctx) ? ctx : bg

        implicitHeight: Tokens.t(30)
        glyph: row.glyph
        // (a row offered nowhere in the menu, the docked
        // terminal, is a key and a button only)
        enabled: (row.where.length === 0 || actions.offered(row, use)) && actions.usable(row, use)
        tip: actions.keysOf(row)
        text: root.slim ? "" : row.text.toUpperCase()
        implicitWidth: root.slim ? Tokens.t(40) : Math.max(Tokens.t(64), (contentItem.children[0]?.implicitWidth ?? 0) + Tokens.t(22))
        onClicked: {
            row.run(use);
            if (root.asking === "" && root.here.editing === "")
                root.here.focusView();
        }
    }
}
