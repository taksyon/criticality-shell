// modules/processes/ProcessesWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// EVERY PROCESS in a window of its own (ProcessesPane.qml is what it shows).
// The FUEL CHANNELS panel opens it from its header.
//   crit-shell ipc call processes toggle | open | close
FloatingWindow {
    id: win

    title: "Processes"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(480))

    onClosed: Processes.windowOpen = false

    ProcessesPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
