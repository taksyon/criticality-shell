// modules/displays/DisplaysWindow.qml
import QtQuick
import qs.config
import qs.components

// THE DISPLAYS in a window of its own (DisplaysPane.qml is what it shows; the
// settings window shows the same as a page).
//   crit-shell ipc call displays toggle | open | close
AppWindow {
    id: win

    app: "displays"
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(540))

    DisplaysPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
