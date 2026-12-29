// modules/hardware/HardwareWindow.qml
import QtQuick
import Quickshell.Wayland
import qs.config
import qs.services
import qs.components

// THE PENETRATIONS in a window of their own (HardwarePane.qml is what it
// shows): each port of the machine and what it can do.
//   crit-shell ipc call hardware toggle | open | close
AppWindow {
    id: win

    app: "hardware"
    shows: pane
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(380))

    // the screen stays on and unlocked while somebody goes from port to port
    // behind the machine, away from the keyboard (until nobody has been
    // heard of for so long that they must have left it)
    IdleInhibitor {
        window: win
        enabled: Ports.deskWizard.listening !== "" && !Ports.deskWizard.quiet
    }
    HardwarePane {
        id: pane

        anchors.fill: parent
    }
}
