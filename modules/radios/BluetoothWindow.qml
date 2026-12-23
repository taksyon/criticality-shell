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
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(480))

    BluetoothPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
