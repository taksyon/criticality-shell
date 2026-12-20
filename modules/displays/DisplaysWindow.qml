// modules/displays/DisplaysWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// THE DISPLAYS in a window of its own (DisplaysPane.qml is what it shows; the
// settings window shows the same as a page).
//   crit-shell ipc call displays toggle | open | close
FloatingWindow {
    id: win

    title: "Displays"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(540))

    onClosed: ShellState.displaysWindowOpen = false

    DisplaysPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
