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
    // the settings window's share of the screen (settings.size), but never
    // under three quarters of its width: two panes side by side want room
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * Math.max(0.75, share)))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * Math.max(0.7, share)))
    // narrower than about 1000 the places go to icons, under 640 one pane
    // shows at a time (FilesPane)
    minimumSize: Qt.size(Tokens.t(560), Tokens.t(480))

    onClosed: Files.windowOpen = false

    FilesPane {
        anchors.fill: parent
        // unloaded, not hidden: the docked terminal's shell goes with it
        onDismissed: Files.windowOpen = false
    }
}
