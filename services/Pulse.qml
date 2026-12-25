// services/Pulse.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import qs.config

// The clock for the shell's ambient motion: the core's rings and glow and
// the battery's charge sweep. Everything that
// moves all the time steps on this one tick instead of every display frame.
//
// It matters because the frame, bar and drawers are one full-screen
// window, and any moving part, however small, has Qt redraw all of it (and
// the compositor put the screen together again): at 120 Hz that cost about
// a fifth of a core.
//
// appearance.ambientFps is the most it ticks. The rate follows the core:
// at idle its rings creep round, a fraction of a pixel a tick even at a
// few frames a second (and its own frames change three times a second),
// so the tick slows to `floor` and climbs to the full rate as the load
// (and the rings' speed) does. The battery's charge sweep
// is quick, so it holds the full rate while it runs.
Singleton {
    id: root

    // seconds since the shell started, advanced once a tick
    property real time: 0
    readonly property int cap: Math.max(0, Math.min(60, Config.appearance.ambientFps))
    readonly property int floor: 5
    readonly property UPowerDevice battery: UPower.displayDevice
    readonly property bool sweeping: !!battery?.isLaptopBattery && (battery.state === UPowerDeviceState.Charging || battery.state === UPowerDeviceState.PendingCharge)
    // in steps of two, so the timer isn't reset at every sample
    readonly property int fps: sweeping || cap <= floor ? cap : Math.min(cap, Math.max(floor, 2 * Math.ceil(cap * Plant.activity / 2)))
    // allowed to tick at all: what BatteryRod and CoreLogo test before
    // they hand their drawing to the tick
    readonly property bool running: fps > 0 && Tokens.anim.speed > 0
    // what steps on the tick now, counted up and down by each reader
    // (a CoreView while it turns on the tick, a BatteryRod while it
    // sweeps); with none, or the screens off, it stops. (Not stopped
    // under the lock: measured, that doubled the GUI thread's wakeups
    // there, the lock's own core running on every frame)
    property int users: 0
    readonly property bool ticking: running && users > 0 && !Idle.screensOff

    readonly property double start: Date.now()

    Timer {
        interval: Math.round(1000 / Math.max(1, root.fps))
        repeat: true
        running: root.ticking
        onTriggered: root.time = (Date.now() - root.start) / 1000
    }

    // a slow sine between lo and hi, `period` seconds round
    function wave(period: real, lo: real, hi: real): real {
        return lo + (hi - lo) * (0.5 + 0.5 * Math.sin(time * 2 * Math.PI / period));
    }
}
