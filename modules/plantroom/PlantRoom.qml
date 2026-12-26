// modules/plantroom/PlantRoom.qml
import QtQuick
import qs.config
import qs.components

// THE PLANT ROOM in a window of its own (PlantPane.qml is what it shows; the
// settings window shows the same as a page).
//   crit-shell ipc call plant-room toggle | open | close
AppWindow {
    id: win

    app: "plant"
    shows: pane
    minimumSize: Qt.size(Tokens.t(900), Tokens.t(380))

    PlantPane {
        id: pane

        anchors.fill: parent
    }
}
