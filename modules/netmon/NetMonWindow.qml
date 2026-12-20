// modules/netmon/NetMonWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// THE EFFLUENT MONITOR in a window of its own (NetMonPane.qml is what it
// shows). The apparatus rack opens it, and the annunciator's EFFLUENT
// RADIATION HI window from its report.
//   crit-shell ipc call netmon toggle | open | close | status
FloatingWindow {
    id: win

    title: "Effluent monitor"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(900), Tokens.t(560))

    onClosed: NetMon.windowOpen = false

    NetMonPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
