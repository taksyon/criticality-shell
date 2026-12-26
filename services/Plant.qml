// services/Plant.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The machine, read as a reactor.
//
//   thermal power   = CPU utilisation
//   core outlet     = CPU package temperature
//   primary press.  = memory in use
//   neutron flux    = the CPU trace on the chart recorder
//   k_eff           = how the load is trending: the ratio of this sample's
//                     "neutron population" (smoothed CPU) to the last one's.
//                     1.000 is steady, above is power rising, below falling.
//
// The trace is kept here, so a popout opened later still has history.
Singleton {
    id: root

    readonly property PlantMonitor monitor: pm

    readonly property real power: pm.cpuUsage
    readonly property real temperature: pm.temperature
    readonly property bool hasTemperature: pm.hasTemperature
    readonly property real pressure: pm.memUsage

    property real population: 0.05 // smoothed CPU, never 0 so k_eff stays finite
    property real keff: 1.0
    property list<real> flux: []
    // each core's load, 0..1, on the same clock: one list per core
    property var coreFlux: []
    readonly property int fluxCapacity: 90

    // Nobody at the machine (services/Idle.qml sets it): a sample every
    // `restful`th beat, for the alarms, which go by these readings with the
    // screens off too. Not with the outlet within 5 degrees of its limit:
    // that is watched at the full pace.
    property bool resting: false
    readonly property int restful: 5
    readonly property bool slow: resting && !(hasTemperature && temperature >= tempWarn - 5)
    // somebody is back: a sample at once (but not on the heels of the last:
    // no time between two reads as no load)
    onRestingChanged: if (!resting && pm.running && Date.now() - sampledAt > 500)
        pm.refresh()
    // from one sample to the next, ms (services/Generator.qml keeps it too)
    readonly property int pace: Config.plant.interval * (slow ? restful : 1)
    // when the last sample was, ms since the epoch
    property real sampledAt: 0

    // The beats a sample at `now` stands for, the last having been at
    // `since`: a slow one for all of them, so that a trace keeps its time.
    function beats(since: real, now: real): int {
        return since > 0 ? Math.max(1, Math.min(restful, Math.round((now - since) / Config.plant.interval))) : 1;
    }
    // a trace of so many samples at most with `value` on its end, `n` times
    function traced(trace: var, value: real, n: int, most: int): var {
        const t = trace.slice(-(most - n));
        for (let i = 0; i < n; i++)
            t.push(value);
        return t;
    }

    // plant.hosts gives a machine its own tempWarn and sensor, as
    // idle.hosts does its timeouts: { "yoga9i": { "tempWarn": 98 } }
    readonly property string hostName: Config.hostName
    // the system, from os-release: its fields by name ({ ID, NAME, ... }).
    // (Read here, not by the dashboard's pages: a page's own FileView is
    // read again by its bindings as the shell shuts down, half gone.)
    readonly property var os: {
        const out = {};
        for (const line of osFile.text().split("\n")) {
            const m = line.match(/^([A-Z_]+)=(.*)$/);
            if (m)
                out[m[1]] = m[2].replace(/^["']|["']$/g, "");
        }
        return out;
    }
    readonly property var host: {
        const h = Config.plant.hosts?.[hostName];
        return h !== null && typeof h === "object" ? h : ({});
    }
    function opt(key: string): var {
        return key in host ? host[key] : Config.plant[key];
    }

    // plant.tempWarn, or with it at 0 a little under the sensor's own
    // critical limit (where the CPU throttles); 85 if it reports none
    readonly property real tempWarnSet: Number(opt("tempWarn")) || 0
    readonly property real tempWarn: tempWarnSet > 0 ? tempWarnSet : pm.temperatureLimit > 0 ? pm.temperatureLimit - 5 : 85
    readonly property bool overTemp: hasTemperature && temperature >= tempWarn
    readonly property bool highLoad: power >= Config.plant.loadWarn

    // 0 scram advisory, 1 supercritical, 2 critical, 3 subcritical
    readonly property int regime: overTemp ? 0 : keff > 1.006 ? 1 : keff < 0.994 ? 3 : 2
    readonly property string regimeName: ["SCRAM ADVISORY", "SUPERCRITICAL", "CRITICAL", "SUBCRITICAL"][regime]
    readonly property string regimeDetail: ["CORE OUTLET HIGH", "POWER ASCENSION", "SELF-SUSTAINING CHAIN REACTION", "POWER DESCENT"][regime]
    readonly property color regimeColour: [Colours.accent, Colours.hazard, Colours.coolant, Colours.ion][regime]

    // how hard the rings spin in the logo: idle drift to full tilt
    readonly property real activity: Math.min(1, 0.15 + power * 1.1)

    FileView {
        id: osFile

        path: "/etc/os-release"
        printErrors: false
    }

    PlantMonitor {
        id: pm

        interval: root.pace
        sensorHint: String(root.opt("sensor") ?? "")

        onUpdated: {
            // (the load is the mean since the last sample, however long)
            const now = Date.now();
            const beats = root.beats(root.sampledAt, now);
            root.sampledAt = now;

            let keff = root.keff;
            let population = root.population;
            for (let n = 0; n < beats; n++) {
                const next = 0.6 * population + 0.4 * Math.max(0.02, cpuUsage);
                // a little inertia: real k_eff doesn't jump
                keff = Math.max(0.9, Math.min(1.1, 0.5 * keff + 0.5 * next / population));
                population = next;
            }
            root.keff = keff;
            root.population = population;

            root.flux = root.traced(root.flux, cpuUsage, beats, root.fluxCapacity);
            root.coreFlux = coreUsage.map((u, i) => root.traced(root.coreFlux[i] ?? [], u, beats, root.fluxCapacity));
        }
    }
}
