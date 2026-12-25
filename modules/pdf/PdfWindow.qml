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
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))

    PdfPane {
        anchors.fill: parent
    }
}
