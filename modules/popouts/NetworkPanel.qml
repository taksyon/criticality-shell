pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
// qualified: its `Network` type would hide the Network service below
import Quickshell.Networking as QsNet
import qs.config
import qs.services
import qs.components

// NETWORK ("grid tie"): wired link, the Wi-Fi switch, and nearby networks by
// signal. Known and open networks connect on click; for a new secured one
// the row opens a terminal on nmtui.
Panel {
    id: root

    title: "Network"
    tag: "GRID TIE"
    accent: Network.connected ? Colours.coolant : Colours.accent

    Component.onCompleted: Network.setScanning(true)
    Component.onDestruction: Network.setScanning(false)

    ColumnLayout {
        width: 340
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Icon {
                text: Network.icon
                fill: 1
                size: 22
                color: Network.connected ? Colours.coolant : Colours.accent
            }
            Column {
                Layout.fillWidth: true

                Txt {
                    text: Network.connected ? "SYNCHRONISED" : "ISLANDED"
                    color: Network.connected ? Colours.coolant : Colours.accent
                    font.pixelSize: Tokens.font.small
                    font.weight: Font.Bold
                    font.letterSpacing: Tokens.font.tracking
                }
                Txt {
                    width: parent.width
                    text: Network.connected ? Network.name : "no connection"
                    elide: Text.ElideRight
                    label: true
                    font.pixelSize: Tokens.font.tiny
                }
            }
            KeySwitch {
                visible: !!Network.wifiDevice
                checked: Network.wifiEnabled
                onText: "WIFI"
                offText: "WIFI"
                onToggled: c => Network.setWifiEnabled(c)
            }
        }

        ListRow {
            Layout.fillWidth: true
            visible: !!Network.wiredDevice
            icon: "lan"
            text: Network.wiredDevice?.name ?? "Ethernet"
            detail: Network.ethernet ? "LINKED" : "NO CARRIER"
            active: Network.ethernet
        }

        Divider {
            Layout.fillWidth: true
            visible: networks.count > 0
        }

        Txt {
            visible: networks.count > 0
            text: "IN RANGE"
            label: true
            font.pixelSize: Tokens.font.tiny
        }

        Repeater {
            id: networks

            model: Network.wifiEnabled ? Network.wifiNetworks.slice().sort((a, b) => (b.connected - a.connected) || (b.signalStrength - a.signalStrength)).slice(0, 8) : []

            ListRow {
                required property var modelData
                readonly property bool secured: modelData.security !== QsNet.WifiSecurityType.Open && modelData.security !== QsNet.WifiSecurityType.Owe

                Layout.fillWidth: true
                icon: Network.strengthIcon(modelData.signalStrength)
                text: modelData.name
                detail: modelData.connected ? "CONNECTED" : modelData.known ? "KNOWN" : secured ? "SECURED" : "OPEN"
                trailing: Math.round(modelData.signalStrength * 100) + "%"
                active: modelData.connected
                busy: modelData.stateChanging
                onClicked: {
                    if (modelData.connected)
                        modelData.disconnect();
                    else if (modelData.known || !secured)
                        modelData.connect();
                    else
                        Quickshell.execDetached(["sh", "-c", "${TERMINAL:-foot} -e nmtui-connect " + JSON.stringify(modelData.name)]);
                }
            }
        }
    }
}
