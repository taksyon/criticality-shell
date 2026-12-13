pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Networking

// Summary of the NetworkManager state for the bar lamp and popout.
Singleton {
    id: root

    readonly property var devices: Networking.devices.values
    readonly property var wifiDevice: devices.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var wiredDevice: devices.find(d => d.type === DeviceType.Wired) ?? null

    readonly property bool ethernet: !!wiredDevice?.connected
    readonly property var wifiNetworks: wifiDevice ? wifiDevice.networks.values : []
    readonly property var activeWifi: wifiNetworks.find(n => n.connected) ?? null
    readonly property bool connected: ethernet || !!activeWifi
    readonly property real strength: activeWifi?.signalStrength ?? 0
    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property string name: ethernet ? (wiredDevice?.name ?? "Ethernet") : (activeWifi?.name ?? "")

    function strengthIcon(s: real): string {
        if (s >= 0.75)
            return "signal_wifi_4_bar";
        if (s >= 0.5)
            return "network_wifi_3_bar";
        if (s >= 0.25)
            return "network_wifi_2_bar";
        return "network_wifi_1_bar";
    }

    readonly property string icon: ethernet ? "lan" : activeWifi ? strengthIcon(strength) : wifiEnabled ? "signal_wifi_statusbar_not_connected" : "signal_wifi_off"

    function setWifiEnabled(on: bool): void {
        Networking.wifiEnabled = on;
    }

    // scan while the popout is open
    function setScanning(on: bool): void {
        if (wifiDevice)
            wifiDevice.scannerEnabled = on;
    }
}
