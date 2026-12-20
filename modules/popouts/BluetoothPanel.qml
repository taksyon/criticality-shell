// modules/popouts/BluetoothPanel.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import qs.config
import qs.services
import qs.components

// BLUETOOTH: adapter power, a scan switch, and devices (connected first,
// then paired, then the rest). Click a device to connect or disconnect.
// Where Blueman is installed, its tools follow: what its tray applet's menu
// offers, so the applet's own icon can be left out of the tray
// (bar.tray.hidden).
Panel {
    id: root

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    readonly property var devices: Bluetooth.devices.values.slice().sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || a.name.localeCompare(b.name))

    // the Bluetooth window is opening: the popout can go
    signal done

    title: "Bluetooth"
    tag: root.adapter?.name ?? "NO ADAPTER"
    accent: Colours.blue

    // a tool's row with the longest name on it, as ListRow lays one out:
    // margins, icon, gap, text
    readonly property real toolWidth: Tokens.s(10) * 3 + Tokens.s(17) + Math.ceil(toolName.advanceWidth)

    TextMetrics {
        id: toolName

        text: "Send files…"
        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.body
        font.weight: Font.Medium
    }

    ColumnLayout {
        // (wider when the tools need it: the text grows before the plates do)
        width: Math.max(Tokens.s(320), Radios.blueman ? root.toolWidth * 2 + tools.columnSpacing : 0)
        spacing: Tokens.s(10)

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.s(8)

            Icon {
                text: root.adapter?.enabled ? "bluetooth" : "bluetooth_disabled"
                fill: 1
                size: 22
                color: root.adapter?.enabled ? Colours.blue : Colours.engraving
            }
            Txt {
                Layout.fillWidth: true
                text: root.adapter?.enabled ? (root.adapter.discovering ? "SCANNING…" : root.devices.filter(d => d.connected).length + " CONNECTED") : Radios.busy ? "POWERING UP…" : "POWERED DOWN"
                label: true
                color: root.adapter?.enabled ? Colours.text : Colours.engraving
            }
            KeySwitch {
                visible: !!root.adapter?.enabled
                checked: !!root.adapter?.discovering
                onText: "SCAN"
                offText: "SCAN"
                colour: Colours.blue
                onToggled: c => root.adapter.discovering = c
            }
            KeySwitch {
                checked: !!root.adapter?.enabled
                colour: Colours.blue
                onToggled: c => Radios.setBluetooth(c)
            }
        }

        Divider {
            Layout.fillWidth: true
            visible: list.count > 0
        }

        Repeater {
            id: list

            model: root.adapter?.enabled ? root.devices.slice(0, 8) : []

            ListRow {
                required property BluetoothDevice modelData

                Layout.fillWidth: true
                icon: modelData.icon.includes("headset") || modelData.icon.includes("audio") ? "headphones" : modelData.icon.includes("phone") ? "smartphone" : modelData.icon.includes("input") ? "keyboard" : "bluetooth"
                text: modelData.name || modelData.address
                detail: modelData.connected ? "CONNECTED" : modelData.pairing ? "PAIRING" : modelData.paired ? "PAIRED" : "AVAILABLE"
                trailing: modelData.batteryAvailable ? Math.round(modelData.battery * 100) + "%" : ""
                active: modelData.connected
                busy: modelData.state === BluetoothDeviceState.Connecting || modelData.state === BluetoothDeviceState.Disconnecting
                accent: Colours.blue
                onClicked: {
                    if (modelData.connected)
                        modelData.disconnect();
                    else
                        modelData.connect();
                }
            }
        }

        Divider {
            Layout.fillWidth: true
        }
        ListRow {
            Layout.fillWidth: true
            icon: "tune"
            text: "Bluetooth settings…"
            detail: "ADAPTERS · DEVICES"
            accent: Colours.blue
            onClicked: {
                ShellState.bluetoothWindowOpen = true;
                root.done();
            }
        }

        // ---- Blueman's tools ---------------------------------------------
        Divider {
            Layout.fillWidth: true
            visible: Radios.blueman
        }
        GridLayout {
            id: tools

            visible: Radios.blueman
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Tokens.s(4)
            rowSpacing: 2

            Tool {
                icon: "send"
                text: "Send files…"
                enabled: !!root.adapter?.enabled
                onClicked: Radios.open("sendto")
            }
            Tool {
                icon: "devices"
                text: "Devices…"
                onClicked: Radios.open("manager")
            }
            Tool {
                icon: "settings_input_antenna"
                text: "Adapters…"
                onClicked: Radios.open("adapters")
            }
            Tool {
                icon: "lan"
                text: "Services…"
                onClicked: Radios.open("services")
            }
            Tool {
                icon: "extension"
                text: "Plugins…"
                onClicked: Radios.openPlugins()
            }
        }
    }

    component Tool: ListRow {
        Layout.fillWidth: true
        Layout.preferredWidth: Tokens.s(158)
        accent: Colours.blue
    }
}
