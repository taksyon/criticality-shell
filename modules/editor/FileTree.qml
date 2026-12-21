// modules/editor/FileTree.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import Qt.labs.folderlistmodel
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The editor's file tree: the project folder (Procedures.root) down the
// left, folders opened in place. Fuel handling's own ways with files
// (services/Files): its jobs rename, make, trash and delete, its clipboard
// copies and moves, and a drag carries the same `crit-files` it does, so
// files go between this tree and Fuel handling's panes either way.
//
// Each open folder is read and watched by a FolderListModel of its own
// (made while it is open, and only then); the rows are those, flattened
// with their depth, made again whenever one changes.
//
// Keys: arrows (Right opens a folder, Left shuts it or goes to its
// parent), Enter opens a file or a folder, Space picks, F2 renames, Ctrl+N
// a new file and Ctrl+Shift+N a new folder (in the folder the keys are on),
// Delete to the trash and Shift+Delete for good (held), Ctrl+C/X/V, Ctrl+H
// dot files, Ctrl+L the path. The others go on to the editor.
FocusScope {
    id: tree

    required property Item pane
    property string root: Files.home
    property bool showHidden: Config.editor.hidden
    readonly property var ignore: Config.editor.ignore
    // the folders open, as a set of paths
    property var expanded: ({})
    // the paths picked, as a set; `current` is the row the keys are on
    property var chosen: ({})
    property int current: 0
    // the file in the editor, lit in the tree
    property string active: ""
    // the files with unsaved edits, as a set
    property var dirty: ({})
    readonly property var picked: {
        const p = Object.keys(chosen);
        if (p.length > 0)
            return p;
        const r = rows[current];
        return r ? [r.path] : [];
    }
    // where a new file or folder goes: the folder the keys are on, or the
    // folder of the file they are on
    readonly property string here: {
        const r = rows[current];
        return !r ? root : r.dir ? r.path : r.path.slice(0, r.path.lastIndexOf("/")) || "/";
    }

    signal openFile(string path)
    // the editor's prompts: "rename", "newfile", "mkdir", "delete"
    signal ask(string what, var paths)

    function focusView(): void {
        view.forceActiveFocus();
    }
    function url(p: string): string {
        return "file://" + p.split("/").map(encodeURIComponent).join("/");
    }
    function base(p: string): string {
        return p.slice(p.lastIndexOf("/") + 1);
    }

    // ---- the folders read ----------------------------------------------------
    // the root, and every open folder whose folders above are open too
    readonly property var dirs: {
        const out = [root];
        const keys = Object.keys(expanded).filter(d => d !== root && d.startsWith(root === "/" ? "/" : root + "/")).sort();
        for (const d of keys) {
            const up = d.slice(0, d.lastIndexOf("/")) || "/";
            if (up === root || out.includes(up))
                out.push(d);
        }
        return out;
    }
    property var models: ({})
    // bumped when a folder's contents change, for the rows to be made again
    property int rev: 0
    function bump(): void {
        Qt.callLater(() => tree.rev++);
    }

    Instantiator {
        model: tree.dirs

        delegate: FolderListModel {
            required property string modelData
            readonly property string dir: modelData

            folder: tree.url(modelData)
            showHidden: tree.showHidden
            showDirsFirst: true
            showDotAndDotDot: false
            caseSensitive: false
            sortCaseSensitive: false
            onCountChanged: tree.bump()
            onStatusChanged: tree.bump()
        }
        onObjectAdded: (index, object) => {
            const m = Object.assign({}, tree.models);
            m[object.dir] = object;
            tree.models = m;
            tree.bump();
        }
        onObjectRemoved: (index, object) => {
            const m = Object.assign({}, tree.models);
            if (m[object.dir] === object)
                delete m[object.dir];
            tree.models = m;
            tree.bump();
        }
    }

    readonly property var rows: {
        const _ = rev;
        const out = [];
        const walk = (dir, depth) => {
            const m = models[dir];
            if (!m)
                return;
            for (let i = 0; i < m.count; i++) {
                const name = m.get(i, "fileName");
                if (ignore.includes(name))
                    continue;
                const path = m.get(i, "filePath");
                const isDir = m.get(i, "fileIsDir");
                const open = isDir && expanded[path] === true;
                out.push({
                    name: name,
                    path: path,
                    dir: isDir,
                    depth: depth,
                    open: open,
                    suffix: m.get(i, "fileSuffix").toLowerCase()
                });
                if (open && depth < 40)
                    walk(path, depth + 1);
            }
        };
        walk(root, 0);
        return out;
    }
    readonly property bool reading: {
        const _ = rev;
        const m = models[root];
        return !m || m.status === FolderListModel.Loading;
    }

    // a path to show once its row is there
    property string revealing: ""
    onRowsChanged: {
        if (current >= rows.length)
            current = Math.max(0, rows.length - 1);
        if (revealing !== "") {
            const i = rows.findIndex(r => r.path === revealing);
            if (i >= 0) {
                revealing = "";
                setCurrent(i);
            }
        }
        // what was picked and is gone is no longer picked
        const have = {};
        for (const r of rows)
            have[r.path] = true;
        let dropped = false;
        const c = {};
        for (const p in chosen)
            if (have[p])
                c[p] = true;
            else
                dropped = true;
        if (dropped)
            chosen = c;
    }
    onRootChanged: {
        chosen = {};
        current = 0;
        revealing = "";
    }

    // the folders down to `path` opened, and its row made the current one
    function reveal(path: string): void {
        if (!path || !path.startsWith(root === "/" ? "/" : root + "/"))
            return;
        const e = Object.assign({}, expanded);
        let d = path.slice(0, path.lastIndexOf("/"));
        while (d.length > root.length) {
            e[d] = true;
            d = d.slice(0, d.lastIndexOf("/"));
        }
        expanded = e;
        const i = rows.findIndex(r => r.path === path);
        if (i >= 0)
            setCurrent(i);
        else
            revealing = path;
    }
    function toggleDir(path: string): void {
        const e = Object.assign({}, expanded);
        if (e[path])
            delete e[path];
        else
            e[path] = true;
        expanded = e;
        Sounds.play("tick");
    }
    function setCurrent(i: int): void {
        current = Math.max(0, Math.min(rows.length - 1, i));
        view.positionViewAtIndex(current, ListView.Contain);
    }
    function toggle(p: string): void {
        const c = Object.assign({}, chosen);
        if (c[p])
            delete c[p];
        else
            c[p] = true;
        chosen = c;
    }
    function span(i: int): void {
        const c = Object.assign({}, chosen);
        for (let k = Math.min(i, current); k <= Math.max(i, current); k++)
            c[rows[k].path] = true;
        chosen = c;
    }
    function openRow(r: var): void {
        if (!r)
            return;
        if (r.dir)
            toggleDir(r.path);
        else
            openFile(r.path);
    }
    function up(): void {
        if (root !== "/") {
            Procedures.root = root.slice(0, root.lastIndexOf("/")) || "/";
            Procedures.rootChosen = true;
        }
    }

    function keys(e: var): bool {
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        const alt = (e.modifiers & Qt.AltModifier) !== 0;
        const k = e.key;
        const r = rows[current];
        if (alt)
            return false;
        if (k === Qt.Key_Down || k === Qt.Key_Up) {
            const was = current;
            setCurrent(current + (k === Qt.Key_Down ? 1 : -1));
            if (shift && rows[was]) {
                const c = Object.assign({}, chosen);
                c[rows[was].path] = true;
                c[rows[current].path] = true;
                chosen = c;
            }
        } else if (k === Qt.Key_PageDown && !ctrl)
            setCurrent(current + Math.max(1, Math.floor(view.height / Tokens.t(26)) - 1));
        else if (k === Qt.Key_PageUp && !ctrl)
            setCurrent(current - Math.max(1, Math.floor(view.height / Tokens.t(26)) - 1));
        else if (k === Qt.Key_Home && !ctrl)
            setCurrent(0);
        else if (k === Qt.Key_End && !ctrl)
            setCurrent(rows.length - 1);
        else if (k === Qt.Key_Right && !ctrl) {
            if (r?.dir && !r.open)
                toggleDir(r.path);
            else if (r?.dir)
                setCurrent(current + 1);
        } else if (k === Qt.Key_Left && !ctrl) {
            if (r?.dir && r.open)
                toggleDir(r.path);
            else if (r && r.depth > 0) {
                const up = r.path.slice(0, r.path.lastIndexOf("/"));
                setCurrent(rows.findIndex(x => x.path === up));
            }
        } else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !ctrl)
            openRow(r);
        else if (k === Qt.Key_Space && !ctrl && r) {
            toggle(r.path);
            setCurrent(current + 1);
        } else if (k === Qt.Key_F2 && picked.length === 1)
            ask("rename", picked);
        else if (ctrl && shift && k === Qt.Key_N)
            ask("mkdir", [here]);
        else if (ctrl && k === Qt.Key_N)
            ask("newfile", [here]);
        else if (k === Qt.Key_Delete && picked.length > 0) {
            if (shift)
                ask("delete", picked);
            else
                Files.trash(picked);
        } else if (ctrl && !shift && (k === Qt.Key_C || k === Qt.Key_X) && picked.length > 0) {
            Files.copy(picked, k === Qt.Key_X);
            Sounds.play("tick");
        } else if (ctrl && !shift && k === Qt.Key_V)
            Files.paste(here);
        else if (ctrl && !shift && k === Qt.Key_H) {
            showHidden = !showHidden;
            Sounds.play("tick");
        } else if (ctrl && !shift && k === Qt.Key_L) {
            pathField.text = root;
            pathField.visible = true;
            pathField.forceActiveFocus();
            pathField.selectAll();
        } else if (k === Qt.Key_Escape && Object.keys(chosen).length > 0)
            chosen = {};
        else
            return false;
        return true;
    }

    // ---- the head: the folder's name, up a level ---------------------------
    Item {
        id: head

        width: parent.width
        height: Math.max(Tokens.t(30), rootName.implicitHeight + Tokens.t(8))

        Icon {
            id: rootGlyph

            x: Tokens.t(6)
            anchors.verticalCenter: parent.verticalCenter
            text: "folder_open"
            fill: 1
            size: Tokens.ti(15)
            color: Colours.hazard
        }
        Txt {
            id: rootName

            visible: !pathField.visible
            anchors.left: rootGlyph.right
            anchors.leftMargin: Tokens.t(6)
            anchors.right: upKey.left
            anchors.rightMargin: Tokens.t(6)
            anchors.verticalCenter: parent.verticalCenter
            text: tree.root === "/" ? "/" : tree.base(tree.root)
            elide: Text.ElideMiddle
            font.pixelSize: Tokens.font.small
            font.weight: Font.Bold
            color: Colours.bright
        }
        MouseArea {
            anchors.fill: rootName
            visible: rootName.visible
            onDoubleClicked: {
                pathField.text = tree.root;
                pathField.visible = true;
                pathField.forceActiveFocus();
                pathField.selectAll();
            }
        }
        SetField {
            id: pathField

            visible: false
            anchors.left: rootGlyph.right
            anchors.leftMargin: Tokens.t(6)
            anchors.right: upKey.left
            anchors.rightMargin: Tokens.t(6)
            anchors.verticalCenter: parent.verticalCenter
            scratch: true
            hint: "A folder"
            function go(): void {
                const p = Procedures.expand(text);
                visible = false;
                if (p)
                    Procedures.open(p, -1, 0);
                tree.focusView();
            }

            onActiveFocusChanged: if (!activeFocus)
                visible = false
            Keys.onReturnPressed: go()
            Keys.onEnterPressed: go()
            Keys.onEscapePressed: {
                visible = false;
                tree.focusView();
            }
        }
        SetButton {
            id: upKey

            anchors.right: parent.right
            anchors.rightMargin: Tokens.t(4)
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: Tokens.t(30)
            glyph: "arrow_upward"
            text: ""
            tip: "Up a folder"
            enabled: tree.root !== "/"
            onClicked: {
                tree.up();
                tree.focusView();
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.displayEdge
        }
    }

    // ---- the rows ------------------------------------------------------------
    // a drag: the picked paths, under the pointer, from when a row's drag
    // starts until the button is let go (FilePane's way, its keys too)
    property bool dragOn: false

    ListView {
        id: view

        y: head.height
        width: parent.width
        height: parent.height - y
        clip: true
        model: tree.rows
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: tree.current
        highlightFollowsCurrentItem: false
        Keys.onPressed: event => {
            if (tree.keys(event) || tree.pane.commonKeys(event))
                event.accepted = true;
        }
        T.ScrollBar.vertical: T.ScrollBar {
            visible: size < 1
            width: Tokens.t(6)
            contentItem: Rectangle {
                implicitWidth: Tokens.t(6)
                color: Colours.edgeStrong
            }
        }

        Coast {
            target: view
        }

        delegate: Item {
            id: row

            required property var modelData
            required property int index
            readonly property bool isChosen: tree.chosen[modelData.path] === true
            readonly property bool isActive: modelData.path === tree.active
            readonly property bool isCut: Files.clip.cut && Files.clip.paths.includes(modelData.path)

            width: ListView.view.width
            height: Math.max(Tokens.t(26), label.implicitHeight + Tokens.t(6))

            Rectangle {
                anchors.fill: parent
                color: row.isChosen ? Colours.alpha(Colours.coolant, 0.2) : row.isActive ? Colours.alpha(Colours.coolant, 0.1) : hit.containsMouse ? Colours.surface1 : "transparent"
            }
            Rectangle {
                visible: row.index === tree.current && view.activeFocus
                anchors.fill: parent
                color: "transparent"
                border.color: Colours.coolant
                border.width: 1
            }
            // the depth, as faint guides
            Repeater {
                model: row.modelData.depth

                Rectangle {
                    required property int index

                    x: Tokens.t(14) * index + Tokens.t(13)
                    width: 1
                    height: row.height
                    color: Colours.alpha(Colours.displayEdge, 0.8)
                }
            }
            Icon {
                id: chevron

                x: Tokens.t(14) * row.modelData.depth + Tokens.t(4)
                anchors.verticalCenter: parent.verticalCenter
                visible: row.modelData.dir
                text: row.modelData.open ? "expand_more" : "chevron_right"
                size: Tokens.ti(14)
                color: Colours.displayLabel
            }
            Icon {
                id: glyph

                x: Tokens.t(14) * row.modelData.depth + Tokens.t(22)
                anchors.verticalCenter: parent.verticalCenter
                text: Files.glyph(row.modelData.suffix, row.modelData.dir, row.modelData.open)
                fill: row.modelData.dir ? 1 : 0
                size: Tokens.ti(15)
                color: row.modelData.dir ? Colours.hazard : row.isActive ? Colours.coolant : Colours.displayLabel
                opacity: row.isCut ? 0.4 : 1
            }
            Txt {
                id: label

                anchors.left: glyph.right
                anchors.leftMargin: Tokens.t(6)
                anchors.right: dot.left
                anchors.rightMargin: Tokens.t(4)
                anchors.verticalCenter: parent.verticalCenter
                text: row.modelData.name
                elide: Text.ElideMiddle
                font.pixelSize: Tokens.font.small
                color: row.isActive ? Colours.bright : row.modelData.name.startsWith(".") ? Colours.displayLabel : Colours.displayText
                opacity: row.isCut ? 0.5 : 1
            }
            // unsaved in the editor
            Rectangle {
                id: dot

                anchors.right: parent.right
                anchors.rightMargin: Tokens.t(10)
                anchors.verticalCenter: parent.verticalCenter
                width: tree.dirty[row.modelData.path] ? Tokens.t(7) : 0
                height: width
                radius: width / 2
                color: Colours.peach
            }

            MouseArea {
                id: hit

                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                drag.target: ghost
                drag.threshold: Tokens.t(8)
                onPressed: mouse => {
                    view.forceActiveFocus();
                    if (mouse.button === Qt.MiddleButton)
                        return;
                    if (mouse.modifiers & Qt.ControlModifier)
                        tree.toggle(row.modelData.path);
                    else if (mouse.modifiers & Qt.ShiftModifier)
                        tree.span(row.index);
                    else if (!tree.chosen[row.modelData.path])
                        tree.chosen = {};
                    tree.current = row.index;
                    const p = mapToItem(tree, mouse.x, mouse.y);
                    ghost.x = p.x - ghost.width / 2;
                    ghost.y = p.y - ghost.height / 2;
                    ghost.paths = tree.picked;
                }
                onClicked: mouse => {
                    if (mouse.button === Qt.MiddleButton) {
                        if (row.modelData.dir)
                            Files.terminal(row.modelData.path);
                        return;
                    }
                    if (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))
                        return;
                    tree.openRow(row.modelData);
                }
                drag.onActiveChanged: if (drag.active && ghost.paths.length > 0)
                    tree.dragOn = true
                onReleased: mouse => {
                    if (!tree.dragOn)
                        return;
                    ghost.move = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                    ghost.Drag.drop();
                    tree.dragOn = false;
                }
            }
            // a drop on a folder: into it
            DropArea {
                anchors.fill: parent
                enabled: row.modelData.dir
                keys: ["crit-files"]
                onEntered: drag => {
                    if ((drag.source?.paths ?? []).includes(row.modelData.path))
                        drag.accepted = false;
                }
                onDropped: drop => {
                    const src = drop.source;
                    if (!src)
                        return;
                    Files.transfer(src.paths, row.modelData.path, src.move);
                    Sounds.play("drop");
                    drop.accept(Qt.CopyAction);
                }
                Rectangle {
                    anchors.fill: parent
                    visible: parent.containsDrag
                    color: Colours.alpha(Colours.coolant, 0.08)
                    border.color: Colours.coolant
                    border.width: 1
                }
            }
        }

        // from elsewhere (Fuel handling) onto the empty part: the root
        DropArea {
            y: view.contentHeight - view.contentY
            width: view.width
            height: Math.max(0, view.height - y)
            keys: ["crit-files"]
            onEntered: drag => {
                if (drag.source?.from === tree)
                    drag.accepted = false;
            }
            onDropped: drop => {
                const src = drop.source;
                if (!src || src.from === tree)
                    return;
                Files.transfer(src.paths, tree.root, src.move);
                Sounds.play("drop");
                drop.accept(Qt.CopyAction);
            }
        }

        Txt {
            anchors.centerIn: parent
            visible: tree.rows.length === 0
            label: true
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
            text: tree.reading ? "Reading" : "Empty"
        }
    }

    Item {
        id: ghost

        property var paths: []
        property bool move: false
        readonly property Item from: tree

        z: 10
        width: Tokens.t(200)
        height: Tokens.t(26)
        visible: tree.dragOn
        Drag.active: tree.dragOn
        Drag.keys: ["crit-files"]
        Drag.hotSpot.x: width / 2
        Drag.hotSpot.y: height / 2

        CutBox {
            anchors.fill: parent
            tl: Tokens.t(5)
            br: Tokens.t(5)
            color: Colours.alpha(Colours.crust, 0.9)
            borderColor: Colours.coolant
        }
        Txt {
            anchors.centerIn: parent
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.coolant
            text: (ghost.paths.length === 1 ? "1 item" : ghost.paths.length + " items") + " · Shift moves"
        }
    }
}
