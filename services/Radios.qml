// services/Radios.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Criticality

// Bluetooth's power switch, and Blueman's tools where it is installed.
//
// Powering the adapter on through BlueZ fails while the radio is
// soft-blocked (rfkill: airplane mode, a laptop's radio key, a block left
// from the last session), so `setBluetooth(true)` lifts the block first and
// then asks, a few times, until the adapter has come up.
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
