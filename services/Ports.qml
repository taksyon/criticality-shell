// services/Ports.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// The port map of the penetrations window: the machine's own sockets,
// where each is on its case and what is plugged into it
// (modules/hardware/PortMap.qml). The plugin's LaptopPorts reads them, from
// udev's and ALSA's events and only while the window is open;
// PortCalibration holds the steps of finding where they are. A layout made
// by hand is in $XDG_CONFIG_HOME/criticality/ports, one file a model;
// those the shell has are in assets/ports (README.md there: the format).
//   crit-shell ipc call ports dump | calibrate | exportTo <path>
Singleton {
    id: root

    readonly property LaptopPorts map: LaptopPorts {
        running: Hardware.open
        shippedDir: Quickshell.shellDir + "/assets/ports"
        userDir: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/criticality/ports"
    }
    readonly property PortCalibration wizard: PortCalibration {
        ports: root.map
        onDetected: Sounds.play("usb-in")
        onPlacedOne: Sounds.play("ack")
        onSaved: Toasts.show("Port layout saved", "The port map shows it from now on.", "cable", "ok", -1)
    }
    readonly property bool calibrating: wizard.step !== "idle"

    // a calibration asked for before the ports were read
    property bool wanted: false

    function calibrate(): void {
        ShellApps.find("hardware").open();
        if (Hardware.pane)
            Hardware.pane.picked = "map";
        if (map.reads > 0)
            wizard.begin();
        else
            wanted = true;
    }

    Connections {
        target: root.map
        function onScanned(): void {
            if (root.wanted && Hardware.open) {
                root.wanted = false;
                root.wizard.begin();
            }
        }
    }
    // the window shut in the middle of it: nothing was saved, nothing is kept
    Connections {
        target: Hardware
        function onOpenChanged(): void {
            if (!Hardware.open) {
                root.wanted = false;
                root.wizard.cancel();
            }
        }
    }

    // ---- words and icons -------------------------------------------------
    readonly property var types: [
        {
            v: "usb-a",
            l: "USB-A",
            icon: "usb"
        },
        {
            v: "usb-c",
            l: "USB-C",
            icon: "cable"
        },
        {
            v: "audio",
            l: "Headphones",
            icon: "headphones"
        },
        {
            v: "hdmi",
            l: "HDMI",
            icon: "tv"
        },
        {
            v: "displayport",
            l: "DisplayPort",
            icon: "monitor"
        },
        {
            v: "ethernet",
            l: "Ethernet",
            icon: "settings_ethernet"
        },
        {
            v: "sd",
            l: "SD card",
            icon: "sd_card"
        },
        {
            v: "power",
            l: "Power",
            icon: "power"
        },
        {
            v: "other",
            l: "Other",
            icon: "help"
        }
    ]
    // what most people have near to hand, for each
    readonly property var tries: ({
            "usb-a": "A mouse, keyboard or headset dongle, or a USB drive",
            "usb-c": "A USB-C drive, a phone with a data cable, or a USB-A thing on an adapter",
            "audio": "Any wired headphones or earbuds",
            "hdmi": "A screen or a TV that is on",
            "displayport": "A screen that is on",
            "ethernet": "A network cable with its other end plugged in",
            "sd": "Any SD card",
            "power": "The charger"
        })
    function typeOf(v: string): var {
        return types.find(t => t.v === v) ?? types[types.length - 1];
    }
    // "Left side, 35% of the way from the hinge"
    function spot(side: string, position: real): string {
        const far = Math.round(position * 100) + "%";
        return side === "left" || side === "right" ? `${side === "left" ? "Left" : "Right"} side, ${far} of the way from the hinge` : side === "back" || side === "front" ? `${side === "back" ? "Back" : "Front"} edge, ${far} of the way from the left` : "Position unknown";
    }
    // how sure the place is
    function sure(p: var): string {
        return p.positionSource === "user" ? "Position confirmed by you" : p.positionSource === "shipped" ? "Position from the shell's layout for this model, not confirmed" : p.positionSource === "firmware" ? "Approximate, reported by firmware" + (p.orderKnown ? "" : "; the order of the ports beside it isn't known") : "Position unknown" + (p.hint ? `; the sound card's setup says ${p.hint}` : "");
    }
    // what may not show in it yet, and what to try ("": all of it shows)
    function lacks(p: var): string {
        return p.missingHalf === "usb3" ? "USB 3 devices may not show as connected here until you also try a USB 3 drive or hub in this port." : p.missingHalf === "usb2" ? "A mouse, a dongle or another USB 2 device may not show by name here until you also try one in this port." : p.missingHalf === "both" ? "Only power or a screen has been seen here: USB devices may not show by name until you also try one in this port." : "";
    }
    // what is in it
    function state(p: var): string {
        return p.connected ? [p.deviceName, p.speed].filter(s => s).join("  ·  ") : p.mapped ? "Empty" : "Placed by hand: no live state";
    }

    IpcHandler {
        target: "ports"

        // the machine's ports as the kernel, the firmware and the layouts
        // give them, as text
        function dump(): string {
            return root.map.dump();
        }
        // open the port map and start placing the ports
        function calibrate(): string {
            root.calibrate();
            return "calibrating";
        }
        // write the calibrated layout to a file or a directory (a whole
        // path), to share with others who have this model
        function exportTo(path: string): string {
            return root.map.exportLayout(path) || "written";
        }
    }
}
