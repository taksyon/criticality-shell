// modules/processes/ProcessesWindow.qml
import QtQuick
import qs.config
import qs.components

// EVERY PROCESS in a window of its own (ProcessesPane.qml is what it shows).
// The FUEL CHANNELS panel opens it from its header.
//   crit-shell ipc call processes toggle | open | close
AppWindow {
    id: win

    app: "processes"
    shows: pane
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))

    ProcessesPane {
        id: pane

        anchors.fill: parent
    }
}
