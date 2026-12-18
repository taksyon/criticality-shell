pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// A convertible's tablet side (tablet.*):
//   - TABLET MODE from the kernel's SW_TABLET_MODE switch (the hinge folded
//     back), read with `libinput debug-events` on that one device, which
//     needs the input group. Folding it back counts as a touch for the
//     on-screen keyboard, so a focused field brings it up
//     (tablet.keyboard); folding it shut again puts it away.
//   - AUTO-ROTATE from the accelerometer, through iio-sensor-proxy
//     (`monitor-sensor`; hardware.sensor.iio on NixOS): the built-in screen
//     (tablet.output) turns with the machine while in tablet mode, or
//     always (tablet.autoRotate). Leaving tablet mode turns it back.
//   - ROTATION LOCK, a lever on the control panel: holds the screen as it
//     is. Kept across restarts.
// The two readers die with the shell (setpriv --pdeathsig), not left
// behind by a restart.
// The turn itself is Displays.rotate, so the displays window's layout and
// a config reload don't undo it.
//   crit-shell ipc call tablet status | lock | unlock | mode on|off
Singleton {
    id: root

    readonly property bool enabled: Config.tablet.enabled
    // the hardware there is
    property bool hasSwitch: false
    property bool hasAccel: false
    readonly property bool present: hasSwitch || hasAccel
    property bool tabletMode: false
    // "normal", "left-up", "right-up", "bottom-up" ("" unknown)
    property string orientation: ""
    property bool locked: false

    readonly property string output: Config.tablet.output || (Displays.internalNames[0] ?? "")
    readonly property bool rotating: enabled && hasAccel && !locked && output !== "" && (Config.tablet.autoRotate === "always" || (Config.tablet.autoRotate === "tablet" && tabletMode))

    // the accelerometer's word as a Hyprland transform (wl_output: 1 is a
    // quarter turn anticlockwise)
    function transformFor(o: string): int {
        switch (o) {
        case "left-up":
            return 1;
        case "bottom-up":
            return 2;
        case "right-up":
            return 3;
        case "normal":
            return 0;
        }
        return -1;
    }

    function turn(): void {
        const t = transformFor(orientation);
        if (rotating && t >= 0)
            Displays.rotate(output, t);
    }

    function setLocked(on: bool): void {
        locked = on;
        store.setText(JSON.stringify({
            locked: on
        }) + "\n");
    }

    onOrientationChanged: turn()
    onRotatingChanged: {
        if (rotating)
            turn();
        else if (!locked && output !== "" && Displays.rotation[output] !== undefined)
            Displays.rotate(output, -1);
    }
    onTabletModeChanged: {
        if (enabled && Config.tablet.keyboard)
            Osk.noteInput(tabletMode ? "touch" : "keys");
    }

    // ---- the hinge switch ------------------------------------------------

    Process {
        id: hinge

        running: root.enabled
        command: ["sh", "-c", `
            for c in /sys/class/input/event*/device/capabilities/sw; do
              [ -r "$c" ] || continue
              v=$(cat "$c")
              [ $(( 0x$v & 2 )) -ne 0 ] || continue
              e=\${c%/device/capabilities/sw}
              echo "device /dev/input/\${e##*/}"
              exec setpriv --pdeathsig TERM stdbuf -oL libinput debug-events --device "/dev/input/\${e##*/}"
            done
            echo none`]
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("device ")) {
                    root.hasSwitch = true;
                    return;
                }
                if (line === "none") {
                    root.hasSwitch = false;
                    return;
                }
                const m = line.match(/switch tablet-mode state (\d)/);
                if (m)
                    root.tabletMode = m[1] === "1";
            }
        }
        // libinput gone (a resume can drop it): again, a little later
        onExited: (code, status) => {
            if (root.enabled && root.hasSwitch)
                hingeRetry.restart();
        }
    }
    Timer {
        id: hingeRetry

        interval: 5000
        onTriggered: hinge.running = root.enabled
    }

    // ---- the accelerometer -----------------------------------------------

    Process {
        id: accel

        running: root.enabled && Config.tablet.autoRotate !== "never"
        command: ["sh", "-c", "command -v monitor-sensor >/dev/null 2>&1 || { echo '=== No accelerometer'; exit 0; }; exec setpriv --pdeathsig TERM monitor-sensor --accel"]
        stdout: SplitParser {
            onRead: line => {
                if (/No accelerometer/.test(line)) {
                    root.hasAccel = false;
                    return;
                }
                const m = line.match(/orientation(?: changed)?: ([a-z-]+)/);
                if (!m)
                    return;
                root.hasAccel = true;
                if (m[1] !== "undefined")
                    root.orientation = m[1];
            }
        }
    }

    FileView {
        id: store

        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/tablet.json"
        printErrors: false
        onLoaded: {
            try {
                root.locked = !!JSON.parse(text()).locked;
            } catch (err) {}
        }
    }

    IpcHandler {
        target: "tablet"

        function status(): string {
            return [`tablet mode: ${!root.hasSwitch ? "no switch" : root.tabletMode ? "on" : "off"}`, `orientation: ${!root.hasAccel ? "no accelerometer" : root.orientation || "unknown"}`, `rotation lock: ${root.locked ? "on" : "off"}`, `auto-rotate: ${root.rotating ? "turning " + root.output : "idle"}`].join("\n");
        }
        function lock(): void {
            root.setLocked(true);
        }
        function unlock(): void {
            root.setLocked(false);
        }
        // pretend the hinge moved (no switch to try it with)
        function mode(state: string): void {
            root.tabletMode = state === "on";
        }
    }
}
