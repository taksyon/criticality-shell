// modules/storage/StorageWindow.qml
import QtQuick
import qs.config
import qs.components

// THE SPENT FUEL POOL in a window of its own (StoragePane.qml is what it
// shows): what fills a filesystem.
//   crit-shell ipc call storage toggle | open [mount] | close
AppWindow {
    id: win

    app: "storage"
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(540))

    StoragePane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
