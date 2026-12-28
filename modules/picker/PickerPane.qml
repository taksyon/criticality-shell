// modules/picker/PickerPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.files
import qs.modules.settings

// What the file picker shows for a request (services/FilePick.qml): the
// file manager's own places, preview and directory (modules/files), and
// under them what is picked, or the name to save under, the kinds of file
// listed, and the key that takes it.
//   open, many   Enter or a double click takes the file; Space marks
//                several where several may be had
//   folder       the folder marked, or with none marked the one on show;
//                Enter goes into a folder, Ctrl+Enter takes it
//   save         the name (or a whole path) typed, Enter; the ending is
//                put back if it is left out (a file picked in the list keeps
//                the name it has), a file of that name is asked about, and
//                Ctrl+Shift+N makes a folder
// A path can be typed at the top in every mode (Ctrl+L), and the file
// manager's keys work, vim's too with files.vimKeys: the table is its own
// (FileActions.qml), less what changes files but for the trash
// (PickerTrash.qml). Escape backs out of what is
// open here and never closes the window: CANCEL and Ctrl+W do.
Item {
    id: root

    required property FilePick request

    readonly property bool saving: request.mode === "save"

    // ---- what FilePane asks of a picker -------------------------------------
    readonly property bool one: !request.many
    readonly property bool foldersOnly: request.mode === "folder"
    readonly property var kinds: {
        const k = request.filters[request.filter]?.kinds ?? [];
        return k.includes("*") ? [] : k;
    }
    function remember(what: var): void {
        // (its folder is the request's to remember, once it is answered)
        if (what.path === undefined)
            FilePicker.keepView(what);
    }
    // a file opened in the pane: that one, or all that are marked with it.
    // It is heard as it is handed over (a key has a click of its own).
    property bool heard: false
    function take(path: string): void {
        heard = true;
        if (saving)
            saveTo(path);
        else if (!one && pane.chosen[path])
            acceptPicked();
        else
            keeper.hand([path]);
    }

    // ---- what FileActions, FilePane and FilesPlaces ask of their window -----
    readonly property var here: pane
    readonly property var panes: [pane]
    readonly property alias menu: menu
    readonly property alias actions: actions
    readonly property alias preview: preview
    readonly property bool slim: width < Tokens.t(760)
    property bool legendOpen: false
    // the sheet laid over the directory: "" | "station"
    property string sheet: ""
    onSheetChanged: if (sheet === "")
        Qt.callLater(() => pane.focusView())
    // the station's places, over the directory; `naming` the one whose name is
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
    onLegendOpenChanged: if (legendOpen)
        legend.forceActiveFocus()
    else
        pane.focusView()

    function dismissed(): void {
        request.cancel();
    }
    function menuAtCursor(p: var): void {
        p.menuAtCursor();
    }
    function placeMenu(p: var, place: var, item: Item, x: real, y: real, touch: bool): void {
        menu.openFor(actions.placeContext(p, place), item, x, y, touch, false);
    }
    function goPlace(place: var, p: var): void {
        placesView.goPlace(place, p);
    }
    function unmount(place: var, eject: bool): void {
        placesView.unmount(place, eject);
    }
    // a recent file among the places: to it, or off the list ("" for all)
    function goFile(path: string): void {
        sheet = "";
        // (one the list would not show can't be picked in it)
        if (Files.base(path).startsWith("."))
            pane.showHidden = true;
        pane.go(Files.dirOf(path), false, path);
        pane.focusView();
    }
    function forgetFile(path: string): void {
        FilePicker.forget(request.caller, path);
    }
    PickerRecents {
        id: recents

        request: root.request
        pane: pane
    }
    // to the trash and back (PickerTrash.qml): out of what is picked at once
    readonly property bool mayUndo: keeper.mayUndo
    function trash(paths: var): void {
        if (paths.includes(clicked)) {
            clicked = "";
            lastClicked = "";
        }
        keeper.trash(paths);
    }
    function undo(): void {
        keeper.undo();
    }

    FileActions {
        id: actions

        win: root
        only: ["down", "up", "parent", "back", "forward", "first", "last", "halfDown", "halfUp", "path", "find", "findNext", "findPrev", "open", "copyPath", "newFolder", "trash", "undo", "toggle", "findTree", "sortName", "sortSize", "sortTime", "sortType", "sortReversed", "foldersFirst", "grid", "hidden", "refresh", "previewNext", "previewPrev", "mount", "unmount", "eject", "unmark", "mark", "toStation", "namePlace", "offStation", "forget", "forgetFile", "forgetFiles", "station", "menu", "legend", "close"].concat(root.one ? [] : ["range", "selectAll", "invert"])
    }
    FilesMenu {
        id: menu

        actions: actions
    }

    // ---- what is picked -----------------------------------------------------
    readonly property var picks: {
        // (read for the rows: they change under the marks)
        pane.model.revision;
        pane.count;
        if (saving)
            return [];
        const rows = (foldersOnly ? Object.keys(pane.chosen) : pane.picked).map(p => pane.rowOf(p)).filter(r => r && !r.broken && r.dir === foldersOnly && !Files.isLeaving(r.path));
        if (foldersOnly && rows.length === 0)
            return pane.model.status === "ready" ? [pane.path] : [];
        return rows.map(r => r.path);
    }
    readonly property string summary: {
        if (picks.length === 0)
            return foldersOnly ? "" : one ? "No file picked" : "No files picked";
        return picks.length === 1 ? pane.shortDir(picks[0]) : picks.length + (foldersOnly ? " folders" : " files");
    }

    function answer(paths: var, replace: bool): void {
        if (heard)
            Sounds.play(Sounds.pick("open-file", "tick"));
        request.take(paths, replace, request.choices.map((c, i) => [c.id, chosenValues[i]]));
    }
    // the key under it all, or Ctrl+Enter from anywhere
    function accept(): void {
        heard = false;
        acceptPicked();
    }
    function acceptPicked(): void {
        if (keeper.asking)
            return;
        if (saving)
            submit();
        else if (picks.length > 0)
            keeper.hand(one ? [picks[0]] : picks);
        else if (keeper.going(pane.currentPath))
            return;
        else if (pane.rowAt(pane.current)?.dir)
            // (a folder under the cursor, and files wanted: into it)
            pane.go(pane.currentPath, false, "");
    }

    // ---- the choices an app asked to have answered with it --------------------
    property var chosenValues: request.choices.map(c => c.value ?? (c.options.length > 0 ? c.options[0][0] : "false"))
    function choose(i: int, value: string): void {
        const v = chosenValues.slice();
        v[i] = value;
        chosenValues = v;
    }

    // ---- saving ---------------------------------------------------------------
    // why the name will not do, and the file asked about ("" for none)
    property string said: ""
    property string replacing: ""
    property var replacingFacts: null
    property string wanted: ""
    // the file clicked, whose name is in the field: it is saved over under
    // the name it has, spaces, ending and all ("" once the name is typed in)
    property string clicked: ""
    // the file clicked last: clicked again, folders between or not, it
    // leaves a name typed since
    property string lastClicked: ""
    // describe()'s tickets: of the path itself, then of the folder it is in
    property int fileTicket: 0
    property int dirTicket: 0

    // "." and ".." taken out of a whole path
    function plain(p: string): string {
        const out = [];
        for (const step of p.split("/"))
            if (step === "..")
                out.pop();
            else if (step !== "" && step !== ".")
                out.push(step);
        return "/" + out.join("/");
    }
    // the name with the ending it is to have
    function ended(name: string): string {
        const e = request.ending;
        if (e === "" || name.toLowerCase().endsWith("." + e.toLowerCase()))
            return name;
        return request.forced || !/[^.]\.[^.]+$/.test(name) && !name.startsWith(".") ? name.replace(/\.$/, "") + "." + e : name;
    }
    // where `text` saves to ("" for no name, one ending in / for a folder)
    function target(text: string): string {
        const t = text.trim().replace(/^file:\/\/(?=\/)/, "").replace(/^~(?=\/|$)/, Files.home);
        if (t === "")
            return "";
        const whole = plain(t.startsWith("/") ? t : pane.path + "/" + t);
        if (/(^|\/)\.{0,2}$/.test(t))
            return whole === "/" ? whole : whole + "/";
        return Files.dirOf(whole).replace(/\/$/, "") + "/" + ended(Files.base(whole));
    }
    function aim(): string {
        return clicked || target(nameField.text);
    }
    function submit(): void {
        heard = false;
        saveTo(aim());
    }
    function saveTo(to: string): void {
        replacing = "";
        wanted = "";
        if (to === "") {
            said = "Name it first";
            nameField.forceActiveFocus();
            return;
        }
        if (to.endsWith("/")) {
            goInto(to);
            return;
        }
        said = Files.nameFault(Files.base(to));
        if (said !== "" || keeper.going(to))
            return;
        wanted = to;
        dirTicket = 0;
        fileTicket = Files.ops.describe(to);
    }
    // a folder typed for a name: there, the name in the field as it was
    function goInto(dir: string): void {
        said = "";
        pane.submitPath(dir);
        clicked = "";
        lastClicked = "";
        nameField.text = request.name;
        pickStem();
    }
    function pickStem(): void {
        const t = nameField.text;
        const e = request.ending;
        nameField.forceActiveFocus();
        nameField.select(0, e !== "" && t.toLowerCase().endsWith("." + e.toLowerCase()) ? t.length - e.length - 1 : t.length);
    }
    function unask(): void {
        replacing = "";
        nameField.forceActiveFocus();
    }

    // Looked at off the GUI thread, the file and then its folder
    Connections {
        target: Files.ops

        function onDescribed(ticket: int, facts: var): void {
            if (ticket === 0 || root.wanted === "")
                return;
            const dir = Files.dirOf(root.wanted);
            if (ticket === root.fileTicket) {
                root.fileTicket = 0;
                if (facts.error)
                    root.dirTicket = Files.ops.describe(dir);
                else if (facts.broken)
                    root.said = "A broken link has that name";
                else if (facts.dir)
                    root.goInto(root.wanted);
                else if (facts.kind !== "file")
                    root.said = "That is no file but a " + facts.kind;
                else if (!facts.writable)
                    root.said = "That file is there, and can't be written to";
                else {
                    root.said = "";
                    root.replacingFacts = facts;
                    root.replacing = root.wanted;
                    backKey.forceActiveFocus();
                    Sounds.play("tick");
                }
            } else if (ticket === root.dirTicket) {
                root.dirTicket = 0;
                const where = pane.shortDir(dir);
                if (facts.error)
                    root.said = "No such folder: " + where;
                else if (!facts.dir)
                    root.said = where + " is not a folder";
                else if (!facts.writable)
                    root.said = "Nothing can be written in " + where;
                else
                    root.answer([root.wanted], false);
            }
        }
    }
    // a file clicked: its name is the one to save under (a folder's is not,
    // and a click on the same file again is no new pick)
    Connections {
        target: pane

        function onClickMarkedChanged(): void {
            if (!root.saving || !pane.clickMarked)
                return;
            const r = pane.rowOf(Object.keys(pane.chosen)[0]);
            if (!r || r.dir)
                return;
            const again = r.path === root.lastClicked;
            root.lastClicked = r.path;
            root.said = "";
            root.replacing = "";
            // (its own name typed back in is the file again, not a new one)
            if (again && nameField.text.trim() !== "" && nameField.text !== r.raw)
                return;
            nameField.text = r.raw;
            root.clicked = r.path;
        }
        function onPathChanged(): void {
            root.clicked = "";
            root.lastClicked = "";
            root.said = "";
            root.replacing = "";
        }
    }

    Component.onCompleted: {
        pane.recall(FilePicker.view);
        if (saving) {
            nameField.text = request.name;
            pickStem();
        } else
            pane.focusView();
        if (request.cursor !== "")
            pane.go(pane.path, true, request.cursor);
    }

    Item {
        id: body

        anchors.fill: parent
        Keys.onPressed: event => {
            const k = event.key;
            const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
            const enter = k === Qt.Key_Return || k === Qt.Key_Enter;
            if (k === Qt.Key_Escape) {
                if (root.replacing !== "")
                    root.unask();
                else if (root.legendOpen)
                    root.legendOpen = false;
                else if (root.sheet !== "")
                    root.sheet = "";
                else
                    pane.focusView();
            } else if (ctrl && (k === Qt.Key_W || k === Qt.Key_Q))
                root.dismissed();
            else if (ctrl && (event.modifiers & Qt.ShiftModifier) && k === Qt.Key_N)
                pane.startEdit("newdir");
            else if (ctrl && k === Qt.Key_L)
                pane.typePath();
            else if (k === Qt.Key_F1)
                root.legendOpen = !root.legendOpen;
            else if (enter && root.replacing === "")
                root.accept();
            else if (k === Qt.Key_Tab && pane.stackItem.activeFocus)
                (root.saving ? nameField : acceptKey.enabled ? acceptKey : cancelKey).forceActiveFocus();
            else
                return;
            event.accepted = true;
        }

        // ---- header ----------------------------------------------------------
        Item {
            id: header

            x: Tokens.t(20)
            y: Tokens.t(16)
            width: parent.width - Tokens.t(40)
            height: Math.max(Tokens.t(36), heading.implicitHeight)

            Rectangle {
                width: Tokens.t(4)
                height: parent.height
                color: Colours.coolant
            }
            Column {
                id: heading

                x: Tokens.t(14)
                width: headKeys.x - x - Tokens.t(12)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(3)

                Txt {
                    objectName: "pickerTitle"
                    width: parent.width
                    text: root.request.title
                    elide: Text.ElideRight
                    color: Colours.bright
                    font.pixelSize: Tokens.font.large
                    font.weight: Font.Bold
                }
                Txt {
                    width: parent.width
                    visible: text !== ""
                    text: root.request.about
                    elide: Text.ElideMiddle
                    color: Colours.coolant
                    font.pixelSize: Tokens.font.tiny
                }
            }
            Row {
                id: headKeys

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.t(6)

                SetButton {
                    objectName: "pickerUndo"
                    visible: root.mayUndo
                    implicitHeight: Tokens.t(30)
                    glyph: "undo"
                    text: root.slim ? "" : "UNDO"
                    tip: Files.ops.undoWords + " (Ctrl+Z)"
                    onClicked: root.undo()
                }
                SetButton {
                    objectName: "pickerNewFolder"
                    implicitHeight: Tokens.t(30)
                    glyph: "create_new_folder"
                    text: root.slim ? "" : "NEW FOLDER"
                    tip: "Make a folder here (Ctrl+Shift+N)"
                    onClicked: pane.startEdit("newdir")
                }
                SetButton {
                    implicitHeight: Tokens.t(30)
                    implicitWidth: Tokens.t(40)
                    glyph: "keyboard"
                    tip: "The keys (F1)"
                    onClicked: root.legendOpen = !root.legendOpen
                }
            }
        }

        // ---- places, and the preview under them ------------------------------
        Rectangle {
            id: side

            x: Tokens.t(20)
            y: header.y + header.height + Tokens.t(14)
            width: root.slim ? Tokens.t(46) : sideEdge.drawn
            height: foot.y - y - Tokens.t(12)
            color: Colours.display
            border.color: Colours.displayEdge
            border.width: 1

            FilesPlaces {
                id: placesView

                objectName: "pickerPlaces"
                x: 1
                y: 1
                width: parent.width - 2
                height: parent.height - 2 - (preview.visible ? preview.height : 0)
                win: root
                trash: false
                files: recents.list
            }
            FilesPreview {
                id: preview

                x: 1
                y: parent.height - 1 - height
                width: parent.width - 2
                height: implicitHeight
                visible: !root.slim && preview.wanted && parent.height >= height + Tokens.t(120)
                pane: root.here
            }
        }

        // its edge, to drag: a width of the picker's own
        SideEdge {
            id: sideEdge

            visible: !root.slim
            x: side.x + side.width
            y: side.y
            width: Tokens.t(12)
            height: side.height
            kept: Number(FilePicker.view.side) || 0
            room: Math.min(Tokens.t(480), root.width - Tokens.t(52) - Tokens.t(380))
            onChosen: width => FilePicker.keepView({
                    side: width
                })
        }

        // ---- the directory ---------------------------------------------------
        FilePane {
            id: pane

            objectName: "pickerPane"
            x: side.x + side.width + Tokens.t(12)
            y: side.y
            width: parent.width - x - Tokens.t(20)
            height: side.height
            actions: actions
            win: root
            picker: root
            path: root.request.folder
            enabled: root.sheet === ""
            active: true
        }
        FilesLegend {
            id: legend

            visible: root.legendOpen
            anchors.fill: pane
            z: 6
            actions: actions
            onClosed: root.legendOpen = false
        }

        Loader {
            anchors.fill: pane
            z: 6
            active: root.sheet !== ""
            sourceComponent: StationEditor {
                win: root
                naming: root.stationNaming
                onClosed: root.sheet = ""
            }
            onLoaded: item.forceActiveFocus()
        }

        PickerTrash {
            id: keeper

            objectName: "pickerTrash"
            anchors.fill: pane
            z: 8
            pane: pane
            onThere: paths => root.answer(paths, false)
            onSaid: words => {
                root.said = words;
                saidFor.restart();
            }
        }
        // (beside a list, where nothing typed would clear it)
        Timer {
            id: saidFor

            interval: 6000
            onTriggered: if (!root.saving)
                root.said = ""
        }

        // ---- the foot ----------------------------------------------------------
        Column {
            id: foot

            x: Tokens.t(20)
            y: parent.height - height - Tokens.t(16)
            width: parent.width - Tokens.t(40)
            spacing: Tokens.t(10)

            // the name, or what is picked, and the kinds listed
            Item {
                width: parent.width
                height: Tokens.t(30)

                Txt {
                    id: nameLabel

                    anchors.verticalCenter: parent.verticalCenter
                    text: root.saving ? "Name" : "Picked"
                    label: true
                    color: Colours.label
                    font.pixelSize: Tokens.font.tiny
                }
                SetField {
                    id: nameField

                    objectName: "pickerName"
                    visible: root.saving
                    x: nameLabel.width + Tokens.t(12)
                    width: parent.width - x - (kindBox.visible ? kindBox.width + Tokens.t(10) : 0)
                    height: parent.height
                    scratch: true
                    hint: "A name, or a whole path"
                    onTextEdited: {
                        root.said = "";
                        root.replacing = "";
                        root.wanted = "";
                        root.clicked = "";
                    }
                    Keys.onReturnPressed: root.submit()
                    Keys.onEnterPressed: root.submit()
                    Keys.onDownPressed: pane.focusView()
                    Keys.onEscapePressed: pane.focusView()
                }
                Txt {
                    objectName: "pickerSummary"
                    visible: !root.saving
                    x: nameLabel.width + Tokens.t(12)
                    width: nameField.width
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.summary
                    elide: Text.ElideMiddle
                    color: root.picks.length > 0 ? Colours.text : Colours.label
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.small
                }
                SetCombo {
                    id: kindBox

                    objectName: "pickerKinds"
                    visible: root.request.filters.length > 0
                    anchors.right: parent.right
                    width: Math.min(Tokens.t(240), parent.width * 0.4)
                    height: parent.height
                    options: root.request.filters.map((f, i) => ({
                                v: i,
                                l: f.name
                            }))
                    value: root.request.filter
                    onPicked: v => root.request.filter = v
                }
            }
            // what the app asks to know besides
            Flow {
                width: parent.width
                visible: root.request.choices.length > 0
                spacing: Tokens.t(16)

                Repeater {
                    model: root.request.choices

                    Row {
                        id: choice

                        required property var modelData
                        required property int index
                        readonly property bool listed: modelData.options.length > 0

                        spacing: Tokens.t(8)

                        SetCheck {
                            visible: !choice.listed
                            text: choice.modelData.label
                            checked: root.chosenValues[choice.index] === "true"
                            onToggled: root.choose(choice.index, checked ? "true" : "false")
                        }
                        Txt {
                            visible: choice.listed
                            anchors.verticalCenter: parent.verticalCenter
                            text: choice.modelData.label
                            color: Colours.label
                            font.pixelSize: Tokens.font.small
                        }
                        SetCombo {
                            visible: choice.listed
                            width: Tokens.t(180)
                            options: choice.modelData.options.map(o => ({
                                        v: o[0],
                                        l: o[1]
                                    }))
                            value: root.chosenValues[choice.index]
                            onPicked: v => root.choose(choice.index, v)
                        }
                    }
                }
            }
            // the keys; beside them where it saves to, why it can't, or the
            // question about the file that is there
            Item {
                width: parent.width
                height: Tokens.t(34)

                Txt {
                    objectName: "pickerSaid"
                    anchors.verticalCenter: parent.verticalCenter
                    width: footKeys.x - Tokens.t(16)
                    elide: Text.ElideMiddle
                    font.pixelSize: Tokens.font.small
                    color: root.replacing !== "" ? Colours.hazard : root.said !== "" ? Colours.accent : Colours.label
                    text: {
                        if (root.replacing !== "")
                            return Files.base(root.replacing) + " is there already (" + pane.size(root.replacingFacts?.size ?? 0) + ", " + pane.when(root.replacingFacts?.modified) + "). Replace it?";
                        if (root.said !== "")
                            return root.said;
                        if (!root.saving)
                            return root.foldersOnly ? "Space marks a folder, Ctrl+Enter takes it" : root.one ? "" : "Space marks a file, Enter takes them";
                        const to = root.aim();
                        return to === "" || to.endsWith("/") ? "" : "Saves as " + pane.shortDir(to);
                    }
                }
                Row {
                    id: footKeys

                    anchors.right: parent.right
                    height: parent.height
                    spacing: Tokens.t(10)

                    SetButton {
                        id: replaceKey

                        objectName: "pickerReplace"
                        visible: root.replacing !== ""
                        implicitHeight: parent.height
                        glyph: "warning"
                        text: "REPLACE"
                        tone: Colours.hazard
                        onClicked: {
                            root.heard = false;
                            if (!keeper.going(root.replacing))
                                root.answer([root.replacing], true);
                        }
                        Keys.onReturnPressed: clicked()
                        Keys.onEnterPressed: clicked()
                    }
                    SetButton {
                        id: backKey

                        objectName: "pickerBack"
                        visible: root.replacing !== ""
                        implicitHeight: parent.height
                        text: "BACK"
                        onClicked: root.unask()
                        Keys.onReturnPressed: clicked()
                        Keys.onEnterPressed: clicked()
                    }
                    SetButton {
                        id: cancelKey

                        objectName: "pickerCancel"
                        visible: root.replacing === ""
                        implicitHeight: parent.height
                        text: "CANCEL"
                        onClicked: root.dismissed()
                        Keys.onReturnPressed: clicked()
                        Keys.onEnterPressed: clicked()
                    }
                    SetButton {
                        id: acceptKey

                        objectName: "pickerAccept"
                        visible: root.replacing === ""
                        implicitHeight: parent.height
                        glyph: root.saving ? "save" : "check"
                        text: root.request.accept
                        enabled: root.saving ? nameField.text.trim() !== "" : root.picks.length > 0 || !!pane.rowAt(pane.current)?.dir
                        onClicked: root.accept()
                        Keys.onReturnPressed: clicked()
                        Keys.onEnterPressed: clicked()
                    }
                }
            }
        }
    }
}
