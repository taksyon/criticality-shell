// modules/radios/NetworkWindow.qml
import QtQuick
import qs.config
import qs.components

// NETWORK SETTINGS in a window of its own (NetworkPane.qml is what it shows; the
// settings window shows the same as a page).
//   crit-shell ipc call network-window toggle | open | close
AppWindow {
    id: win

    app: "network"
    shows: pane
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))

    NetworkPane {
        id: pane

        anchors.fill: parent
    }
}
