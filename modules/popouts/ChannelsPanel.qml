// modules/popouts/ChannelsPanel.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// FUEL CHANNELS on a panel of its own (`ipc call bar open channels`); the
// dashboard's performance page shows the same list on its tray. See
// ChannelsList. The key in the header opens every process in a window
// (modules/processes).
Panel {
    id: root

    // back to the core monitor
    signal go(string name)

    title: "Fuel Channels"
    tag: Channels.total + " LOADED"
    accent: Colours.coolant
    action: "open_in_full"
    onActionRequested: ShellApps.find("processes").open()

    ChannelsList {
        width: Tokens.s(420)
        back: true
        onGoBack: root.go("core")
    }
}
