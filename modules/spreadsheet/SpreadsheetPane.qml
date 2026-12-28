// modules/spreadsheet/SpreadsheetPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// HEAT BALANCE: a sheet of cells, drawn by CellGrid on the display glass,
// under a header with the file's name and its keys, the path line, and the
// line that holds what the picked cell was typed as. Typing goes into the
// picked cell; F2, a second click or the line over the grid change what is
// there. Enter and Tab take it and go on, Escape gives it up. The keys go
// with the pointer between the grid and the line, but for a cell half
// typed. In a formula a click on a cell writes its name. The foot says what
// the picked block comes to. Escape does nothing else here: the window shuts
// by its own close or IPC.
Item {
    id: root

    readonly property var sheet: Spreadsheet.sheet
    // (an Excel file is only looked at)
    readonly property bool able: !sheet.locked && !sheet.loading && !sheet.excel
    readonly property bool bad: sheet.fault !== ""
    readonly property color lamp: bad ? Colours.accent : sheet.excel || sheet.dirty || sheet.outside ? Colours.hazard : Colours.coolant

    // ---- what is picked: a cell, and the block from it to another ----
    property int row: 0
    property int column: 0
    property int toRow: 0
    property int toColumn: 0
    // "rows" or "columns" when picked by their number or letter
    property string whole: ""
    readonly property int firstRow: Math.min(row, toRow)
    readonly property int lastRow: Math.max(row, toRow)
    readonly property int firstColumn: Math.min(column, toColumn)
    readonly property int lastColumn: Math.max(column, toColumn)
    // where a run of Tabs began: Enter goes back under it
    property int tabFrom: -1

    function pick(r: int, c: int, extend: bool): void {
        r = Math.max(0, Math.min(1048575, r));
        c = Math.max(0, Math.min(1023, c));
        sheet.reach(r, c);
        whole = "";
        if (!extend) {
            row = r;
            column = c;
        }
        toRow = r;
        toColumn = c;
        bring(r, c);
    }
    function pickBlock(r0: int, c0: int, r1: int, c1: int): void {
        pick(r0, c0, false);
        toRow = Math.max(r0, r1);
        toColumn = Math.max(c0, c1);
    }
    function pickWhole(what: string, at: int, extend: bool): void {
        const rows = what === "rows";
        if (!extend || whole !== what) {
            row = rows ? at : 0;
            column = rows ? 0 : at;
        }
        toRow = rows ? at : sheet.rowCount - 1;
        toColumn = rows ? sheet.columnCount - 1 : at;
        whole = what;
    }
    function bring(r: int, c: int): void {
        const to = grid.bring(r, c);
        flick.contentX = to.x;
        flick.contentY = to.y;
    }
    function takeKeys(): void {
        desk.forceActiveFocus();
    }
    // The keys go with the pointer (HoverFocus) between the grid and the line
    // over it, but not while a cell, a path or a place is being typed, or with
    // a menu or a card up: nothing is taken into the sheet or dropped by it.
    readonly property bool held: editing || menu.visible || Spreadsheet.notice || leaf.popup.visible || (where.activeFocus && where.text !== where.value) || (place.activeFocus && place.text !== place.here)

    // ---- a cell being typed in ----
    property bool editing: false
    // typed over what was there: an arrow then takes it and goes on
    property bool over: false
    property string draft: ""
    // how a line's end inside the cell was written ("" for none in it): it
    // shows as ↵ in a line to type in, and goes back as it was
    property string inner: ""
    // the field typed in, of the two that show the draft
    property Item typing: box
    // the name of a cell put in by the last click: [from, to] in the draft
    property var pointed: null

    function begin(text: var, field: Item): void {
        if (sheet.excel && !sheet.loading)
            say("an Excel file is only looked at here: EDIT A COPY makes a sheet of it to change");
        if (!able || editing)
            return;
        const was = sheet.raw(row, column);
        inner = /\r\n|\n|\r/.exec(was)?.[0] ?? "";
        over = typeof text === "string";
        draft = over ? text : was.replace(/\r\n|\n|\r/g, "↵");
        pointed = null;
        typing = field ?? box;
        editing = true;
        bring(row, column);
        box.text = bar.text = draft;
        typing.forceActiveFocus();
        typing.cursorPosition = draft.length;
    }
    // take what was typed, and go on by so many cells; false when the
    // sheet would not have it (it stays in the line)
    function take(down: int, right: int): bool {
        if (editing) {
            if (!sheet.put(row, column, typedText()))
                return false;
            editing = false;
        }
        takeKeys();
        if (down === 0 && right === 0)
            return true;
        if (right !== 0 && tabFrom < 0)
            tabFrom = column;
        const back = down !== 0 && tabFrom >= 0 ? tabFrom : column + right;
        if (down !== 0)
            tabFrom = -1;
        pick(row + down, back, false);
        return true;
    }
    function typedText(): string {
        return inner !== "" ? draft.replace(/↵/g, inner) : draft;
    }
    function giveUp(): void {
        editing = false;
        bar.text = shownRaw;
        takeKeys();
    }
    function typed(field: Item): void {
        if (!editing) {
            // (typed straight into the line over the grid)
            const text = field.text, at = field.cursorPosition;
            begin(null, field);
            field.text = text;
            field.cursorPosition = at;
        }
        typing = field;
        pointed = null;
        draft = field.text;
    }
    onDraftChanged: {
        if (box.text !== draft)
            box.text = draft;
        if (bar.text !== draft)
            bar.text = draft;
    }
    // Whether a click names a cell in the formula being typed: where one
    // can stand, or in place of the one just put there.
    function points(): bool {
        if (!editing || !draft.startsWith("="))
            return false;
        const at = typing.cursorPosition;
        return (pointed !== null && pointed[1] === at) || /[=(+\-*\/^&,;:<>]\s*$/.test(draft.slice(0, at));
    }
    function point(r0: int, c0: int, r1: int, c1: int): void {
        const a = sheet.cellName(Math.min(r0, r1), Math.min(c0, c1)), b = sheet.cellName(Math.max(r0, r1), Math.max(c0, c1));
        const name = a === b ? a : a + ":" + b;
        const from = pointed ? pointed[0] : typing.cursorPosition;
        const to = pointed ? pointed[1] : from;
        draft = draft.slice(0, from) + name + draft.slice(to);
        pointed = [from, from + name.length];
        typing.cursorPosition = from + name.length;
    }

    // the picked cell as it was typed, on the line over the grid
    readonly property string shownRaw: sheet.revision >= 0 ? sheet.raw(row, column).replace(/\r\n|\n|\r/g, "↵") : ""
    onShownRawChanged: if (!editing)
        bar.text = shownRaw

    // ---- what is done to the block ----
    function copy(cut: bool): void {
        const text = sheet.copy(firstRow, firstColumn, lastRow, lastColumn, cut);
        // (a block of blank cells gives nothing to put on the clipboard)
        if (text !== "")
            Quickshell.clipboardText = text;
        if (cut && text !== "")
            clear();
    }
    function paste(): void {
        const at = sheet.paste(Quickshell.clipboardText, firstRow, firstColumn, lastRow, lastColumn);
        if (at.length === 4)
            pickBlock(at[0], at[1], at[2], at[3]);
    }
    function clear(): void {
        sheet.clear(firstRow, firstColumn, lastRow, lastColumn);
    }
    // (one row alone is filled from the row over it)
    function fill(down: bool): void {
        const alone = down ? firstRow === lastRow : firstColumn === lastColumn;
        const from = (down ? firstRow : firstColumn) - (alone ? 1 : 0);
        if (from < 0)
            return;
        sheet.fill(down ? from : firstRow, down ? firstColumn : from, lastRow, lastColumn, down);
    }
    function fit(): void {
        for (let c = firstColumn; c <= Math.min(lastColumn, sheet.columnCount - 1); c++)
            sheet.fit(c);
    }
    // (what is in the line goes into the sheet first)
    function save(elsewhere: bool): void {
        if (!take(0, 0))
            return;
        if (elsewhere)
            Spreadsheet.saveAs();
        else
            Spreadsheet.save();
    }
    function step(back: bool): void {
        if (editing)
            giveUp();
        else if (back)
            sheet.undo();
        else
            sheet.redo();
    }
    function goTo(name: string): bool {
        const parts = name.toUpperCase().replace(/\$/g, "").split(":");
        const a = sheet.cellOf(parts[0]), b = sheet.cellOf(parts[parts.length - 1]);
        if (a.length !== 2 || b.length !== 2 || parts.length > 2)
            return false;
        if (!take(0, 0))
            return false;
        pickBlock(Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.max(a[0], b[0]), Math.max(a[1], b[1]));
        return true;
    }

    // ---- keys ----
    // those that work wherever the keyboard is
    function keyed(event: KeyEvent): void {
        if (!(event.modifiers & Qt.ControlModifier) || event.modifiers & (Qt.AltModifier | Qt.MetaModifier))
            return;
        if (event.key !== Qt.Key_S)
            return;
        root.save((event.modifiers & Qt.ShiftModifier) !== 0);
        event.accepted = true;
    }
    // those of a line a cell is typed in
    function editKeyed(event: KeyEvent): void {
        const back = event.modifiers & Qt.ShiftModifier ? -1 : 1;
        const arrows = {
            [Qt.Key_Up]: [-1, 0],
            [Qt.Key_Down]: [1, 0],
            [Qt.Key_Left]: [0, -1],
            [Qt.Key_Right]: [0, 1]
        };
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            take(back, 0);
        else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
            take(0, event.key === Qt.Key_Backtab ? -1 : back);
        else if (event.key === Qt.Key_Escape)
            giveUp();
        else if (over && editing && !draft.startsWith("=") && arrows[event.key] && !(event.modifiers & ~Qt.KeypadModifier))
            take(arrows[event.key][0], arrows[event.key][1]);
        else {
            keyed(event);
            return;
        }
        event.accepted = true;
    }
    function gridKeyed(event: KeyEvent): void {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier))
            return;
        // (with Shift the block's far end goes, else the cell)
        const r = shift ? toRow : row, c = shift ? toColumn : column;
        const go = (down, right) => {
            tabFrom = -1;
            if (ctrl) {
                const to = sheet.edge(r, c, down, right);
                pick(to[0], to[1], shift);
            } else {
                pick(r + down, c + right, shift);
            }
        };
        const page = Math.max(1, grid.rowsInView() - 1);
        switch (event.key) {
        case Qt.Key_Up:
            go(-1, 0);
            break;
        case Qt.Key_Down:
            go(1, 0);
            break;
        case Qt.Key_Left:
            go(0, -1);
            break;
        case Qt.Key_Right:
            go(0, 1);
            break;
        case Qt.Key_PageUp:
            pick(r - page, c, shift);
            break;
        case Qt.Key_PageDown:
            pick(r + page, c, shift);
            break;
        case Qt.Key_Home:
            pick(ctrl ? 0 : r, 0, shift);
            break;
        case Qt.Key_End:
            pick(ctrl ? Math.max(0, sheet.usedRows - 1) : r, Math.max(0, sheet.usedColumns - 1), shift);
            break;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            take(shift ? -1 : 1, 0);
            break;
        case Qt.Key_Tab:
        case Qt.Key_Backtab:
            // (Ctrl+Tab is not the sheet's)
            if (ctrl)
                return;
            take(0, shift || event.key === Qt.Key_Backtab ? -1 : 1);
            break;
        case Qt.Key_F2:
            begin(null, box);
            break;
        case Qt.Key_Delete:
        case Qt.Key_Backspace:
            clear();
            break;
        case Qt.Key_Menu:
            openMenu(grid.cellRect(row, column));
            break;
        default:
            if (ctrl) {
                if (event.key === Qt.Key_C)
                    copy(false);
                else if (event.key === Qt.Key_X)
                    copy(true);
                else if (event.key === Qt.Key_V)
                    paste();
                else if (event.key === Qt.Key_Z)
                    step(!shift);
                else if (event.key === Qt.Key_Y)
                    step(false);
                else if (event.key === Qt.Key_D)
                    fill(true);
                else if (event.key === Qt.Key_R)
                    fill(false);
                else if (event.key === Qt.Key_A)
                    pickAll();
                else {
                    keyed(event);
                    return;
                }
            } else if (event.text.length > 0 && event.text >= " " && event.text !== "\x7f") {
                begin(event.text, box);
            } else {
                return;
            }
        }
        event.accepted = true;
    }
    function pickAll(): void {
        whole = "";
        row = column = 0;
        toRow = Math.max(0, sheet.usedRows - 1);
        toColumn = Math.max(0, sheet.usedColumns - 1);
    }
    function openMenu(at: rect): void {
        menu.popup(grid, at.x + at.width / 2, at.y + at.height);
    }

    // ---- over a restart (AppWindow.shows) ----
    function leaves(): var {
        const c = {
            at: [row, column, toRow, toColumn],
            down: Math.round(flick.contentY / grid.rowHeight),
            along: Math.round(flick.contentX)
        };
        if (editing)
            c.typed = draft;
        return c;
    }
    property var wanted: null
    function takes(c: var): void {
        wanted = c;
        settle();
    }
    // (once the file is read: there is nothing to stand on before)
    function settle(): void {
        if (!wanted || sheet.loading)
            return;
        const c = wanted;
        wanted = null;
        if (Array.isArray(c.at) && c.at.length === 4)
            pickBlock(c.at[0], c.at[1], c.at[2], c.at[3]);
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, (Number(c.down) || 0) * grid.rowHeight));
        flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, Number(c.along) || 0));
        if (typeof c.typed === "string") {
            begin(null, box);
            draft = c.typed;
            box.cursorPosition = draft.length;
        }
    }

    // the file the picked cell is of (and its sheet): another one starts
    // at its top
    readonly property string now: sheet.path + "\n" + sheet.sheetAt
    property string of: now
    Connections {
        target: root.sheet

        function onOpened(): void {
            if (root.of !== root.now) {
                root.of = root.now;
                root.editing = false;
                root.pick(0, 0, false);
            }
            root.settle();
        }
        function onWent(r0: int, c0: int, r1: int, c1: int): void {
            root.pickBlock(r0, c0, r1, c1);
        }
        function onRefused(why: string): void {
            root.say(why);
        }
    }
    // why something was not done, at the foot a while
    property string said: ""
    function say(why: string): void {
        said = why;
        Sounds.play("toast-error");
        quiet.restart();
    }
    Timer {
        id: quiet

        interval: 6000
        onTriggered: root.said = ""
    }

    focus: true
    Component.onCompleted: {
        Spreadsheet.pane = root;
        bar.text = shownRaw;
        takeKeys();
    }
    Component.onDestruction: {
        // (shut with a cell half typed: it goes in, and can be undone)
        if (editing)
            sheet?.put(row, column, typedText());
        if (Spreadsheet.pane === root)
            Spreadsheet.pane = null;
    }

    // ---- header ------------------------------------------------------
    Item {
        id: header

        x: Tokens.t(20)
        y: Tokens.t(16)
        width: parent.width - Tokens.t(40)
        height: Tokens.t(44)

        Rectangle {
            width: Tokens.t(4)
            height: parent.height
            color: root.lamp
        }
        Column {
            x: Tokens.t(14)
            width: Math.max(0, keys.x - x - Tokens.t(12))
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(3)

            Txt {
                width: parent.width
                elide: Text.ElideRight
                text: Spreadsheet.name || Spreadsheet.copyName || "HEAT BALANCE"
                color: Colours.bright
                font.pixelSize: Tokens.font.large
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                objectName: "spreadsheetStatus"
                width: parent.width
                elide: Text.ElideRight
                text: {
                    const s = root.sheet;
                    return ["HEAT BALANCE", s.loading ? "READING" : root.bad ? s.fault.toUpperCase() : s.excel ? "EXCEL FILE: READ ONLY" : s.warned ? "CHANGED ON DISK: SAVE AGAIN TO WRITE OVER IT" : Spreadsheet.refused !== "" ? "UNSAVED: SAVE OR REVERT FIRST" : s.outside ? "UNSAVED, AND CHANGED ON DISK" : s.dirty ? "UNSAVED" : Spreadsheet.path === "" ? "NEW SHEET" : s.missing ? "NEW FILE" : "ON FILE"].join("  ·  ");
                }
                label: true
                color: root.lamp
                font.pixelSize: Tokens.font.tiny
            }
        }
        Row {
            id: keys

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(6)

            // (their icons say it where there is no room for the words)
            readonly property bool narrow: header.width < Tokens.t(860)

            SetToolButton {
                objectName: "spreadsheetExport"
                visible: !root.sheet.excel
                enabled: root.able && !root.sheet.exporting && root.sheet.usedRows > 0
                glyph: "output"
                tip: "Export to a new Excel file"
                onClicked: if (root.take(0, 0))
                    Spreadsheet.exportExcel()
            }
            SetToolButton {
                objectName: "spreadsheetUndo"
                visible: !root.sheet.excel
                enabled: root.sheet.canUndo
                glyph: "undo"
                tip: "Undo  Ctrl+Z"
                onClicked: root.step(true)
            }
            SetToolButton {
                objectName: "spreadsheetRedo"
                visible: !root.sheet.excel
                enabled: root.sheet.canRedo
                glyph: "redo"
                tip: "Do it again  Ctrl+Y"
                onClicked: root.step(false)
            }
            SetButton {
                objectName: "spreadsheetCopy"
                visible: root.sheet.excel && !root.bad
                enabled: !root.sheet.loading
                glyph: "edit_document"
                text: keys.narrow ? "" : "EDIT A COPY"
                tip: "A new sheet of what is here, to change and save as CSV"
                onClicked: Spreadsheet.editCopy()
            }
            SetButton {
                objectName: "spreadsheetOffice"
                visible: root.sheet.excel && Spreadsheet.office !== null
                glyph: "open_in_new"
                text: keys.narrow ? "" : Spreadsheet.officeName.toUpperCase()
                tip: "Change the Excel file itself, in " + Spreadsheet.officeName
                onClicked: Spreadsheet.openOffice()
            }
            SetButton {
                objectName: "spreadsheetNew"
                enabled: !root.sheet.loading && (Spreadsheet.path !== "" || root.sheet.dirty)
                glyph: "note_add"
                text: "NEW"
                tip: "An empty sheet"
                onClicked: {
                    root.giveUp();
                    Spreadsheet.fresh();
                }
            }
            SetButton {
                objectName: "spreadsheetRevert"
                visible: !root.sheet.excel
                enabled: root.sheet.dirty || root.sheet.outside
                glyph: "settings_backup_restore"
                text: "REVERT"
                tone: Colours.hazard
                tip: Spreadsheet.path === "" ? "Drop all that was typed" : "Drop what was changed: the file's own sheet again"
                onClicked: {
                    root.giveUp();
                    root.sheet.revert();
                }
            }
            SetButton {
                objectName: "spreadsheetSave"
                visible: !root.sheet.excel
                enabled: root.able && (root.sheet.dirty || root.editing)
                glyph: "save"
                text: "SAVE"
                tone: Colours.hazard
                tip: "Ctrl+S  (Ctrl+Shift+S: under another name)"
                onClicked: root.save(false)
            }
        }
    }

    // ---- the path ----------------------------------------------------
    SetField {
        id: where

        objectName: "spreadsheetPath"
        x: header.x
        y: header.y + header.height + Tokens.t(12)
        width: header.width - browse.width - Tokens.t(6)
        value: Spreadsheet.path
        hint: "Path to a CSV, TSV or Excel file (Enter opens it)"
        // (Enter alone opens, as in the document reader)
        onAccepted: {
            Spreadsheet.show(text);
            if (Spreadsheet.refused === "") {
                sync();
                root.takeKeys();
            }
        }
        Keys.onPressed: event => root.keyed(event)
    }
    BrowseKey {
        id: browse

        objectName: "spreadsheetBrowse"
        anchors.right: header.right
        y: where.y
        height: where.height
        want: ({
                caller: "spreadsheet",
                title: "Open a sheet",
                path: Spreadsheet.path,
                kinds: Spreadsheet.kinds.concat(Spreadsheet.excelKinds),
                kindsName: "Sheets"
            })
        onGot: answer => Spreadsheet.show(answer.path)
    }

    // ---- which sheet of an Excel file --------------------------------
    SetCombo {
        id: leaf

        objectName: "spreadsheetSheets"
        visible: root.sheet.sheets.length > 1
        x: header.x
        y: where.y + where.height + Tokens.t(6)
        width: visible ? Math.min(Tokens.t(190), header.width / 4) : 0
        options: root.sheet.sheets.map((name, i) => ({
                    v: i,
                    l: name
                }))
        value: root.sheet.sheetAt
        onPicked: at => {
            Spreadsheet.turnTo(at);
            root.takeKeys();
        }
    }

    // ---- the picked cell ---------------------------------------------
    SetField {
        id: place

        readonly property string here: root.sheet.cellName(root.firstRow, root.firstColumn) + (root.firstRow === root.lastRow && root.firstColumn === root.lastColumn ? "" : ":" + root.sheet.cellName(root.lastRow, root.lastColumn))

        objectName: "spreadsheetPlace"
        x: header.x + (leaf.visible ? leaf.width + Tokens.t(6) : 0)
        y: where.y + where.height + Tokens.t(6)
        width: Tokens.t(120)
        scratch: true
        onHereChanged: text = here
        Component.onCompleted: text = here
        onAccepted: if (!root.goTo(text))
            text = here
        onActiveFocusChanged: if (activeFocus)
            selectAll()
        else
            text = here

        SetTip {
            want: place.hovered && !place.activeFocus
            source: place
            text: "The cell picked. Type another (B12, or A1:C9) to go to it"
        }
    }
    SetField {
        id: bar

        objectName: "spreadsheetBar"
        x: place.x + place.width + Tokens.t(6)
        y: place.y
        width: header.x + header.width - x
        scratch: true
        enabled: root.able
        font.family: Tokens.font.fixed
        hint: "Empty: type a value, or a formula such as =SUM(A1:A9)"
        onTextEdited: root.typed(bar)
        // the keys came with the pointer: nothing is begun until something is
        // typed or clicked, and they go back to the grid as it leaves
        property bool visited: false
        // (a click into the line is a change begun)
        onPressed: if (visited)
            root.begin(null, bar)
        onActiveFocusChanged: if (activeFocus) {
            if (root.editing)
                root.typing = bar;
            else if (!visited) {
                const at = cursorPosition;
                root.begin(null, bar);
                cursorPosition = at;
            }
        }
        Keys.onPressed: event => root.editKeyed(event)

        HoverFocus {
            when: !root.held
            onEntered: {
                bar.visited = true;
                bar.forceActiveFocus();
                bar.cursorPosition = bar.length;
            }
            onHoveredChanged: if (!hovered && bar.visited) {
                bar.visited = false;
                if (!root.editing && bar.focus)
                    root.takeKeys();
            }
        }
        FocusEdge {
            on: bar.activeFocus
            tone: Colours.displayCoolant
        }
    }

    // ---- the sheet ---------------------------------------------------
    Rectangle {
        id: glass

        x: header.x
        y: bar.y + bar.height + Tokens.t(10)
        width: header.width
        height: foot.y - y - Tokens.t(8)
        color: Colours.display
        border.width: 1
        border.color: Colours.displayEdge

        HoverFocus {
            when: !root.held
            onEntered: root.takeKeys()
        }

        Item {
            id: desk

            objectName: "spreadsheetDesk"
            anchors.fill: parent
            anchors.margins: 1
            clip: true
            focus: true
            Keys.onPressed: event => root.gridKeyed(event)

            CellGrid {
                id: grid

                objectName: "spreadsheetGrid"
                width: parent.width - (upright.visible ? upright.width : 0)
                height: parent.height - (level.visible ? level.height : 0)
                sheet: root.sheet
                contentX: flick.contentX
                contentY: flick.contentY
                cursor: Qt.point(root.column, root.row)
                block: Qt.rect(root.firstColumn, root.firstRow, root.lastColumn - root.firstColumn + 1, root.lastRow - root.firstRow + 1)
                lit: desk.activeFocus || root.editing || menu.visible
                font: Qt.font({
                    family: Tokens.font.fixed,
                    pixelSize: Tokens.font.small
                })
                textureSize: Zoom.texture(grid)
                textColour: Colours.displayText
                formulaColour: Colours.displayCoolant
                errorColour: Colours.lit(Colours.accent)
                dimColour: Colours.displayLabel
                lineColour: Colours.alpha(Colours.displayEdge, 0.55)
                headColour: Colours.alpha(Colours.displayEdge, 0.3)
                headTextColour: Colours.displayLabel
                pickedColour: Colours.displayCoolant
            }

            Flickable {
                id: flick

                objectName: "spreadsheetFlick"
                anchors.fill: grid
                contentWidth: Math.max(width, grid.contentWidth)
                contentHeight: Math.max(height, grid.contentHeight)
                boundsBehavior: Flickable.StopAtBounds

                Coast {
                    target: flick
                }

                // The mouse picks; a finger scrolls (the Flickable's own)
                // and picks by a tap.
                MouseArea {
                    id: hand

                    // what a press took hold of: "" | "cell" | "point" |
                    // "rows" | "columns" | "edge"
                    property string holds: ""
                    property int edge: -1
                    property point from: Qt.point(0, 0)

                    parent: flick
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    preventStealing: true
                    hoverEnabled: true
                    cursorShape: holds === "edge" || (holds === "" && containsMouse && grid.edgeAt(mouseX, mouseY) >= 0) ? Qt.SplitHCursor : Qt.ArrowCursor

                    onPressed: mouse => {
                        if (mouse.source !== Qt.MouseEventNotSynthesized) {
                            mouse.accepted = false;
                            return;
                        }
                        const at = grid.cellAt(mouse.x, mouse.y), part = grid.partAt(mouse.x, mouse.y);
                        const extend = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                        edge = mouse.button === Qt.LeftButton ? grid.edgeAt(mouse.x, mouse.y) : -1;
                        if (edge >= 0) {
                            holds = "edge";
                            return;
                        }
                        if (mouse.button === Qt.LeftButton && part === "cell" && root.points()) {
                            holds = "point";
                            from = at;
                            root.point(at.y, at.x, at.y, at.x);
                            return;
                        }
                        // (what the sheet won't have stays in its line)
                        if (!root.take(0, 0))
                            return;
                        root.tabFrom = -1;
                        if (mouse.button === Qt.RightButton) {
                            const inside = at.y >= root.firstRow && at.y <= root.lastRow && at.x >= root.firstColumn && at.x <= root.lastColumn;
                            if (part === "column" && !(inside && root.whole === "columns"))
                                root.pickWhole("columns", at.x, false);
                            else if (part === "row" && !(inside && root.whole === "rows"))
                                root.pickWhole("rows", at.y, false);
                            else if (part === "cell" && !inside)
                                root.pick(at.y, at.x, false);
                            menu.popup(hand, mouse.x, mouse.y);
                            return;
                        }
                        if (part === "all") {
                            root.pickAll();
                        } else if (part === "cell") {
                            holds = "cell";
                            root.pick(at.y, at.x, extend);
                        } else {
                            holds = part + "s";
                            root.pickWhole(holds, part === "row" ? at.y : at.x, extend);
                        }
                    }
                    onPositionChanged: mouse => {
                        if (!pressed || holds === "")
                            return;
                        const at = grid.cellAt(mouse.x, mouse.y);
                        if (holds === "edge")
                            root.sheet.setWidth(edge, grid.characters(mouse.x - grid.cellRect(0, edge).x));
                        else if (holds === "point")
                            root.point(from.y, from.x, at.y, at.x);
                        else if (holds !== "cell")
                            root.pickWhole(holds, holds === "rows" ? at.y : at.x, true);
                        else if (at.y !== root.toRow || at.x !== root.toColumn)
                            root.pick(at.y, at.x, true);
                    }
                    onReleased: holds = ""
                    onCanceled: holds = ""
                    onDoubleClicked: mouse => {
                        if (mouse.button !== Qt.LeftButton)
                            return;
                        if (edge >= 0)
                            root.sheet.fit(edge);
                        else if (grid.partAt(mouse.x, mouse.y) === "cell" && !root.editing)
                            root.begin(null, box);
                    }
                }
                TapHandler {
                    acceptedDevices: PointerDevice.TouchScreen
                    onTapped: point => {
                        const at = flick.mapToItem(grid, point.position.x - flick.contentX, point.position.y - flick.contentY);
                        const cell = grid.cellAt(at.x, at.y);
                        if (root.points())
                            root.point(cell.y, cell.x, cell.y, cell.x);
                        else if (cell.y === root.row && cell.x === root.column && !root.editing)
                            root.begin(null, box);
                        else if (root.take(0, 0))
                            root.pick(cell.y, cell.x, false);
                    }
                }
            }

            // the cell typed in, over its place on the grid
            Rectangle {
                id: cover

                // (read for the grid's scrolling and widths, which a call
                // alone does not follow)
                readonly property rect at: grid.contentWidth + grid.contentX + grid.contentY >= 0 ? grid.cellRect(root.row, root.column) : Qt.rect(0, 0, 0, 0)

                visible: root.editing
                x: at.x - 1
                y: at.y - 1
                width: Math.max(at.width + 1, Math.min(box.contentWidth + Tokens.t(18), grid.width - x))
                height: at.height + 1
                color: Colours.display
                border.width: 2
                border.color: Colours.displayCoolant

                TextReach {
                    field: box
                }
                TextInput {
                    id: box

                    objectName: "spreadsheetBox"
                    Keys.forwardTo: [boxVim]

                    VimField {
                        id: boxVim

                        px: n => Tokens.t(n)
                    }
                    TextScroll {}

                    anchors.fill: parent
                    anchors.leftMargin: Tokens.t(5)
                    anchors.rightMargin: Tokens.t(5)
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    color: Colours.displayText
                    selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
                    selectedTextColor: Colours.displayText
                    font.family: Tokens.font.fixed
                    font.pixelSize: Tokens.font.small
                    renderType: Zoom.renderType(box)
                    selectByMouse: true
                    onTextEdited: root.typed(box)
                    onActiveFocusChanged: if (activeFocus)
                        root.typing = box
                    Keys.onPressed: event => root.editKeyed(event)
                }
            }

            SetScrollBar {
                id: upright

                anchors.right: parent.right
                height: grid.height
                orientation: Qt.Vertical
                size: flick.height / flick.contentHeight
                position: flick.contentY / flick.contentHeight
                onPositionChanged: if (pressed)
                    flick.contentY = position * flick.contentHeight
            }
            SetScrollBar {
                id: level

                anchors.bottom: parent.bottom
                width: grid.width
                orientation: Qt.Horizontal
                size: flick.width / flick.contentWidth
                position: flick.contentX / flick.contentWidth
                onPositionChanged: if (pressed)
                    flick.contentX = position * flick.contentWidth
            }
        }
        CornerTicks {
            atTop: true
            color: Colours.displayEdge
        }
        FocusEdge {
            on: desk.activeFocus || box.activeFocus
            tone: Colours.displayCoolant
        }
    }
    SheetMenu {
        id: menu

        pane: root
    }

    ExcelNotice {
        anchors.fill: parent
        z: 1
        pane: root
    }

    // ---- foot --------------------------------------------------------
    Item {
        id: foot

        x: header.x
        y: parent.height - height - Tokens.t(12)
        width: header.width
        height: Math.max(total.implicitHeight, note.implicitHeight)

        readonly property var sums: root.sheet.revision >= 0 ? root.sheet.summary(root.firstRow, root.firstColumn, root.lastRow, root.lastColumn) : ({})

        Txt {
            id: note

            objectName: "spreadsheetNote"
            width: Math.max(0, parent.width - total.width - Tokens.t(16))
            elide: Text.ElideRight
            text: root.said !== "" ? "NOT DONE: " + root.said : root.sheet.working ? "Working out the formulas" : root.sheet.revision >= 0 && root.sheet.isFixed(root.row, root.column) ? "Not worked out here: this is the value Excel saved" : root.sheet.usedRows + " rows, " + root.sheet.usedColumns + " columns"
            label: true
            color: root.said !== "" ? Colours.hazard : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            id: total

            objectName: "spreadsheetSums"
            anchors.right: parent.right
            width: Math.min(implicitWidth, foot.width)
            elide: Text.ElideRight
            // (one cell says itself)
            text: (foot.sums.cells ?? 0) < 2 ? "" : ((foot.sums.numbers ?? 0) === 0 ? [] : ["SUM " + foot.sums.sum, "AVG " + foot.sums.average, "MIN " + foot.sums.least, "MAX " + foot.sums.most]).concat(["COUNT " + foot.sums.cells], foot.sums.working ? ["…"] : []).join("  ·  ")
            label: true
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
        }
    }
}
