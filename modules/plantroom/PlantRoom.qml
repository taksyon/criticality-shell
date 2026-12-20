// modules/plantroom/PlantRoom.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// THE PLANT ROOM in a window of its own (PlantPane.qml is what it shows; the
// settings window shows the same as a page).
//   crit-shell ipc call plant-room toggle | open | close
FloatingWindow {
    id: win

    title: "Plant room"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(900), Tokens.t(560))

    onClosed: ShellState.plantRoomOpen = false

    PlantPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
