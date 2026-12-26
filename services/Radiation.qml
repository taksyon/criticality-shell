// services/Radiation.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// The area radiation monitor: a mock Geiger-Müller tube in the plant (see
// Plant.qml). Nothing here is measured. The "true" dose rate follows the
// core: natural background at idle, a little more under load, and a jump
// when the core outlet runs hot (SCRAM advisory). The tube counts at random
// (Poisson) at that rate, and the reading is worked out from the counts the
// way a survey meter does, with a time constant, so it wanders like a real
// one does near background.
//
// The rates are realistic: ~0.1 µSv/h is ordinary background, the ALERT
// setpoint is 2.5 µSv/h and HIGH 25 µSv/h, and the tube's sensitivity is an
// SBM-20's (about 175 counts per minute per µSv/h).
//
// It ticks fast (10 Hz) while something with the speaker shows it
// (`listeners`, counted up and down by whatever displays it), once a second
// while a page shows only the figures (`watchers`), and not at all
// otherwise (nor behind the lock, nor with the screens off, whatever was
// left open): then the alarm level follows the true rate straight away, and
// the dose and the trend are made up in one step when a view comes back.
// The figures change once a second either way, as a survey meter's do: each
// change of one has the whole frame window drawn again.
Singleton {
    id: root

    // counts per second per µSv/h
    readonly property real sensitivity: 2.9
    readonly property real background: 0.10
    readonly property real alertLevel: 2.5
    readonly property real highLevel: 25

    property int listeners: 0
    property int watchers: 0
    readonly property bool ticking: (listeners > 0 || watchers > 0) && Idle.watched

    property int lastLevel: 0
    onLevelChanged: {
        if (level > lastLevel)
            Sounds.play("rad-alert");
        lastLevel = level;
    }

    // what the tube is exposed to, µSv/h
    readonly property real trueRate: background + 0.55 * Plant.activity * Plant.activity + (Plant.overTemp ? 8 : 0)

    // the reading: counts smoothed with the meter's time constant, as it
    // was last shown, and as the tube has it now
    property real cps: trueRate * sensitivity
    property real tube: 0
    property real shownAt: 0
    // the dose since the last reading was shown, µSv
    property real owed: 0
    readonly property real cpm: cps * 60
    readonly property real doseRate: cps / sensitivity // µSv/h
    // unseen, the meter is not stepped, and the alarm goes on what the tube
    // is exposed to (the reading's own mean)
    readonly property real alarmRate: ticking ? doseRate : trueRate
    readonly property int level: alarmRate >= highLevel ? 2 : alarmRate >= alertLevel ? 1 : 0
    readonly property string levelName: ["NORMAL", "ALERT", "HIGH RAD"][level]

    // dose since the shell started, µSv
    property real shiftDose: 0
    // year to date: a steady mock occupational dose for the days gone by
    // (a few µSv a working day, fixed per operator), plus this shift
    readonly property real dailyDose: 2 + (hash(Quickshell.env("USER") ?? "") % 400) / 100
    readonly property real ytdDose: dayOfYear(Time.now) * dailyDose * 5 / 7 + shiftDose
    // the administrative control level: 20 mSv a year
    readonly property real annualLimit: 20000

    // log10 of the reading every 2 s, for the trend: -2 (0.01) .. 2 (100)
    property list<real> trace: []
    readonly property int traceCapacity: 90

    // a count just landed: flash the lamp, click the speaker
    signal counted(int n)

    function hash(s: string): int {
        let h = 7;
        for (let i = 0; i < s.length; i++)
            h = (h * 31 + s.charCodeAt(i)) % 1000003;
        return h;
    }

    function dayOfYear(d: date): int {
        return Math.floor((d - new Date(d.getFullYear(), 0, 1)) / 86400000);
    }

    // a dose in µSv, in the unit that suits it
    function formatDose(uSv: real): string {
        return uSv >= 1000 ? (uSv / 1000).toFixed(2) + " mSv" : uSv.toFixed(uSv < 10 ? 2 : 1) + " µSv";
    }

    function poisson(lambda: real): int {
        if (lambda > 30)
            return Math.max(0, Math.round(lambda + Math.sqrt(lambda) * gauss()));
        const l = Math.exp(-lambda);
        let k = 0, p = 1;
        do {
            k++;
            p *= Math.random();
        } while (p > l)
        return k - 1;
    }

    function gauss(): real {
        return Math.sqrt(-2 * Math.log(1 - Math.random())) * Math.cos(2 * Math.PI * Math.random());
    }

    property real lastTick: Date.now()
    property real lastTrace: Date.now() - 2000

    // a view is back after a time unseen: the dose for the gap at the
    // present rate, the trend's missed points, the meter at its mean
    function catchUp(): void {
        const now = Date.now();
        const dt = (now - lastTick) / 1000;
        lastTick = now;
        if (dt > 0)
            shiftDose += trueRate * dt / 3600;
        const missed = Math.min(traceCapacity, Math.floor((now - lastTrace) / 2000));
        if (missed > 0) {
            lastTrace = now;
            const t = trace.slice(Math.max(0, trace.length - (traceCapacity - missed)));
            const v = Math.log10(Math.max(0.01, trueRate));
            for (let i = 0; i < missed; i++)
                t.push(v);
            trace = t;
        }
        cps = trueRate * sensitivity;
        tube = cps;
        shownAt = now;
    }
    // the figures brought up to the tube
    function show(now: real): void {
        shownAt = now;
        cps = tube;
        shiftDose += owed;
        owed = 0;
    }
    // (Unseen, the meter reads its mean again, as it did before the first
    // view: left at what it last read, the alarm would be taken from that
    // old reading for a moment as the next view opened, and sound for a
    // rise that never was.)
    onTickingChanged: {
        if (ticking) {
            catchUp();
            return;
        }
        shiftDose += owed;
        owed = 0;
        cps = Qt.binding(() => trueRate * sensitivity);
    }

    Timer {
        running: root.ticking
        repeat: true
        interval: root.listeners > 0 ? 100 : 1000
        onTriggered: {
            const now = Date.now();
            const dt = Math.min(5, (now - root.lastTick) / 1000);
            root.lastTick = now;
            if (dt <= 0)
                return;

            const n = root.poisson(root.trueRate * root.sensitivity * dt);
            if (n > 0) {
                root.counted(n);
                // the speaker is on the monitor: heard while the core
                // monitor is open
                if (root.listeners > 0)
                    Sounds.count(n, dt * 1000);
            }
            // a survey meter's time constant: slow near background, where
            // the counts are sparse, quicker once the rate climbs
            const tau = root.tube < 5 ? 18 : root.tube < 50 ? 6 : 2;
            root.tube += (n / dt - root.tube) * Math.min(1, dt / tau);
            root.owed += root.tube / root.sensitivity * dt / 3600;
            // (a step short of a second will do: the ticks are not exact)
            if (now - root.shownAt >= 950)
                root.show(now);

            if (now - root.lastTrace >= 2000) {
                root.lastTrace = now;
                const t = root.trace.slice(-(root.traceCapacity - 1));
                t.push(Math.log10(Math.max(0.01, root.doseRate)));
                root.trace = t;
            }
        }
    }
}
