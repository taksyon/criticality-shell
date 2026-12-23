// modules/shiftlog/ShiftLogWindow.qml
import QtQuick
import qs.config
import qs.components

// THE SHIFT LOG in a window of its own (ShiftLogPane.qml is what it shows).
//   crit-shell ipc call shiftlog toggle | open | close | today | show <day>
AppWindow {
    id: win

    app: "shiftlog"
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(540))

    ShiftLogPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
