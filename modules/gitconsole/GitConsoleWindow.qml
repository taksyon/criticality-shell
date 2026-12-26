// modules/gitconsole/GitConsoleWindow.qml
import QtQuick
import qs.config
import qs.components

// CONFIGURATION CONTROL, the git console, in a window of its own
// (GitConsolePane.qml is what it shows): one repository's changes,
// branches and history.
//   crit-shell ipc call gitconsole toggle | open [path] | close
AppWindow {
    id: win

    app: "gitconsole"
    shows: pane
    minimumSize: Qt.size(Tokens.t(900), Tokens.t(380))

    GitConsolePane {
        id: pane

        anchors.fill: parent
    }
}
