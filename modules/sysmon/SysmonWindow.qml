// modules/sysmon/SysmonWindow.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// THE PARAMETER DISPLAY in a window of its own (SysmonPane.qml is what it
// shows): the system monitor.
//   crit-shell ipc call sysmon toggle | open [tab] | close
AppWindow {
    id: win

    app: "sysmon"
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(420))

    onBackingWindowVisibleChanged: Sysmon.windowShown = backingWindowVisible
    Component.onCompleted: Sysmon.windowShown = backingWindowVisible
    Component.onDestruction: Sysmon.windowShown = false

    SysmonPane {
        anchors.fill: parent
    }
}
