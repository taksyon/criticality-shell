// modules/diff/DiffWindow.qml
import QtQuick
import qs.config
import qs.components

// THE CHANNEL CHECK in a window of its own (DiffPane.qml is what it
// shows): two files, or a file and a git revision of it, side by side.
//   crit-shell ipc call diff toggle | open <a> <b> | revision <file> <rev> | close
AppWindow {
    id: win

    app: "diff"
    minimumSize: Qt.size(Tokens.t(720), Tokens.t(420))

    DiffPane {
        anchors.fill: parent
    }
}
