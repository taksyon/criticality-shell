// modules/radios/BluetoothWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// BLUETOOTH SETTINGS in a window of its own (BluetoothPane.qml is what it shows; the
// settings window shows the same as a page).
//   crit-shell ipc call bluetooth-window toggle | open | close
FloatingWindow {
    id: win

    title: "Bluetooth settings"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(480))

    onClosed: ShellState.bluetoothWindowOpen = false

    BluetoothPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
