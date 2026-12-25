// services/PowerSwitches.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Criticality

// The power supply panel's ALWAYS-ON USB and TURBO switches. Each is a
// sysfs file:
//   usb      always-on USB: Lenovo's ideapad driver's usb_charging, on: the
//            always-on USB port keeps giving power while the machine
//            sleeps or is off
//   turbo    the processor's turbo boost: intel_pstate's no_turbo (1 is
//            off), or cpufreq's boost (1 is on) where another driver runs
// Both files are root's. The NixOS module's
// programs.criticality-shell.chargeLimit (usb_charging) and
// programs.criticality-shell.turbo (turbo) let a group write them; without
// those the panel shows each switch read-only.
//   crit-shell ipc call power status | usb on|off | turbo on|off
Singleton {
    id: root

    // where sysfs is (a rig points it at files of its own)
    property string sys: "/sys"

    property string usbPath: ""
    property bool usbWritable: false
    property bool usbOn: false
    readonly property bool hasUsb: usbPath !== ""

    property string turboPath: ""
    // "no_turbo" (intel_pstate) or "boost" (cpufreq)
    property string turboKind: ""
    property bool turboWritable: false
    property bool turboOn: false
    readonly property bool hasTurbo: turboPath !== ""

    // the last write that failed, and why
    property string error: ""

    // asked for again while a read was running: once more when it ends
    property bool again: false

    function read(): void {
        if (reader.running)
            again = true;
        else
            reader.running = true;
    }

    // TLP sets turbo itself where CPU_BOOST_ON_AC, _BAT or _SAV is set: at
    // the charger, and at a change of mode. Read again a moment after.
    Connections {
        target: UPower

        function onOnBatteryChanged(): void {
            later.restart();
        }
    }
    Connections {
        target: PowerProfiles

        function onProfileChanged(): void {
            later.restart();
        }
    }
    Timer {
        id: later

        interval: 1500
        onTriggered: root.read()
    }

    Process {
        id: reader

        command: ["sh", "-c", `
for f in "$1"/bus/platform/drivers/ideapad_acpi/*/usb_charging; do
    [ -r "$f" ] || continue
    printf 'usb\\t%s\\t%s\\t' "$f" "$(cat "$f")"; [ -w "$f" ] && echo w || echo r
    break
done
for f in "$1"/devices/system/cpu/intel_pstate/no_turbo "$1"/devices/system/cpu/cpufreq/boost; do
    [ -r "$f" ] || continue
    printf 'turbo\\t%s\\t%s\\t' "$f" "$(cat "$f")"; [ -w "$f" ] && echo w || echo r
    break
done
`, "crit-power-switches", root.sys]
        stdout: StdioCollector {
            onStreamFinished: {
                let usb = null, turbo = null;
                for (const line of text.split("\n")) {
                    const f = line.split("\t");
                    if (f.length < 4)
                        continue;
                    if (f[0] === "usb")
                        usb = f;
                    else if (f[0] === "turbo")
                        turbo = f;
                }
                root.usbPath = usb ? usb[1] : "";
                root.usbWritable = !!usb && usb[3] === "w";
                root.usbOn = !!usb && usb[2].trim() === "1";
                root.turboPath = turbo ? turbo[1] : "";
                root.turboKind = !turbo ? "" : turbo[1].endsWith("/no_turbo") ? "no_turbo" : "boost";
                root.turboWritable = !!turbo && turbo[3] === "w";
                // no_turbo says the opposite of what the switch shows
                root.turboOn = !!turbo && (root.turboKind === "no_turbo" ? turbo[2].trim() === "0" : turbo[2].trim() === "1");
            }
        }
        onExited: {
            if (root.again) {
                root.again = false;
                running = true;
            }
        }
    }

    // a write in flight: what it was for, to name it if it fails
    property string writing: ""

    function write(what: string, path: string, value: string, writable: bool, option: string): bool {
        if (!path)
            return false;
        if (!writable) {
            error = "NOT WRITABLE: SET programs.criticality-shell." + option;
            return false;
        }
        if (writer.running)
            return false;
        error = "";
        writing = what;
        writer.command = ["sh", "-c", "printf '%s' \"$2\" > \"$1\"", "crit-power-switch", path, value];
        writer.running = true;
        return true;
    }

    function setUsb(on: bool): void {
        if (write("usb", usbPath, on ? "1" : "0", usbWritable, "chargeLimit.enable"))
            usbOn = on;
    }
    function setTurbo(on: bool): void {
        if (write("turbo", turboPath, turboKind === "no_turbo" ? (on ? "0" : "1") : (on ? "1" : "0"), turboWritable, "turbo.enable"))
            turboOn = on;
    }

    Process {
        id: writer

        stderr: StdioCollector {
            id: writeErr
        }
        onExited: code => {
            const what = root.writing === "usb" ? "always-on USB" : "turbo";
            if (code !== 0) {
                root.error = (what + ": " + (writeErr.text.trim().split("\n").pop() || "exit " + code)).toUpperCase();
                Logger.warn("power", `writing ${what}: ${writeErr.text.trim()}`);
            } else {
                Logger.info("power", `${what} ${(root.writing === "usb" ? root.usbOn : root.turboOn) ? "on" : "off"}`);
            }
            root.writing = "";
            root.read();
        }
    }

    Component.onCompleted: read()

    IpcHandler {
        target: "power"

        // always-on USB and turbo as last read (read again for the next
        // call), and the auto saver
        function status(): string {
            root.read();
            const usb = !root.hasUsb ? "no always-on USB here" : "always-on USB " + (root.usbOn ? "on" : "off") + (root.usbWritable ? "" : " (read-only: programs.criticality-shell.chargeLimit)");
            const turbo = !root.hasTurbo ? "no turbo switch here" : "turbo " + (root.turboOn ? "on" : "off") + (root.turboWritable ? "" : " (read-only: programs.criticality-shell.turbo)");
            return [usb, turbo, "auto saver " + (PowerMode.autoSaver ? "on" : "off")].join("\n");
        }
        // <on|off> keep the always-on USB port powered while the machine sleeps or is off
        function usb(state: string): string {
            if (!root.hasUsb)
                return "no always-on USB here";
            if (root.writing !== "")
                return "busy: writing " + root.writing;
            const on = state === "on" || state === "1" || state === "true";
            root.setUsb(on);
            // (the write's end isn't waited for: `power status` says)
            return root.error || "writing always-on USB " + (on ? "on" : "off");
        }
        // <on|off> the processor's turbo boost
        function turbo(state: string): string {
            if (!root.hasTurbo)
                return "no turbo switch here";
            if (root.writing !== "")
                return "busy: writing " + root.writing;
            const on = state === "on" || state === "1" || state === "true";
            root.setTurbo(on);
            return root.error || "writing turbo " + (on ? "on" : "off");
        }
        // <on|off> power saver on battery (battery.autoSaver)
        function saver(state: string): string {
            return PowerMode.setAutoSaver(state === "on" || state === "1" || state === "true");
        }
    }
}
