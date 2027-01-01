// modules/pictures/PictureWindow.qml
import QtQuick
import qs.config
import qs.components

// RADIOGRAPHY in a window of its own (PicturePane.qml is what it
// shows): the picture viewer.
//   crit-shell ipc call pictures toggle | open <path> | next | previous | close
AppWindow {
    id: win

    app: "pictures"
    shows: pane
    // (the picture's own zoom, over the whole glass: PicturePane)
    pinchable: false
    minimumSize: Qt.size(Tokens.t(480), Tokens.t(320))

    PicturePane {
        id: pane

        anchors.fill: parent
    }
}
