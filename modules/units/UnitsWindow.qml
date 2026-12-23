// modules/units/UnitsWindow.qml
import QtQuick
import qs.config
import qs.components

// THE UNITS in a window of its own (UnitsPane.qml is what it shows).
//   crit-shell ipc call units toggle | open | close | show <unit>
AppWindow {
    id: win

    app: "units"
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(540))

    UnitsPane {
        anchors.fill: parent
        onDismissed: win.visible = false
    }
}
