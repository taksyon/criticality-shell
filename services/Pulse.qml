pragma Singleton

import QtQuick
import Quickshell
import qs.config

// The clock for the shell's ambient motion: the core's rings and glow, the
// launcher slot's breathing, the battery's charge sweep. Everything that
// moves all the time steps on this one tick instead of every display frame.
//
// It matters because the frame, bar and drawers are one full-screen
// window, and any moving part, however small, has Qt redraw all of it:
// at 120 Hz that cost about a fifth of a core. On a shared tick of
// appearance.ambientFps they all redraw together, a few times a second.
Singleton {
    id: root

    // seconds since the shell started, advanced once a tick
    property real time: 0
    readonly property int fps: Math.max(0, Math.min(60, Config.appearance.ambientFps))
    readonly property bool running: fps > 0 && Tokens.anim.speed > 0

    readonly property double start: Date.now()

    Timer {
        interval: Math.round(1000 / Math.max(1, root.fps))
        repeat: true
        running: root.running
        onTriggered: root.time = (Date.now() - root.start) / 1000
    }

    // a slow sine between lo and hi, `period` seconds round
    function wave(period: real, lo: real, hi: real): real {
        return lo + (hi - lo) * (0.5 + 0.5 * Math.sin(time * 2 * Math.PI / period));
    }
}
