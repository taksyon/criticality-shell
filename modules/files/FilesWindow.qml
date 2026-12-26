// modules/files/FilesWindow.qml
import QtQuick
import qs.config
import qs.components

// FUEL HANDLING in a window of its own (FilesPane.qml is what it shows).
//   crit-shell ipc call files toggle | open [dir] | close
AppWindow {
    id: win

    app: "files"
    shows: pane
    // the settings window's share of the screen (settings.size), but never
    // under three quarters of its width: two panes side by side want room
    firstWidth: Math.round((screen?.width ?? Tokens.t(2160)) * Math.max(0.75, share))
    firstHeight: Math.round((screen?.height ?? Tokens.t(1480)) * Math.max(0.7, share))
    // narrower than about 1000 the places go to icons, under 640 one pane
    // shows at a time (FilesPane)
    minimumSize: Qt.size(Tokens.t(560), Tokens.t(380))

    FilesPane {
        id: pane

        anchors.fill: parent
        // unloaded, not hidden: the docked terminal's shell goes with it
        onDismissed: win.dismiss()
    }
}
