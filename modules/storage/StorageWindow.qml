// modules/storage/StorageWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// THE SPENT FUEL POOL in a window of its own (StoragePane.qml is what it
// shows): what fills a filesystem.
//   crit-shell ipc call storage toggle | open [mount] | close
FloatingWindow {
    id: win

    title: "Spent fuel pool"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(540))

    onClosed: Storage.open = false

    StoragePane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
