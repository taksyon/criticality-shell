// modules/files/FilesWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// FUEL HANDLING in a window of its own (FilesPane.qml is what it shows).
//   crit-shell ipc call files toggle | open [dir] | close
FloatingWindow {
    id: win

    title: "Fuel handling"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(1100), Tokens.t(560))

    onClosed: Files.windowOpen = false

    FilesPane {
        anchors.fill: parent
        // unloaded, not hidden: the docked terminal's shell goes with it
        onDismissed: Files.windowOpen = false
    }
}
