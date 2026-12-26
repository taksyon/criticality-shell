// modules/hardware/HardwareWindow.qml
import QtQuick
import qs.config
import qs.components

// THE PENETRATIONS in a window of their own (HardwarePane.qml is what it
// shows): each port of the machine and what it can do.
//   crit-shell ipc call hardware toggle | open | close
AppWindow {
    id: win

    app: "hardware"
    shows: pane
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(380))

    HardwarePane {
        id: pane

        anchors.fill: parent
    }
}
