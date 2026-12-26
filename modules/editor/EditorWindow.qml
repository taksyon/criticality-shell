// modules/editor/EditorWindow.qml
import QtQuick
import qs.config
import qs.components

// PROCEDURES, the text editor, in a window of its own (EditorPane.qml is
// what it shows; it sits here while the window holds it). Closing the
// window loses nothing: the editor is parked with its files and its vty,
// and comes back as it was.
//   crit-shell ipc call editor toggle | open [path] | close
AppWindow {
    id: win

    app: "editor"
    // hidden, not gone, as a process of its own hides it: the editor is
    // parked as it is when the window goes
    property bool parked: false

    minimumSize: Qt.size(Tokens.t(1100), Tokens.t(380))

    EditorSeat {
        anchors.fill: parent
        objectName: "window"
        wanted: !win.parked
        host: win
    }
}
