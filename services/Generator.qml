// services/Generator.qml
pragma Singleton

import QtQuick
import Quickshell
import Criticality

// The turbine generator: what the machine draws, in watts, read as the
// plant's electrical output (1 W to the megawatt, so a laptop idles at
// 6 MWe and a desktop at full tilt is a decent power station).
//
// The reading is the plugin's PowerMeter: a discharging battery or RAPL's
// platform zone for the whole machine, else RAPL's CPU package, which most
// systems only let root read. On mains with nothing readable there is no
// reading (`reading` false); then a charging battery's rate is all there is
// to show. The trace, peak and energy are kept here, so a panel opened
// later has history.
Singleton {
    id: root

    readonly property PowerMeter meter: pm
    readonly property bool available: pm.available
    readonly property bool reading: pm.watts >= 0
    readonly property real watts: Math.max(0, pm.watts)
    readonly property bool charging: pm.charging
    readonly property real chargeWatts: pm.chargeWatts

    // what the reading covers
    readonly property bool whole: pm.source === "battery" || pm.source === "psys"
    readonly property string sourceName: ({
            battery: "WHOLE PLANT · BATTERY BUS",
            psys: "WHOLE PLANT · PLATFORM METER",
            package: "REACTOR ONLY · CPU PACKAGE",
            gpu: "AUX ONLY · GPU"
        })[pm.source] ?? "NO WATTMETER ON THIS BUS"

    property list<real> trace: []
    readonly property int traceCapacity: 90
    property real peak: 0
    // watt-hours and seconds metered since the shell started
    property real energy: 0
    property real metered: 0
    readonly property real mean: metered > 0 ? energy * 3600 / metered : 0
    // full scale for dials and charts: a round figure over the peak
    readonly property real scale: {
        const want = Math.max(15, peak * 1.25);
        for (const s of [15, 30, 45, 60, 90, 120, 180, 240, 360, 480, 720, 960, 1500])
            if (s >= want)
                return s;
        return Math.ceil(want / 500) * 500;
    }

    // "8.4", "23", "117": three figures at most, for the bar
    function figure(w: real): string {
        return w < 9.95 ? w.toFixed(1) : String(Math.round(w));
    }

    property real lastSample: 0
    // the pace (Plant.pace) the wait for the next one began at
    property int lastPace: 0

    // The seconds a sample at `now` is metered for: all since the last one,
    // but no more than such a wait can take (the pace may have changed under
    // way), or 30: the rest of a longer one the machine was asleep.
    function span(now: real): real {
        if (lastSample <= 0)
            return 0;
        const most = Math.max(30, 1.5 * Math.max(lastPace, Plant.pace) / 1000);
        return Math.max(0, Math.min(most, (now - lastSample) / 1000));
    }

    PowerMeter {
        id: pm

        running: true
        // (slower with nobody at the machine, as the plant's samples are)
        interval: Plant.pace

        onUpdated: {
            const now = Date.now();
            const beats = Plant.beats(root.lastSample, now);
            const dt = root.span(now);
            root.lastSample = now;
            root.lastPace = Plant.pace;
            if (watts >= 0) {
                root.peak = Math.max(root.peak, watts);
                root.energy += watts * dt / 3600;
                root.metered += dt;
            }
            root.trace = Plant.traced(root.trace, Math.max(0, watts), beats, root.traceCapacity);
        }
    }
    Connections {
        target: Plant

        function onRestingChanged(): void {
            if (!Plant.resting && Date.now() - root.lastSample > 500)
                pm.refresh();
        }
    }
}
