// modules/spreadsheet/SpreadsheetWindow.qml
import QtQuick
import qs.config
import qs.components

// HEAT BALANCE, the spreadsheet, in a window of its own
// (SpreadsheetPane.qml is what it shows).
//   crit-shell ipc call spreadsheet toggle | open | close | file <path>
AppWindow {
    id: win

    app: "spreadsheet"
    shows: pane
    firstWidth: Math.min(Tokens.t(1300), Math.round((screen?.width ?? 1600) * 0.75))
    firstHeight: Math.min(Tokens.t(900), Math.round((screen?.height ?? 1000) * 0.8))
    minimumSize: Qt.size(Tokens.t(480), Tokens.t(360))

    SpreadsheetPane {
        id: pane

        anchors.fill: parent
    }
}
