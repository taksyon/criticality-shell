// modules/maps/MapsWindow.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// SITE SURVEY, the maps, in a window of its own (MapsPane.qml is what it
// shows).
//   crit-shell ipc call maps toggle | open | close
AppWindow {
    id: win

    app: "maps"
    // (a pinch is the map's; beside it, over the places, it does nothing)
    pinchable: false
    firstWidth: Math.min(Tokens.t(1300), Math.round((screen?.width ?? 1600) * 0.75))
    firstHeight: Math.min(Tokens.t(900), Math.round((screen?.height ?? 1000) * 0.8))
    minimumSize: Qt.size(Tokens.t(560), Tokens.t(380))

    MapsPane {
        anchors.fill: parent
        // (the network is asked for nothing while nobody can see it)
        seen: win.backingWindowVisible && Idle.watched && Journal.onView(Hypr.shellToplevel(win.title))
    }
}
