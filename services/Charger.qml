// services/Charger.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// The charger, as the USB-C port reports it (the kernel's UCSI power
// supplies under /sys/class/power_supply): what kind of supply it is and
// the contract it has agreed with the machine, volts and the most amps.
// That is what the charger offers, not what flows: no laptop meters its
// own input, so the nearest thing to a reading is the battery's charge
// rate. Not every port's firmware gives all of it: some name the kind and
// the amps and leave the volts at 0, and then there are no watts to give. A barrel charger, or a port that says nothing, leaves `known`
// false. Read when the power source changes and now and then while plugged
// in (a contract can be renegotiated).
Singleton {
    id: root

    // a USB supply is feeding the machine and says what it is
    property bool known: false
    // "USB-C PD", "USB-C PD PPS", "USB-C" (no Power Delivery), "USB ..."
    property string kind: ""
    readonly property bool pd: kind.includes("PD")
    // the contract
    property real volts: 0
    property real amps: 0
    readonly property real watts: volts * amps

    readonly property string dir: "/sys/class/power_supply"

    function parse(text: string): void {
        let best = null;
        for (const line of text.split("\n")) {
            const f = line.trim().split("|");
            if (f.length < 4)
                continue;
            const volts = (Number(f[1]) || Number(f[2]) || 0) / 1e6;
            // (some firmware gives only the current in use, and no volts)
            const amps = (Number(f[3]) || Number(f[4]) || 0) / 1e6;
            if (!best || volts * amps > best.volts * best.amps)
                best = {
                    type: (/\[([^\]]+)\]/.exec(f[0]) ?? [])[1] ?? "",
                    volts: volts,
                    amps: amps
                };
        }
        root.known = !!best;
        root.volts = best?.volts ?? 0;
        root.amps = best?.amps ?? 0;
        const t = best?.type ?? "";
        root.kind = !best ? "" : t === "PD" || t === "PD_DRP" ? "USB-C PD" : t === "PD_PPS" ? "USB-C PD PPS" : t === "C" ? "USB-C" : t ? "USB " + t.replace(/_/g, " ") : "USB";
    }

    Process {
        id: probe

        // each USB supply that is feeding the machine: its type, volts
        // (now, and the most it offers) and amps (the most, and now), in
        // µV and µA
        command: ["sh", "-c", `for d in ${root.dir}/*; do [ "$(cat $d/type 2>/dev/null)" = USB ] && [ "$(cat $d/online 2>/dev/null)" = 1 ] || continue; echo "$(cat $d/usb_type 2>/dev/null || echo -)|$(cat $d/voltage_now 2>/dev/null || echo 0)|$(cat $d/voltage_max 2>/dev/null || echo 0)|$(cat $d/current_max 2>/dev/null || echo 0)|$(cat $d/current_now 2>/dev/null || echo 0)"; done`]
        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }

    function read(): void {
        probe.running = true;
    }

    Component.onCompleted: read()

    Connections {
        target: UPower

        function onOnBatteryChanged(): void {
            if (UPower.onBattery) {
                root.known = false;
                root.kind = "";
                root.volts = 0;
                root.amps = 0;
            }
            // the port takes a moment to settle on a contract
            soon.restart();
            settled.restart();
        }
    }
    Timer {
        id: soon

        interval: 1200
        onTriggered: root.read()
    }
    Timer {
        id: settled

        interval: 5000
        onTriggered: root.read()
    }
    // only a laptop has a charger port to read (BatteryPanel and the
    // charger alarm show it for nothing else); with no USB supply seen yet
    // it looks less often, for one plugged in while already on mains
    readonly property bool polling: !UPower.onBattery && !!UPower.displayDevice?.isLaptopBattery
    Timer {
        running: root.polling
        interval: root.known ? 30000 : 120000
        repeat: true
        onTriggered: root.read()
    }
}
