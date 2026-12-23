// modules/netmon/NetMonWindow.qml
import QtQuick
import qs.config
import qs.components

// THE EFFLUENT MONITOR in a window of its own (NetMonPane.qml is what it
// shows). The apparatus rack opens it, and the annunciator's EFFLUENT
// RADIATION HI window from its report.
//   crit-shell ipc call netmon toggle | open | close | status
AppWindow {
    id: win

    app: "netmon"
    minimumSize: Qt.size(Tokens.t(900), Tokens.t(560))

    NetMonPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
