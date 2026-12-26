// modules/radios/BluetoothWindow.qml
import QtQuick
import qs.config
import qs.components

// BLUETOOTH SETTINGS in a window of its own (BluetoothPane.qml is what it shows; the
// settings window shows the same as a page).
//   crit-shell ipc call bluetooth-window toggle | open | close
AppWindow {
    id: win

    app: "bluetooth"
    shows: pane
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))

    BluetoothPane {
        id: pane

        anchors.fill: parent
    }
}
