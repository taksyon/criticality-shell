// services/Radios.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import Criticality

// Bluetooth's power switch, and Blueman's tools where it is installed.
//
// Powering the adapter on through BlueZ fails while the radio is
// soft-blocked (rfkill: airplane mode, a laptop's radio key, a block left
// from the last session), so `setBluetooth(true)` lifts the block first and
// then asks, a few times, until the adapter has come up.
//
// `battery(device)` is a connected device's charge in percent, from BlueZ
// where it has one (a headset's comes there through PipeWire), else from
// UPower's entry for the same address (a pad or keyboard whose battery only
// the kernel reads). Both are followed by their change signals: a binding
// that calls it is worked out again as the level moves, and nothing asks.
//
// `blueman` is true when Blueman's programs are on the PATH; the Bluetooth
// panel then offers what its tray applet's menu does (send files, the
// device manager, adapters, local services, the applet's plugins).
Singleton {
    id: root

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    property bool blueman: false
    // powering on: the block is being lifted, or the adapter is coming up
    readonly property bool busy: unblock.running || retry.running

    // at or under these a device's charge is shown as low, and as nearly out
    readonly property int batteryLow: 20
    readonly property int batteryOut: 10

    // a connected device's charge, 0 to 100; -1 where nothing reports one
    function battery(device: var): int {
        return batteryAmong(device, UPower.devices.values);
    }

    // the same, with UPower's devices handed in
    function batteryAmong(device: var, supplies: var): int {
        if (!device || !device.connected)
            return -1;
        if (device.batteryAvailable)
            return Math.max(0, Math.min(100, Math.round(device.battery * 100)));
        // UPower names a Bluetooth device by its address: in BlueZ's path
        // (dev_AA_BB_...) or in the kernel's name for it (hid-aa:bb:...-battery)
        const address = (device.address ?? "").toLowerCase();
        if (address.length < 17)
            return -1;
        for (const s of supplies ?? []) {
            if (!s || !s.ready || s.isLaptopBattery)
                continue;
            if ((s.nativePath ?? "").toLowerCase().replace(/_/g, ":").includes(address))
                return Math.max(0, Math.min(100, Math.round(s.percentage * 100)));
        }
        return -1;
    }

    // the glyph a charge is shown by
    function batteryIcon(level: int): string {
        return level < 0 ? "" : level <= batteryLow ? "battery_alert" : "battery_full";
    }

    function setBluetooth(on: bool): void {
        retry.stop();
        if (!adapter)
            return;
        if (!on) {
            adapter.enabled = false;
            return;
        }
        retry.tries = 0;
        unblock.running = true;
    }

    // one of Blueman's windows: "sendto", "manager", "adapters", "services"
    function open(tool: string): void {
        Quickshell.execDetached(["blueman-" + tool]);
    }

    // the applet's plugin dialog, when the applet is running
    function openPlugins(): void {
        Quickshell.execDetached(["busctl", "--user", "call", "org.blueman.Applet", "/org/blueman/Applet", "org.blueman.Applet", "OpenPluginDialog"]);
    }

    Process {
        id: unblock

        command: ["rfkill", "unblock", "bluetooth"]
        onExited: code => {
            if (code !== 0)
                Logger.warn("bluetooth", "rfkill unblock bluetooth failed, exit " + code);
            retry.start();
        }
    }

    Timer {
        id: retry

        property int tries: 0

        interval: 350
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const a = root.adapter;
            if (!a || a.enabled || tries >= 8) {
                if (a && !a.enabled)
                    Toasts.show("Bluetooth", "The adapter wouldn't power on", "bluetooth_disabled", "warn", -1, "panel:bluetooth");
                stop();
                return;
            }
            tries++;
            a.enabled = true;
        }
    }

    Process {
        running: true
        command: ["sh", "-c", "command -v blueman-manager >/dev/null"]
        onExited: code => root.blueman = code === 0
    }
}
