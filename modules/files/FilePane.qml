// modules/files/FilePane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Qt.labs.folderlistmodel
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// One directory in the fuel handling window (FilesPane.qml has two): the
// path along the top, which can be typed into, and what is in the
// directory as a list (name, size, when changed) or a grid.
//
// Qt's FolderListModel reads the directory and watches it, so a copy or a
// trash shows without asking again; the pane keeps its own array of the
// rows it shows, made once per change, so that search can narrow it.
// Nothing here runs while the window is closed: the window, and so the
// model and its watch, is not made.
Item {
    id: pane

    // the pane keys go to; the other one is where F5/F6 copy and move to
    property bool active: false
    property string path: Files.home
    property bool showHidden: false
    property bool grid: false
    property string search: ""
    // "name" | "size" | "time" | "type"
    property string sortBy: "name"
    property bool reversed: false
    // the paths picked, as a set; `current` is the row the keys are on
    property var chosen: ({})
    property int current: 0
    readonly property var picked: {
        const p = Object.keys(chosen);
        if (p.length > 0)
            return p;
        const r = rows[current];
        return r ? [r.path] : [];
    }
    function focusView(): void {
        stack.forceActiveFocus();
    }

    // back and forward through where the pane has been
    property var back: []
    property var forward: []

    signal activated
    // the window's prompts: rename, new folder, delete for good; and
    // "terminal", the docked terminal up or down
    signal ask(string what)

    readonly property var rows: {
        const _ = rev;
        const out = [];
        const q = search.toLowerCase();
        for (let i = 0; i < model.count; i++) {
            const name = model.get(i, "fileName");
            if (q !== "" && !name.toLowerCase().includes(q))
                continue;
            out.push({
                name: name,
                path: model.get(i, "filePath"),
                dir: model.get(i, "fileIsDir"),
                size: model.get(i, "fileSize"),
                time: model.get(i, "fileModified"),
                suffix: model.get(i, "fileSuffix").toLowerCase()
            });
        }
        return out;
    }
    // bumped when the model changes, for `rows` to be made again
    property int rev: 0

    function url(p: string): string {
        return "file://" + p.split("/").map(encodeURIComponent).join("/");
    }
    function go(p: string, keepHistory: bool): void {
        p = p.replace(/^file:\/\//, "").replace(/^~(?=\/|$)/, Files.home);
        if (p.length > 1)
            p = p.replace(/\/+$/, "");
        if (p === "" || p === path)
            return;
        if (!keepHistory) {
            back = back.concat([path]).slice(-50);
            forward = [];
        }
        path = p;
        search = "";
        chosen = {};
        current = 0;
    }
    function up(): void {
        if (path !== "/")
            go(path.slice(0, path.lastIndexOf("/")) || "/", false);
    }
    function goBack(): void {
        if (back.length === 0)
            return;
        forward = [path].concat(forward);
        const p = back[back.length - 1];
        back = back.slice(0, -1);
        go(p, true);
    }
    function goForward(): void {
        if (forward.length === 0)
            return;
        back = back.concat([path]);
        const p = forward[0];
        forward = forward.slice(1);
        go(p, true);
    }
    function openRow(r: var): void {
        if (!r)
            return;
        if (r.dir)
            go(r.path, false);
        else
            Files.open(r.path);
    }
    // what is picked, in the text editor (Procedures): the files, or a
    // folder as the editor's project
    function edit(): void {
        const files = rows.filter(r => !r.dir && picked.includes(r.path));
        if (files.length > 0) {
            Procedures.show("");
            for (const r of files)
                Procedures.open(r.path, -1, 0);
        } else if (picked.length === 1)
            Procedures.show(picked[0]);
        else
            Procedures.show(path);
    }
    function toggle(p: string): void {
        const c = Object.assign({}, chosen);
        if (c[p])
            delete c[p];
        else
            c[p] = true;
        chosen = c;
    }
    function selectAll(): void {
        const c = {};
        for (const r of rows)
            c[r.path] = true;
        chosen = c;
    }
    // shift-click: from the current row to i
    function span(i: int): void {
        const c = Object.assign({}, chosen);
        const a = Math.min(i, current), b = Math.max(i, current);
        for (let k = a; k <= b; k++)
            c[rows[k].path] = true;
        chosen = c;
    }
    function setCurrent(i: int): void {
        current = Math.max(0, Math.min(rows.length - 1, i));
        stack.positionViewAtIndex(current, ListView.Contain);
    }
    function sortTo(k: string): void {
        if (sortBy === k)
            reversed = !reversed;
        else {
            sortBy = k;
            reversed = k !== "name";
        }
        Sounds.play("tick");
    }

    function size(n: real): string {
        const u = ["B", "K", "M", "G", "T"];
        let i = 0;
        while (n >= 1024 && i < u.length - 1) {
            n /= 1024;
            i++;
        }
        return (i === 0 ? n : n.toFixed(n < 10 ? 1 : 0)) + " " + u[i];
    }
    function when(d: var): string {
        if (!d)
            return "";
        const now = new Date();
        return d.toDateString() === now.toDateString() ? Qt.formatTime(d, "hh:mm") : d.getFullYear() === now.getFullYear() ? Qt.formatDate(d, "dd MMM") : Qt.formatDate(d, "dd MMM yyyy");
    }
    // a Material Symbols glyph for a row, from what its name ends in
    function glyph(r: var): string {
        if (r.dir)
            return "folder";
        const s = r.suffix;
        if (["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "tif", "tiff", "avif", "heic", "ico"].includes(s))
            return "image";
        if (["mp4", "mkv", "webm", "mov", "avi", "m4v"].includes(s))
            return "movie";
        if (["mp3", "flac", "ogg", "opus", "wav", "m4a", "aac"].includes(s))
            return "music_note";
        if (["zip", "tar", "gz", "xz", "zst", "bz2", "7z", "rar", "tgz"].includes(s))
            return "folder_zip";
        if (["pdf", "epub", "djvu"].includes(s))
            return "picture_as_pdf";
        if (["nix", "qml", "js", "ts", "py", "c", "cpp", "h", "hpp", "rs", "go", "sh", "lua", "java", "json", "toml", "yaml", "yml", "html", "css", "xml"].includes(s))
            return "code";
        if (["txt", "md", "org", "rst", "log", "conf", "ini", "csv"].includes(s))
            return "article";
        if (["iso", "img", "qcow2"].includes(s))
            return "album";
        if (["desktop", "appimage", "exe"].includes(s))
            return "terminal";
        return "draft";
    }

    function keys(event: var): void {
        const ctrl = event.modifiers & Qt.ControlModifier;
        const shift = event.modifiers & Qt.ShiftModifier;
        const alt = event.modifiers & Qt.AltModifier;
        const cols = grid ? Math.max(1, Math.floor(stack.width / gridView.cellWidth)) : 1;
        const k = event.key;
        let done = true;
        if (k === Qt.Key_Down || (k === Qt.Key_Right && grid && !alt) || (k === Qt.Key_Left && grid && !alt) || k === Qt.Key_Up && !alt) {
            const step = k === Qt.Key_Down ? cols : k === Qt.Key_Up ? -cols : k === Qt.Key_Right ? 1 : -1;
            const was = current;
            setCurrent(current + step);
            if (shift && rows[was]) {
                const c = Object.assign({}, chosen);
                c[rows[was].path] = true;
                if (rows[current])
                    c[rows[current].path] = true;
                chosen = c;
            }
        } else if (k === Qt.Key_PageDown)
            setCurrent(current + 10 * cols);
        else if (k === Qt.Key_PageUp)
            setCurrent(current - 10 * cols);
        else if (k === Qt.Key_Home)
            setCurrent(0);
        else if (k === Qt.Key_End)
            setCurrent(rows.length - 1);
        else if (k === Qt.Key_Return || k === Qt.Key_Enter)
            openRow(rows[current]);
        else if (k === Qt.Key_Backspace || (alt && k === Qt.Key_Up))
            up();
        else if (alt && k === Qt.Key_Left)
            goBack();
        else if (alt && k === Qt.Key_Right)
            goForward();
        else if (k === Qt.Key_Space && rows[current]) {
            toggle(rows[current].path);
            setCurrent(current + 1);
        } else if (ctrl && k === Qt.Key_A)
            selectAll();
        else if (ctrl && (k === Qt.Key_C || k === Qt.Key_X)) {
            Files.copy(picked, k === Qt.Key_X);
            Sounds.play("tick");
        } else if (ctrl && k === Qt.Key_V)
            Files.paste(path);
        else if (ctrl && k === Qt.Key_H) {
            showHidden = !showHidden;
            Sounds.play("tick");
        } else if (ctrl && k === Qt.Key_L)
            pathField.forceActiveFocus();
        else if (ctrl && k === Qt.Key_F)
            searchField.forceActiveFocus();
        else if (ctrl && !shift && k === Qt.Key_E)
            edit();
        else if (ctrl && shift && k === Qt.Key_T)
            Files.terminal(path);
        else if (ctrl && k === Qt.Key_T)
            ask("terminal");
        else if (ctrl && k === Qt.Key_G) {
            grid = !grid;
            Sounds.play("tick");
        } else if (ctrl && shift && k === Qt.Key_N)
            ask("mkdir");
        else if (k === Qt.Key_F2 && picked.length === 1)
            ask("rename");
        else if (k === Qt.Key_Delete && picked.length > 0) {
            if (shift)
                ask("delete");
            else
                Files.trash(picked);
        } else if (k === Qt.Key_Escape && (search !== "" || Object.keys(chosen).length > 0)) {
            search = "";
            chosen = {};
        } else if (!ctrl && !alt && event.text.length === 1 && event.text > " ") {
            // typing narrows the pane
            search = search + event.text;
            searchField.forceActiveFocus();
            searchField.cursorPosition = searchField.text.length;
        } else
            done = false;
        event.accepted = done;
    }

    FolderListModel {
        id: model

        folder: pane.url(pane.path)
        showHidden: pane.showHidden
        showDirsFirst: true
        showDotAndDotDot: false
        caseSensitive: false
        sortCaseSensitive: false
        sortField: pane.sortBy === "size" ? FolderListModel.Size : pane.sortBy === "time" ? FolderListModel.Time : pane.sortBy === "type" ? FolderListModel.Type : FolderListModel.Name
        sortReversed: pane.reversed
        onCountChanged: Qt.callLater(() => pane.rev++)
        onStatusChanged: if (status === FolderListModel.Ready)
            Qt.callLater(() => pane.rev++)
    }
    onRowsChanged: {
        if (current >= rows.length)
            current = Math.max(0, rows.length - 1);
        // what was picked and is gone (moved, trashed) is no longer picked
        const have = {};
        for (const r of rows)
            have[r.path] = true;
        const c = {};
        let dropped = false;
        for (const p in chosen)
            if (have[p])
                c[p] = true;
            else
                dropped = true;
        if (dropped)
            chosen = c;
    }

    // the frame: lit along the top while it is the pane keys go to
    Rectangle {
        anchors.fill: parent
        color: Colours.display
        border.color: pane.active ? Colours.alpha(Colours.coolant, 0.6) : Colours.displayEdge
        border.width: 1
    }
    Rectangle {
        width: parent.width
        height: Tokens.t(2)
        color: pane.active ? Colours.coolant : "transparent"
    }

    // ---- the path, and search ---------------------------------------------
    Row {
        id: bar

        x: Tokens.t(8)
        y: Tokens.t(8)
        width: parent.width - Tokens.t(16)
        spacing: Tokens.t(4)

        SetButton {
            glyph: "arrow_back"
            text: ""
            implicitWidth: Tokens.t(30)
            enabled: pane.back.length > 0
            onClicked: pane.goBack()
        }
        SetButton {
            glyph: "arrow_upward"
            text: ""
            implicitWidth: Tokens.t(30)
            enabled: pane.path !== "/"
            onClicked: pane.up()
        }
        SetField {
            id: pathField

            width: bar.width - x - searchField.width - bar.spacing
            value: pane.path
            onActiveFocusChanged: if (activeFocus)
                pane.activated()
            onPicked: t => {
                pane.go(t.trim(), false);
                stack.forceActiveFocus();
            }
            Keys.onReturnPressed: {
                pane.go(text.trim(), false);
                stack.forceActiveFocus();
            }
            Keys.onDownPressed: stack.forceActiveFocus()
        }
        SetField {
            id: searchField

            width: Math.round(bar.width * 0.28)
            scratch: true
            hint: "Search here"
            text: pane.search
            onTextChanged: if (pane.search !== text)
                pane.search = text
            onActiveFocusChanged: if (activeFocus)
                pane.activated()
            Keys.onDownPressed: stack.forceActiveFocus()
            Keys.onReturnPressed: stack.forceActiveFocus()
            Keys.onEscapePressed: {
                pane.search = "";
                stack.forceActiveFocus();
            }
        }
    }

    // ---- column heads (the list) ------------------------------------------
    Item {
        id: heads

        x: Tokens.t(1)
        y: bar.y + bar.height + Tokens.t(6)
        width: parent.width - Tokens.t(2)
        height: pane.grid ? 0 : Tokens.t(22)
        visible: !pane.grid

        component Head: Item {
            id: head

            required property string key
            required property string label
            property int align: Text.AlignLeft

            height: parent.height
            Txt {
                anchors.fill: parent
                anchors.leftMargin: Tokens.t(8)
                anchors.rightMargin: Tokens.t(8)
                horizontalAlignment: head.align
                label: true
                font.pixelSize: Tokens.font.tiny
                text: head.label + (pane.sortBy === head.key ? (pane.reversed ? " ▼" : " ▲") : "")
                color: pane.sortBy === head.key ? Colours.coolant : hm.containsMouse ? Colours.bright : Colours.displayLabel
            }
            MouseArea {
                id: hm

                anchors.fill: parent
                hoverEnabled: true
                onClicked: pane.sortTo(head.key)
            }
        }
        Head {
            key: "name"
            label: "Name"
            width: parent.width - sizeHead.width - timeHead.width
        }
        Head {
            id: sizeHead

            key: "size"
            label: "Size"
            x: parent.width - width - timeHead.width
            width: Tokens.t(80)
            align: Text.AlignRight
        }
        Head {
            id: timeHead

            key: "time"
            label: "Changed"
            x: parent.width - width
            width: Tokens.t(120)
            align: Text.AlignRight
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.displayEdge
        }
    }

    // ---- the directory ---------------------------------------------------
    // a row's look and its mouse, the same for the list and the grid
    component Hit: MouseArea {
        id: hit

        required property int index
        required property var modelData

        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        drag.target: ghost
        drag.threshold: Tokens.t(8)
        onPressed: mouse => {
            pane.activated();
            stack.forceActiveFocus();
            if (mouse.modifiers & Qt.ControlModifier)
                pane.toggle(modelData.path);
            else if (mouse.modifiers & Qt.ShiftModifier)
                pane.span(index);
            else if (!pane.chosen[modelData.path])
                pane.chosen = {};
            pane.current = index;
            // the ghost under the pointer, ready to be dragged
            const p = mapToItem(pane, mouse.x, mouse.y);
            ghost.x = p.x - ghost.width / 2;
            ghost.y = p.y - ghost.height / 2;
            ghost.paths = pane.picked;
        }
        onDoubleClicked: pane.openRow(modelData)
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton && modelData.dir)
                Files.terminal(modelData.path);
        }
        drag.onActiveChanged: if (drag.active && ghost.paths.length > 0)
            pane.dragOn = true
        onReleased: mouse => {
            if (!pane.dragOn)
                return;
            ghost.move = (mouse.modifiers & Qt.ShiftModifier) !== 0;
            ghost.Drag.drop();
            pane.dragOn = false;
        }
    }

    Item {
        id: stack

        x: Tokens.t(1)
        y: heads.y + heads.height
        width: parent.width - Tokens.t(2)
        height: parent.height - y - foot.height - Tokens.t(1)
        clip: true
        focus: pane.active
        Keys.onPressed: event => pane.keys(event)
        onActiveFocusChanged: if (activeFocus)
            pane.activated()

        function positionViewAtIndex(i: int, mode: int): void {
            (pane.grid ? gridView : listView).positionViewAtIndex(i, mode);
        }

        ListView {
            id: listView

            Coast {
                target: listView
            }

            anchors.fill: parent
            visible: !pane.grid
            model: pane.grid ? [] : pane.rows
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: pane.current
            T.ScrollBar.vertical: T.ScrollBar {
                width: Tokens.t(6)
                contentItem: Rectangle {
                    color: Colours.edgeStrong
                }
            }

            delegate: Item {
                id: row

                required property var modelData
                required property int index
                readonly property bool isChosen: pane.chosen[modelData.path] === true
                readonly property bool isCut: Files.clip.cut && Files.clip.paths.includes(modelData.path)

                width: ListView.view.width
                height: Tokens.t(26)

                Rectangle {
                    anchors.fill: parent
                    color: row.isChosen ? Colours.alpha(Colours.coolant, 0.18) : rowHit.containsMouse ? Colours.surface1 : row.index % 2 ? Colours.alpha(Colours.surface0, 0.5) : "transparent"
                }
                Rectangle {
                    visible: row.index === pane.current && pane.active
                    anchors.fill: parent
                    color: "transparent"
                    border.color: Colours.coolant
                    border.width: 1
                }
                Icon {
                    x: Tokens.t(8)
                    anchors.verticalCenter: parent.verticalCenter
                    size: 16
                    fill: row.modelData.dir ? 1 : 0
                    text: pane.glyph(row.modelData)
                    color: row.modelData.dir ? Colours.hazard : Colours.displayLabel
                    opacity: row.isCut ? 0.4 : 1
                }
                Txt {
                    x: Tokens.t(32)
                    width: parent.width - x - Tokens.t(210)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.name
                    elide: Text.ElideMiddle
                    color: row.modelData.name.startsWith(".") ? Colours.displayLabel : Colours.displayText
                    font.pixelSize: Tokens.font.small
                    opacity: row.isCut ? 0.5 : 1
                }
                Txt {
                    x: parent.width - Tokens.t(200) - Tokens.t(8)
                    width: Tokens.t(80)
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: row.modelData.dir ? "—" : pane.size(row.modelData.size)
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.small
                }
                Txt {
                    x: parent.width - Tokens.t(120) - Tokens.t(8)
                    width: Tokens.t(120)
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: pane.when(row.modelData.time)
                    color: Colours.displayLabel
                    font.pixelSize: Tokens.font.small
                }
                Hit {
                    id: rowHit

                    anchors.fill: parent
                    index: row.index
                    modelData: row.modelData
                }
            }
        }

        GridView {
            id: gridView

            Coast {
                target: gridView
            }

            anchors.fill: parent
            anchors.margins: Tokens.t(4)
            visible: pane.grid
            model: pane.grid ? pane.rows : []
            boundsBehavior: Flickable.StopAtBounds
            cellWidth: Tokens.t(96)
            cellHeight: Tokens.t(84)
            currentIndex: pane.current
            T.ScrollBar.vertical: T.ScrollBar {
                width: Tokens.t(6)
                contentItem: Rectangle {
                    color: Colours.edgeStrong
                }
            }

            delegate: Item {
                id: cell

                required property var modelData
                required property int index
                readonly property bool isChosen: pane.chosen[modelData.path] === true
                readonly property bool isCut: Files.clip.cut && Files.clip.paths.includes(modelData.path)

                width: GridView.view.cellWidth
                height: GridView.view.cellHeight

                CutBox {
                    anchors.fill: parent
                    anchors.margins: Tokens.t(3)
                    tl: Tokens.t(5)
                    br: Tokens.t(5)
                    color: cell.isChosen ? Colours.alpha(Colours.coolant, 0.18) : cellHit.containsMouse ? Colours.surface1 : "transparent"
                    borderColor: cell.index === pane.current && pane.active ? Colours.coolant : "transparent"
                }
                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Tokens.t(10)
                    size: 34
                    fill: cell.modelData.dir ? 1 : 0
                    text: pane.glyph(cell.modelData)
                    color: cell.modelData.dir ? Colours.hazard : Colours.displayLabel
                    opacity: cell.isCut ? 0.4 : 1
                }
                Txt {
                    x: Tokens.t(6)
                    y: parent.height - height - Tokens.t(6)
                    width: parent.width - Tokens.t(12)
                    height: Tokens.t(30)
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignTop
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: cell.modelData.name
                    color: Colours.displayText
                    font.pixelSize: Tokens.font.tiny
                    opacity: cell.isCut ? 0.5 : 1
                }
                Hit {
                    id: cellHit

                    anchors.fill: parent
                    index: cell.index
                    modelData: cell.modelData
                }
            }
        }

        Txt {
            anchors.centerIn: parent
            visible: pane.rows.length === 0
            label: true
            color: Colours.displayLabel
            text: model.status === FolderListModel.Loading ? "Reading" : pane.search !== "" ? "Nothing matches" : "Empty"
        }

        // a drop from the other pane lands here: copied, or moved with Shift
        DropArea {
            anchors.fill: parent
            keys: ["crit-files"]
            onEntered: drag => {
                if (drag.source?.from === pane)
                    drag.accepted = false;
            }
            onDropped: drop => {
                const src = drop.source;
                if (!src || src.from === pane)
                    return;
                // onto a directory: into it
                const over = (pane.grid ? gridView : listView).itemAt(drop.x + (pane.grid ? gridView.contentX - Tokens.t(4) : listView.contentX), drop.y + (pane.grid ? gridView.contentY - Tokens.t(4) : listView.contentY));
                const dest = over && over.modelData?.dir && !src.paths.includes(over.modelData.path) ? over.modelData.path : pane.path;
                Files.transfer(src.paths, dest, src.move);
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

    // what a drag carries: the picked paths, under the pointer. A row's
    // MouseArea moves it; it is a drag (for the other pane's DropArea) from
    // when that MouseArea's drag starts until the button is let go.
    property bool dragOn: false
    Item {
        id: ghost

        property var paths: []
        // Shift held as it was let go: move, not copy
        property bool move: false
        readonly property Item from: pane

        z: 10
        width: Tokens.t(200)
        height: Tokens.t(26)
        visible: pane.dragOn
        Drag.active: pane.dragOn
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

    // ---- the foot: what is here and what is picked -------------------------
    Item {
        id: foot

        anchors.bottom: parent.bottom
        x: Tokens.t(8)
        width: parent.width - Tokens.t(16)
        height: Tokens.t(24)

        Txt {
            anchors.verticalCenter: parent.verticalCenter
            label: true
            font.pixelSize: Tokens.font.tiny
            color: Colours.displayLabel
            text: {
                const n = Object.keys(pane.chosen).length;
                const parts = [pane.rows.length + " items"];
                if (n > 0)
                    parts.push(n + " picked");
                if (pane.showHidden)
                    parts.push("hidden shown");
                return parts.join("  ·  ");
            }
        }
    }
}
