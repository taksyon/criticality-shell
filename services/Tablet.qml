// services/Tablet.qml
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
//                              | rotate left|right|normal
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

    // by hand, where there is no accelerometer (or it can't be read): the
    // control panel's ROTATE keys in tablet mode, `ipc call tablet rotate`.
    // Quarter turns anticlockwise, 0 upright; upright again out of tablet mode
    readonly property int turned: output !== "" && Displays.rotation[output] !== undefined ? Displays.rotation[output] : 0
    function turnTo(t: int): void {
        if (output === "")
            return;
        const to = ((t % 4) + 4) % 4;
        // upright by hand is the screen's own rotation again
        Displays.rotate(output, to === 0 && !hasAccel ? -1 : to);
    }
    function turnBy(steps: int): void {
        turnTo(turned + steps);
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
        // a turn made by hand goes back with the hinge
        if (!tabletMode && !hasAccel && !locked && output !== "" && Displays.rotation[output] !== undefined)
            Displays.rotate(output, -1);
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

        // tablet mode, the sensor's orientation, the rotation lock
        function status(): string {
            return [`tablet mode: ${!root.hasSwitch ? "no switch" : root.tabletMode ? "on" : "off"}`, `orientation: ${!root.hasAccel ? "no accelerometer (the screen turns by hand: tablet rotate left|right|normal)" : root.orientation || "unknown"}`, `rotation lock: ${root.locked ? "on" : "off"}`, `auto-rotate: ${root.rotating ? "turning " + root.output : "idle"}`].join("\n");
        }
        // the rotation lock
        function lock(): void {
            root.setLocked(true);
        }
        function unlock(): void {
            root.setLocked(false);
        }
        // <left|right|normal|0-3> turn the built-in screen by hand: a quarter
        // turn left or right, back to normal, or to transform 0-3
        function rotate(to: string): string {
            if (root.output === "")
                return "no built-in screen (tablet.output)";
            if (to === "left")
                root.turnBy(1);
            else if (to === "right")
                root.turnBy(3);
            else if (to === "normal")
                root.turnTo(0);
            else if (/^[0-3]$/.test(to))
                root.turnTo(parseInt(to));
            else
                return "left, right, normal, or 0-3";
            return root.output + " transform " + root.turned;
        }
        // <on|off> pretend the hinge moved (for a machine with no switch to
        // try it with)
        function mode(state: string): void {
            root.tabletMode = state === "on";
        }
    }
}
