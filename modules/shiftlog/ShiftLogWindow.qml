// modules/shiftlog/ShiftLogWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// THE SHIFT LOG in a window of its own (ShiftLogPane.qml is what it shows).
//   crit-shell ipc call shiftlog toggle | open | close | today | show <day>
FloatingWindow {
    id: win

    title: "Shift Log"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(540))

    onClosed: ShiftLog.windowOpen = false

    ShiftLogPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
