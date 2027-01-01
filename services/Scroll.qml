// services/Scroll.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config

// How far a two-finger scroll on the touchpad moves a list in the shell.
//
// Hyprland scales a touchpad's scroll before any client gets it: a layer
// surface (the bar, the drawers, the panels) by input:touchpad:scroll_factor,
// a window (the settings window, the alarm history, the network and
// Bluetooth windows) by the scroll_touchpad of the window rules that match
// it. Those are tuned for the apps (a browser scrolls a long way per pixel),
// and Qt moves a list exactly as far as it is told, so the shell came out
// slow wherever they were turned down. The factors are read from Hyprland
// here, at the start and whenever its config reloads (a window's when one
// of the shell's own opens), and Coast (components/Coast.qml) divides them
// back out: the fingers move a list as far as they travel, times
// scroll.speed, in a window or out of one.
Singleton {
    id: root

    // what Hyprland multiplies the shell's touchpad scrolling by, on the
    // layer surfaces and in the shell's windows
    property real layerFactor: 1
    property real windowFactor: 1
    // the windows' is only known once one of them has been asked
    property bool windowKnown: false
    // the touchpad scrolls the page along with the fingers
    // (input:touchpad:natural_scroll): what a swipe needs, to know which
    // way they went (modules/files/SwipeNav.qml)
    property bool natural: false

    readonly property bool onHyprland: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")

    // what a touchpad's scroll is multiplied by in the shell, to cancel
    // Hyprland's factor and apply scroll.speed
    function gain(inWindow: bool): real {
        const undo = Config.scroll.followHyprland && onHyprland ? 1 / Math.max(0.05, inWindow ? (windowKnown ? windowFactor : layerFactor) : layerFactor) : 1;
        return Math.max(0.1, Config.scroll.speed) * undo;
    }

    // How much further fast fingers move a list than slow ones
    // (scroll.accel), for Coast: what their travel is multiplied by at
    // `speed` px of list a second, on the `streak`-th flick in a row the
    // same way (0 for the first). Slow fingers, under 600 px/s, always get
    // 1: a list read line by line goes exactly as far as they do. From
    // there it rises smoothly to its most at 3600 px/s, two and a half
    // times at an accel of 1, and each flick that follows the last within
    // streakWindow adds half as much again to a fast stroke, up to four.
    function boost(speed: real, streak: int): real {
        const a = Math.max(0, Math.min(3, Config.scroll.accel));
        if (!(a > 0))
            return 1;
        const t = Math.max(0, Math.min(1, (speed - 600) / 3000));
        const s = t * t * (3 - 2 * t);
        return (1 + 1.5 * a * s) * (1 + 0.5 * a * s * Math.max(0, Math.min(4, streak)));
    }
    // ms from a flick's lift to the next one's first move for it to count
    // as one more of a row
    readonly property int streakWindow: 700

    // A wheel turned into whole steps (a month, a tab, a volume notch), for
    // a control that steps rather than scrolls: a mouse wheel steps once a
    // notch, as before; a touchpad once per 40 px of the
    // fingers' travel (times gain(), so scroll.speed and Hyprland's factor
    // count as they do for a list), not once per event. `h` keeps what is
    // left over in a `property real owed` of its own; sideways is ignored.
    function notches(h: var, w: var, inWindow: bool): int {
        if (w.phase === Qt.ScrollBegin || w.phase === Qt.ScrollEnd) {
            h.owed = 0;
            return 0;
        }
        if (Math.abs(w.angleDelta.x) > Math.abs(w.angleDelta.y))
            return 0;
        // angleDelta is twelve to the pixel on a touchpad: 40 px a step
        h.owed += w.phase === Qt.NoScrollPhase ? w.angleDelta.y : w.angleDelta.y * gain(inWindow) / 4;
        const n = Math.trunc(h.owed / 120);
        h.owed -= n * 120;
        return n;
    }

    function probe(): void {
        if (!onHyprland)
            return;
        options.running = false;
        options.running = true;
        clients.running = false;
        clients.running = true;
    }

    // ask one of the shell's windows for its factor, unless it is known or
    // being asked; Coast calls this too, on a touchpad scroll in a window
    // whose factor is still unknown
    function probeWindow(): void {
        if (!onHyprland || windowKnown || clients.running || windowProp.running || retry.running)
            return;
        retries = 3;
        clients.running = true;
    }

    property int retries: 0

    Component.onCompleted: probe()

    Timer {
        id: retry

        interval: 300
        onTriggered: clients.running = true
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "configreloaded")
                root.probe();
            else
            // one of the shell's own windows: its factor can be asked now
            if (event.name === "openwindow" && !root.windowKnown && event.data.split(",")[2] === "org.quickshell")
                root.probeWindow();
        }
    }

    // the global factors: a getoption apiece, one JSON object per line
    Process {
        id: options

        command: ["sh", "-c", "hyprctl -j getoption input:touchpad:scroll_factor | tr -d '\\n'; echo; hyprctl -j getoption input:scroll_factor | tr -d '\\n'; echo; hyprctl -j getoption input:touchpad:natural_scroll | tr -d '\\n'; echo"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                try {
                    const pad = JSON.parse(lines[0]);
                    if (pad.float > 0)
                        root.layerFactor = pad.float;
                } catch (e) {}
                // (a yes or no is an int, or a bool by its own name)
                try {
                    const way = JSON.parse(lines[2]);
                    root.natural = !!(way.bool ?? way.int);
                } catch (e) {}
            }
        }
    }

    // the windows': from one of the shell's own, by its pid
    Process {
        id: clients

        command: ["hyprctl", "-j", "clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = [];
                try {
                    list = JSON.parse(text);
                } catch (e) {}
                const own = list.find(c => Hypr.ours(c.pid));
                // a window that has just opened may not be listed yet: ask
                // again shortly, a few times
                if (!own) {
                    if (root.retries > 0) {
                        root.retries--;
                        retry.restart();
                    }
                    return;
                }
                windowProp.command = ["hyprctl", "-j", "getprop", "address:" + own.address, "scroll_touchpad"];
                windowProp.running = true;
            }
        }
    }
    Process {
        id: windowProp

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const v = Number(JSON.parse(text).scroll_touchpad);
                    // 1 is also what a window with no rule for it reads:
                    // then it gets the global factor, as a layer does
                    if (v > 0) {
                        root.windowFactor = v === 1 ? root.layerFactor : v;
                        root.windowKnown = true;
                    }
                } catch (e) {}
            }
        }
    }

    //@ if env("CRITICALITY_ROLE") !== "app"
    IpcHandler {
        target: "scroll"

        // Hyprland's touchpad scroll factors, as the shell reads and undoes
        // them
        function status(): string {
            return `layers: factor ${root.layerFactor}, gain ${root.gain(false).toFixed(2)}\nwindows: factor ${root.windowKnown ? root.windowFactor : "(not asked yet)"}, gain ${root.gain(true).toFixed(2)}\nspeed ${Config.scroll.speed}, accel ${Config.scroll.accel}, coast ${Config.scroll.coast}, followHyprland ${Config.scroll.followHyprland}, natural ${root.natural}`;
        }
        // read the factors from Hyprland again
        function refresh(): void {
            root.probe();
        }
    }
    //@ endif
}
