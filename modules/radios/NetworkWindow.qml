// modules/radios/NetworkWindow.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// NETWORK SETTINGS in a window of its own (NetworkPane.qml is what it shows; the
// settings window shows the same as a page).
//   crit-shell ipc call network-window toggle | open | close
AppWindow {
    id: win

    app: "network"
    shows: pane
    minimumSize: Qt.size(Tokens.t(760), Tokens.t(380))

    NetworkPane {
        id: pane

        anchors.fill: parent
    }

    // a profile the network panel wants shown (Network.showProfile)
    function sought(): void {
        if (Network.profileSought === "")
            return;
        pane.show(Network.profileSought);
        Network.profileSought = "";
    }
    Component.onCompleted: sought()
    Connections {
        target: Network

        function onProfileSoughtChanged(): void {
            win.sought();
        }
    }
}
