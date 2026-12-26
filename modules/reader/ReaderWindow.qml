// modules/reader/ReaderWindow.qml
import QtQuick
import qs.config
import qs.components

// DOCUMENT CONTROL, the Markdown reader, in a window of its own
// (ReaderPane.qml is what it shows).
//   crit-shell ipc call reader toggle | open | close | file <path>
AppWindow {
    id: win

    app: "reader"
    shows: pane
    firstWidth: Math.min(Tokens.t(900), Math.round((screen?.width ?? 1600) * 0.6))
    firstHeight: Math.min(Tokens.t(1000), Math.round((screen?.height ?? 1000) * 0.85))
    minimumSize: Qt.size(Tokens.t(480), Tokens.t(360))

    ReaderPane {
        id: pane

        anchors.fill: parent
    }
}
