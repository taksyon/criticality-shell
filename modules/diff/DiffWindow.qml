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
    shows: pane
    minimumSize: Qt.size(Tokens.t(720), Tokens.t(380))

    DiffPane {
        id: pane

        anchors.fill: parent
    }
}
