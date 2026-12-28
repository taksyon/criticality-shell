// modules/pdf/PdfWindow.qml
import QtQuick
import qs.config
import qs.components

// RECORDS ROOM in a window of its own (PdfPane.qml is what it
// shows): the PDF reader.
//   crit-shell ipc call pdf toggle | open <path> | close
AppWindow {
    id: win

    app: "pdf"
    shows: pane
    // (the pages' own zoom, over the whole window: PdfPane)
    pinchable: false
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))

    PdfPane {
        id: pane

        anchors.fill: parent
    }
}
