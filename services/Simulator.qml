// services/Simulator.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.services

// The training simulator behind the dashboard's SIMULATOR page: a toy
// reactor to hold critical while the instructor throws faults at you. Not
// the machine's own plant (services/Plant.qml): nothing here reads or
// touches the system, and its alarms stay on the page.
//
// The model is one-group point kinetics, slowed down so a person can fly
// it: neutron population `n` (1 = full power) with one delayed neutron
// precursor group `c`, so a step of reactivity gives a prompt jump and
// then a slow climb on the delayed lag. Reactivity comes from the rods
// (withdrawn past the middle adds), the coolant temperature (hotter takes
// away) and xenon, which builds with power over a minute or so. The core
// is cooled by the pump: less flow, hotter core, less reactivity.
//
// It steps at 20 Hz only while a run is under way and the page is in view
// (`live`); between runs, or with the page shut, nothing ticks.
Singleton {
    id: root

    // ---- set by the page ------------------------------------------------
    // the page is in view: the run is paused otherwise
    property int viewers: 0
    readonly property bool live: viewers > 0
    // the operator's rod bank demand, 0 (in) .. 1 (out)
    property real rodDemand: 0.5
    // the operator's pump speed, 0..1
    property real pumpDemand: 0.6

    // ---- the plant --------------------------------------------------------
    // "idle" before a run, "run", "tripped" after one ends
    property string phase: "idle"
    property real rods: 0.5          // where the bank really is
    property real n: 1               // power, 1 = 100 %
    property real c: 1               // precursors, in units of n's equilibrium
    property real temp: 300          // core outlet, °C
    property real xenon: 0.003       // reactivity it takes away
    property real rho: 0             // net reactivity
    property real period: Infinity   // seconds, signed
    property real flow: 0.6
    readonly property real keff: 1 / (1 - rho)

    // ---- the run ------------------------------------------------------------
    property real elapsed: 0         // seconds into the run
    property real score: 0           // seconds held in the band
    property real best: 0
    property string tripCause: ""
    readonly property bool inBand: Math.abs(keff - 1) < 0.002 && n > 0.8 && n < 1.2 && temp < 330

    // what's wrong now: names the page's annunciator windows light by
    property var faults: ({})        // name -> seconds left (or -1 until reset)
    property real drift: 0           // the temperature sensor's error, °C
    property real nextFault: 20

    // limits that trip the reactor
    readonly property real tripTemp: 360
    readonly property real tripPower: 1.5
    readonly property real tripPeriod: 4

    // the indicated temperature: what the drifting sensor says
    readonly property real tempShown: temp + drift

    // the warnings a window lights for (true while it holds)
    readonly property bool highTemp: temp > 335
    readonly property bool highFlux: n > 1.25
    readonly property bool shortPeriod: period > 0 && period < 12
    readonly property bool lowFlow: flow < 0.3

    // ---- constants --------------------------------------------------------
    // made-up but in proportion: β the delayed fraction, Λ the generation
    // time (much longer than a real core's, so it can be flown by hand), λ
    // the precursors' decay
    readonly property real beta: 0.0065
    readonly property real genTime: 0.08
    readonly property real decay: 0.1
    readonly property real rodWorth: 0.02     // the whole bank, end to end
    readonly property real tempCoef: -0.00012 // per °C over 300
    readonly property real inlet: 260

    signal critical(string what)

    function start(): void {
        rods = rodDemand = 0.5;
        pumpDemand = 0.6;
        n = 1;
        c = 1;
        temp = 300;
        xenon = 0.003;
        rho = 0;
        period = Infinity;
        flow = 0.6;
        elapsed = 0;
        score = 0;
        tripCause = "";
        faults = {};
        drift = 0;
        nextFault = 15 + Math.random() * 10;
        phase = "run";
    }

    function scram(cause: string): void {
        if (phase !== "run")
            return;
        tripCause = cause;
        phase = "tripped";
        rods = rodDemand = 0;
        if (score > best) {
            best = score;
            save();
        }
        critical("REACTOR TRIP");
    }

    // the operator's reset for a fault that waits for one (the pump trip,
    // the drifting sensor's recalibration)
    function reset(name: string): void {
        if (!(name in faults))
            return;
        const f = Object.assign({}, faults);
        delete f[name];
        if (name === "SENSOR DRIFT")
            drift = 0;
        faults = f;
    }

    function has(name: string): bool {
        return name in faults;
    }

    // faults come quicker as the run goes on, and two or three at once
    // later in it
    function throwFault(): void {
        const kinds = ["PUMP TRIP", "ROD STUCK", "FEEDWATER LOSS", "SENSOR DRIFT"].filter(k => !(k in faults));
        if (kinds.length === 0)
            return;
        const k = kinds[Math.floor(Math.random() * kinds.length)];
        const f = Object.assign({}, faults);
        // the pump and the sensor stay until reset; the others pass
        f[k] = k === "PUMP TRIP" || k === "SENSOR DRIFT" ? -1 : k === "ROD STUCK" ? 10 + Math.random() * 10 : 20 + Math.random() * 15;
        if (k === "SENSOR DRIFT")
            driftRate = (Math.random() < 0.5 ? -1 : 1) * (0.6 + Math.random());
        faults = f;
    }
    property real driftRate: 0

    function step(dt: real): void {
        elapsed += dt;

        // faults: count down the ones that pass, throw the next
        let f = null;
        for (const k in faults) {
            if (faults[k] > 0) {
                f = f ?? Object.assign({}, faults);
                f[k] -= dt;
                if (f[k] <= 0)
                    delete f[k];
            }
        }
        if (f)
            faults = f;
        nextFault -= dt;
        if (nextFault <= 0) {
            throwFault();
            if (elapsed > 120 && Math.random() < 0.4)
                throwFault();
            nextFault = Math.max(6, 30 - elapsed / 10) * (0.6 + Math.random() * 0.8);
        }
        if (has("SENSOR DRIFT"))
            drift = Math.max(-40, Math.min(40, drift + driftRate * dt));

        // the rod bank drives at a fixed speed, unless it's stuck
        if (!has("ROD STUCK")) {
            const d = rodDemand - rods;
            rods += Math.max(-0.06 * dt, Math.min(0.06 * dt, d));
        }

        // the pump: tripped, it runs down to natural circulation
        const want = has("PUMP TRIP") ? 0.12 : pumpDemand;
        flow += (want - flow) * Math.min(1, dt / 2);
        const inTemp = inlet + (has("FEEDWATER LOSS") ? 35 : 0);

        // xenon follows power, slowly
        xenon += (0.003 * n - xenon) * dt / 45;

        rho = rodWorth * (rods - 0.5) + tempCoef * (temp - 300) - (xenon - 0.003);

        // kinetics, in small steps (it's stiff when far from critical)
        const before = n;
        const sub = 10;
        const h = dt / sub;
        for (let i = 0; i < sub; i++) {
            const dn = ((rho - beta) / genTime) * n + (beta / genTime) * c;
            const dc = decay * (n - c);
            n = Math.max(1e-6, n + dn * h);
            c = Math.max(1e-6, c + dc * h);
        }
        const rate = (n - before) / (dt * n);
        period = Math.abs(rate) < 1e-4 ? Infinity : 1 / rate;

        // the core: heated by power, cooled by flow
        temp += (5 * n - 0.21 * flow * (temp - inTemp)) * dt;

        if (inBand)
            score += dt;

        if (temp > tripTemp)
            scram("HIGH CORE TEMPERATURE");
        else if (n > tripPower)
            scram("HIGH NEUTRON FLUX");
        else if (period > 0 && period < tripPeriod && n > 0.5)
            scram("SHORT PERIOD");
    }

    // the horn: once as each critical warning comes on
    onHighTempChanged: if (highTemp && phase === "run")
        critical("HIGH TEMP")
    onHighFluxChanged: if (highFlux && phase === "run")
        critical("HIGH FLUX")
    onCritical: Sounds.play("alarm", 0.35)

    Timer {
        interval: 50
        repeat: true
        running: root.live && root.phase === "run"
        onTriggered: root.step(0.05)
    }

    // ---- the best run, kept --------------------------------------------
    function save(): void {
        store.setText(JSON.stringify({ best: root.best }));
    }

    FileView {
        id: store

        path: Apps.stateDir + "/simulator.json"
        printErrors: false
        onLoaded: {
            try {
                const json = JSON.parse(text());
                if (json && typeof json.best === "number")
                    root.best = json.best;
            } catch (err) {
                Logger.warn("simulator", `can't read ${path}: ${err}`);
            }
        }
    }

    // FileView won't make the folder for its first write
    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", Apps.stateDir])
}
