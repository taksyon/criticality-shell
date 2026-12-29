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
// PortCalibration holds the steps of finding where they are, and
// DeskCalibration a desktop's. A layout made by hand is in
// $XDG_CONFIG_HOME/criticality/ports, one file a model (a desktop's in
// desktop/, by its parts); those the shell has are in assets/ports
// (README.md there: the formats).
//   crit-shell ipc call ports dump | calibrate | view <how> |
//       exportTo <path> | exportPart <part> <path>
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
    readonly property DeskCalibration deskWizard: DeskCalibration {
        ports: root.map
        onSaid: what => root.cue(what)
        onSaved: Toasts.show("Port layout saved", "The port map shows it from now on.", "cable", "ok", -1)
    }
    readonly property bool calibrating: wizard.step !== "idle" || deskWizard.step !== "idle"

    // Somebody behind the machine has these alone to go by, over the usb-in
    // every plug makes: one for "found", one for "not that", one for "still
    // waiting", one for "the next is left out". ("stays": the thing they went
    // to pull out must not be any more.)
    function cue(what: string): void {
        const by = {
            linked: "toast-ok",
            already: "toast-error",
            odd: "toast-error",
            several: "toast-error",
            stays: "toast-error",
            remind: "advisory",
            skipped: "lap",
            done: "reset"
        };
        Sounds.play(by[what] ?? "ack");
    }

    function start(): void {
        if (map.laptop)
            wizard.begin();
        else
            deskWizard.begin();
    }

    // a calibration asked for before the ports were read
    property bool wanted: false

    function calibrate(): void {
        ShellApps.find("hardware").open();
        if (Hardware.pane)
            Hardware.pane.picked = "map";
        if (map.reads > 0)
            start();
        else
            wanted = true;
    }

    Connections {
        target: root.map
        function onScanned(): void {
            if (root.wanted && Hardware.open) {
                root.wanted = false;
                root.start();
            }
        }
    }
    // the window shut in the middle of it: nothing was saved, nothing is kept
    // (but for a desktop's draft)
    Connections {
        target: Hardware
        function onOpenChanged(): void {
            if (!Hardware.open) {
                root.wanted = false;
                root.wizard.cancel();
                root.deskWizard.cancel();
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
    // those of a desktop besides, and how each is said on one
    readonly property var deskTypes: types.slice(0, -1).map(t => t.v === "audio" ? {
            v: "audio",
            l: "Audio",
            icon: "headphones"
        } : t).concat([
        {
            v: "dvi",
            l: "DVI",
            icon: "tv"
        },
        {
            v: "vga",
            l: "VGA",
            icon: "tv"
        },
        {
            v: "ps2",
            l: "PS/2",
            icon: "keyboard"
        },
        {
            v: "serial",
            l: "Serial",
            icon: "settings_input_hdmi"
        },
        {
            v: "optical",
            l: "Optical audio",
            icon: "surround_sound"
        },
        types[types.length - 1]])
    readonly property var views: [
        {
            v: "laptop",
            l: "Laptop"
        },
        {
            v: "tower",
            l: "Tower"
        },
        {
            v: "compact",
            l: "Small box"
        }
    ]
    readonly property var faces: [
        {
            v: "back",
            l: "Back"
        },
        {
            v: "front",
            l: "Front"
        },
        {
            v: "top",
            l: "Top"
        },
        {
            v: "left",
            l: "Left side"
        },
        {
            v: "right",
            l: "Right side"
        }
    ]
    function faceName(face: string): string {
        return faces.find(f => f.v === face)?.l ?? face;
    }
    // how a face is looked at: the way round is the likeliest mistake
    function facing(face: string): string {
        return face === "back" ? "Seen from behind: left is your left as you look at the back" : face === "top" ? "Seen from above, the front at the foot" : `Seen by one who looks at the ${faceName(face).toLowerCase()}`;
    }
    // a socket's opening in millimetres, wide and high
    readonly property var sockets: ({
            "usb-a": [13.1, 5.6],
            "usb-c": [8.9, 3.2],
            "audio": [7, 7],
            "hdmi": [14, 5],
            "displayport": [16, 5.6],
            "dvi": [27, 9],
            "vga": [17, 9],
            "serial": [17, 9],
            "ethernet": [14, 12.5],
            "sd": [24, 2.6],
            "ps2": [12, 12],
            "optical": [8, 8],
            "power": [27, 20],
            "other": [10, 6]
        })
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
    // what no program is told of: it has no live state, plugged in or not
    function mute(type: string): bool {
        return ["power", "optical", "ps2", "serial"].includes(type);
    }
    function typeOf(v: string): var {
        return (map.laptop ? types : deskTypes).find(t => t.v === v) ?? types[types.length - 1];
    }
    // "Left side, 35% of the way from the hinge"
    function spot(side: string, position: real): string {
        if (!map.laptop)
            return side ? faceName(side) : "Position unknown";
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
        // draw the machine as laptop, tower or compact (a small box), or
        // auto: as its firmware says it is built
        function view(how: string): string {
            return root.map.chooseView(how === "auto" ? "" : how) || "set";
        }
        // open the port map and start placing the ports
        function calibrate(): string {
            root.calibrate();
            return "calibrating";
        }
        // write the calibrated layout to a file or a directory (a whole
        // path), to share with others who have this model
        function exportTo(path: string): string {
            return (root.map.laptop ? root.map.exportLayout(path) : "a desktop's is exported by its parts: exportPart") || "written";
        }
        // the same for one part of a desktop (board, card-1, as dump names
        // them), for others who have that part
        function exportPart(part: string, path: string): string {
            return root.map.exportModule(part, path) || "written";
        }
    }
}
