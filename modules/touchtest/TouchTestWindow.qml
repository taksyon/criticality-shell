// modules/touchtest/TouchTestWindow.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The touch test page in a window of its own (TouchTestPane.qml is what it
// shows): each finger on the screen, the gesture daemon's last gestures,
// the frame's touch zones and the on-screen keyboard's cue.
//   crit-shell ipc call touchtest toggle | open | close
AppWindow {
    id: win

    app: "touchtest"
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))
    firstWidth: Tokens.t(980)
    firstHeight: Tokens.t(620)

    TouchTestPane {
        anchors.fill: parent
    }
}
