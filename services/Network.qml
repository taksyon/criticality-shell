pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Networking

// Summary of the NetworkManager state for the bar lamp and popout.
Singleton {
    id: root

    readonly property var devices: Networking.devices.values
    // NetworkManager can list more than one of each: a Wi-Fi card also has
    // a Wi-Fi Direct device (p2p-dev-wlp…), and VirtualBox or Docker add
    // ethernet-like ones (left unmanaged by NetworkManager, so skipped).
    // Take the one that's connected, else the first.
    function pick(type: int): var {
        const all = devices.filter(d => d.type === type && d.nmManaged !== false);
        return all.find(d => d.connected) ?? all.find(d => !d.name.startsWith("p2p-")) ?? all[0] ?? null;
    }
    readonly property var wifiDevice: pick(DeviceType.Wifi)
    readonly property var wiredDevice: pick(DeviceType.Wired)

    readonly property bool ethernet: !!wiredDevice?.connected
    readonly property var wifiNetworks: wifiDevice ? wifiDevice.networks.values : []
    readonly property var activeWifi: wifiNetworks.find(n => n.connected) ?? null
    readonly property bool connected: ethernet || !!activeWifi || !!wifiDevice?.connected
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
