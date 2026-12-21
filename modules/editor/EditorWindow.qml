// modules/editor/EditorWindow.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// PROCEDURES, the text editor, in a window of its own (EditorPane.qml is
// what it shows; it sits here while the window holds it). Closing the
// window loses nothing: the editor is parked with its files and its vty,
// and comes back as it was.
//   crit-shell ipc call editor toggle | open [path] | close
FloatingWindow {
    id: win

    title: "Procedures"
    color: Colours.base
    readonly property real share: Math.sqrt(Math.max(0.1, Math.min(0.9, Config.settings.size)))
    implicitWidth: Math.max(minimumSize.width, Math.round((screen?.width ?? Tokens.t(2160)) * share))
    implicitHeight: Math.max(minimumSize.height, Math.round((screen?.height ?? Tokens.t(1480)) * share))
    minimumSize: Qt.size(Tokens.t(1100), Tokens.t(620))

    onClosed: Procedures.windowOpen = false

    EditorSeat {
        anchors.fill: parent
        objectName: "window"
        wanted: true
    }
}
