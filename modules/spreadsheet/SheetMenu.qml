// modules/spreadsheet/SheetMenu.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.modules.settings

// The spreadsheet's menu, for the block picked in `pane`
// (SpreadsheetPane.qml): the clipboard, filling, and rows and columns put
// in and taken out. With whole columns picked there are no rows to speak
// of, and the other way round.
SetMenu {
    id: menu

    required property var pane
    readonly property var sheet: pane.sheet
    readonly property bool able: !sheet.locked && !sheet.loading
    readonly property int rows: pane.lastRow - pane.firstRow + 1
    readonly property int columns: pane.lastColumn - pane.firstColumn + 1
    readonly property bool byRows: able && pane.whole !== "columns"
    readonly property bool byColumns: able && pane.whole !== "rows"

    function many(n: int, one: string): string {
        return n === 1 ? one : n + " " + one + "s";
    }

    component Act: T.Action {
        property string glyph: ""
        property string keys: ""
    }

    rowHeight: Tokens.t(28)
    glyphs: true
    implicitWidth: Tokens.t(280)
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    onClosed: pane.takeKeys()

    Act {
        text: "Cut"
        glyph: "content_cut"
        keys: "Ctrl+X"
        enabled: menu.able
        onTriggered: menu.pane.copy(true)
    }
    Act {
        text: "Copy"
        glyph: "content_copy"
        keys: "Ctrl+C"
        onTriggered: menu.pane.copy(false)
    }
    Act {
        text: "Paste"
        glyph: "content_paste"
        keys: "Ctrl+V"
        enabled: menu.able
        onTriggered: menu.pane.paste()
    }
    Act {
        text: "Clear"
        glyph: "backspace"
        keys: "Del"
        enabled: menu.able
        onTriggered: menu.pane.clear()
    }
    SetMenuSeparator {}
    Act {
        text: "Fill down"
        glyph: "south"
        keys: "Ctrl+D"
        enabled: menu.able
        onTriggered: menu.pane.fill(true)
    }
    Act {
        text: "Fill right"
        glyph: "east"
        keys: "Ctrl+R"
        enabled: menu.able
        onTriggered: menu.pane.fill(false)
    }
    SetMenuSeparator {}
    Act {
        text: "Insert " + menu.many(menu.rows, "row") + " above"
        glyph: "add"
        enabled: menu.byRows
        onTriggered: menu.sheet.insertRows(menu.pane.firstRow, menu.rows)
    }
    Act {
        text: "Insert " + menu.many(menu.rows, "row") + " below"
        glyph: "add"
        enabled: menu.byRows
        onTriggered: menu.sheet.insertRows(menu.pane.lastRow + 1, menu.rows)
    }
    Act {
        text: "Insert " + menu.many(menu.columns, "column") + " before"
        glyph: "add"
        enabled: menu.byColumns
        onTriggered: menu.sheet.insertColumns(menu.pane.firstColumn, menu.columns)
    }
    Act {
        text: "Insert " + menu.many(menu.columns, "column") + " after"
        glyph: "add"
        enabled: menu.byColumns
        onTriggered: menu.sheet.insertColumns(menu.pane.lastColumn + 1, menu.columns)
    }
    SetMenuSeparator {}
    Act {
        text: "Delete " + menu.many(menu.rows, "row")
        glyph: "delete"
        enabled: menu.byRows
        onTriggered: menu.sheet.removeRows(menu.pane.firstRow, menu.rows)
    }
    Act {
        text: "Delete " + menu.many(menu.columns, "column")
        glyph: "delete"
        enabled: menu.byColumns
        onTriggered: menu.sheet.removeColumns(menu.pane.firstColumn, menu.columns)
    }
    SetMenuSeparator {}
    Act {
        text: "Fit the width to the text"
        glyph: "width"
        onTriggered: menu.pane.fit()
    }
}
