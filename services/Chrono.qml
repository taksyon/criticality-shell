// services/Chrono.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The timer and the stopwatch (modules/chrono shows them, out of the right
// frame under the calculator). They run here, whether their plate is out or
// not, on whichever screen, and are kept in
// $XDG_STATE_HOME/criticality/chrono.json, so a restart of the shell
// doesn't lose them: a timer counts to a moment, not down a number.
//
// The timer goes off with a bell (timer.ring seconds of it, or until
// stopped) and a toast; its slot in the frame flashes until it is stopped.
//
//   crit-shell ipc call timer toggle | open | close
//   crit-shell ipc call timer start 5m      (90s, 1h30m, 1:30, 25: minutes)
//   crit-shell ipc call timer pause | resume | reset | stop | status
//   crit-shell ipc call stopwatch toggle | start | stop | lap | reset | open | status
Singleton {
    id: root

    readonly property bool armed: true

    // ---- the timer ------------------------------------------------------

    // what it was last set to, in ms
    property real setMs: 5 * 60000
    // running: the moment it goes off (epoch ms); 0 when stopped
    property real endsAt: 0
    // stopped: what is left (setMs when reset, less once paused)
    property real leftMs: setMs
    // it has gone off and nobody has stopped it yet
    property bool ringing: false
    readonly property bool running: endsAt > 0
    readonly property bool paused: !running && leftMs > 0 && leftMs < setMs
    readonly property real remaining: running ? Math.max(0, endsAt - now) : leftMs

    // ---- the stopwatch --------------------------------------------------

    // running: the moment it was last started; 0 when stopped
    property real swStart: 0
    // the time run before that
    property real swBanked: 0
    // { n, at (the time on the watch), split (since the lap before) },
    // the latest first
    property var laps: []
    readonly property bool swRunning: swStart > 0
    readonly property real elapsed: swBanked + (swRunning ? Math.max(0, now - swStart) : 0)

    // ---- the clock both read --------------------------------------------

    // the time now, ticking while something runs and someone is looking
    // (a plate that is out counts itself in `watchers`; not behind the lock
    // or dark screens. What goes off has a clock of its own, below)
    property real now: Date.now()
    property int watchers: 0

    Timer {
        running: (root.running || root.swRunning) && root.watchers > 0 && Idle.watched
        interval: root.swRunning ? 31 : 200
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    // ---- what is done to them -------------------------------------------

    // "#:##" or "#:##:##" for ms; `hundredths` adds ".##"
    function format(ms: real, hundredths: bool): string {
        // a timer shows the second it is in, rounded up, so it reads 0:00
        // only when it goes off
        const total = hundredths ? Math.floor(ms / 10) : Math.ceil(ms / 1000) * 100;
        const cs = total % 100, s = Math.floor(total / 100) % 60, m = Math.floor(total / 6000) % 60, h = Math.floor(total / 360000);
        const two = n => String(n).padStart(2, "0");
        return (h > 0 ? h + ":" + two(m) : two(m)) + ":" + two(s) + (hundredths ? "." + two(cs) : "");
    }

    // a duration as typed: 90s, 5m, 1h30m, 1:30 (m:ss), 1:00:00, or a bare
    // number of minutes. -1 if it isn't one
    function parse(text: string): real {
        const t = String(text).trim().toLowerCase();
        if (/^\d+(\.\d+)?$/.test(t))
            return Number(t) * 60000;
        if (/^\d+(:\d{1,2}){1,2}$/.test(t)) {
            const parts = t.split(":").map(Number);
            return parts.reduce((acc, n) => acc * 60 + n, 0) * 1000;
        }
        const m = t.match(/^(?:(\d+(?:\.\d+)?)h)?\s*(?:(\d+(?:\.\d+)?)m(?:in)?)?\s*(?:(\d+(?:\.\d+)?)s)?$/);
        if (m && (m[1] || m[2] || m[3]))
            return ((Number(m[1] ?? 0) * 60 + Number(m[2] ?? 0)) * 60 + Number(m[3] ?? 0)) * 1000;
        return -1;
    }

    // The keys below change chrono.json: while it can't be read each is
    // refused (nothing changes; services/StateFile.qml says so, and
    // `refusal` says why), but the bell is still put quiet.
    readonly property string refusal: store.refusal

    // set the timer (stopped) to `ms`
    function set(ms: real): void {
        quiet();
        if (!store.canChange())
            return;
        endsAt = 0;
        setMs = Math.max(1000, Math.min(100 * 3600000, ms));
        leftMs = setMs;
        save();
    }
    function start(): void {
        quiet();
        if (running || !store.canChange())
            return;
        if (leftMs <= 0)
            leftMs = setMs;
        now = Date.now();
        endsAt = now + leftMs;
        save();
    }
    function pause(): void {
        if (!running || !store.canChange())
            return;
        leftMs = Math.max(0, endsAt - Date.now());
        endsAt = 0;
        save();
    }
    function toggle(): void {
        if (ringing)
            reset();
        else if (running)
            pause();
        else
            start();
    }
    // back to what it was set to, stopped
    function reset(): void {
        quiet();
        if (!store.canChange())
            return;
        endsAt = 0;
        leftMs = setMs;
        save();
    }
    // a minute more (or `ms`): on a running timer, on a stopped one, or
    // on one that has just gone off (snooze)
    function add(ms: real): void {
        if (!store.canChange()) {
            quiet();
            return;
        }
        if (ringing) {
            quiet();
            leftMs = 0;
            setMs = ms;
            endsAt = Date.now() + ms;
        } else if (running) {
            endsAt += ms;
            setMs += ms;
        } else {
            leftMs = Math.min(100 * 3600000, leftMs + ms);
            setMs = Math.max(setMs, leftMs);
        }
        save();
    }

    // the bell stops (and the slot stops flashing)
    function quiet(): void {
        if (!ringing)
            return;
        ringing = false;
        bellOff.stop();
        Sounds.stop("timer");
    }

    function goOff(late: real): void {
        endsAt = 0;
        leftMs = 0;
        save();
        const said = format(setMs, false);
        ringing = true;
        Logger.info("timer", said + " up");
        Toasts.show("TIMER", `${said} up`, "timer", "warn", -1, "app:timer");
        const s = Config.timer.ring;
        if (s === 0)
            return;
        Sounds.toastQuietUntil = Date.now() + 200;
        Sounds.loop("timer");
        if (s > 0) {
            bellOff.interval = s * 1000;
            bellOff.restart();
        }
    }

    // the moment it goes off: one shot, set again whenever endsAt moves
    Timer {
        id: due

        onTriggered: {
            const late = Date.now() - root.endsAt;
            if (root.endsAt <= 0)
                return;
            if (late < -20)
                // (early: the clock was moved, or it woke from sleep)
                root.arm();
            else
                root.goOff(late);
        }
    }
    function arm(): void {
        if (endsAt > 0 && loaded) {
            due.interval = Math.max(1, Math.min(2147483000, endsAt - Date.now()));
            due.restart();
        } else {
            due.stop();
        }
    }
    onEndsAtChanged: arm()
    onLoadedChanged: arm()

    // and a look every second while it runs: the one shot's clock stands
    // still while the machine sleeps, so after a sleep it would be late
    Timer {
        running: root.endsAt > 0 && root.loaded
        interval: 1000
        repeat: true
        onTriggered: if (Date.now() >= root.endsAt)
            root.goOff(Date.now() - root.endsAt)
    }

    Timer {
        id: bellOff

        onTriggered: Sounds.stop("timer")
    }

    // ---- the stopwatch's keys -------------------------------------------

    function swToggle(): void {
        if (!store.canChange())
            return;
        if (swRunning) {
            swBanked += Date.now() - swStart;
            swStart = 0;
        } else {
            now = Date.now();
            swStart = now;
        }
        save();
    }
    function lap(): void {
        if (!swRunning || !store.canChange())
            return;
        // (`now` only ticks while the plate is out: a lap over IPC reads
        // the clock itself)
        now = Date.now();
        const at = elapsed;
        const before = laps.length > 0 ? laps[0].at : 0;
        laps = [
            {
                n: laps.length + 1,
                at: at,
                split: at - before
            }
        ].concat(laps).slice(0, 99);
        save();
    }
    function swReset(): void {
        if (!store.canChange())
            return;
        swStart = 0;
        swBanked = 0;
        laps = [];
        save();
    }

    // ---- kept through a restart -----------------------------------------

    property bool loaded: false

    // written at once: they change only at a key, and a shell stopped
    // straight after one mustn't lose it
    function save(): void {
        if (!loaded)
            return;
        store.save({
            setMs: setMs,
            endsAt: endsAt,
            leftMs: leftMs,
            swStart: swStart,
            swBanked: swBanked,
            laps: laps
        });
    }

    // (the shell's own: read at the start only)
    StateFile {
        id: store

        name: "chrono.json"
        tag: "chrono"
        follow: false
        onTaken: value => {
            let late = 0;
            if (value && typeof value === "object") {
                const j = value;
                root.setMs = Number(j.setMs) || root.setMs;
                root.leftMs = Number(j.leftMs) || 0;
                root.endsAt = Number(j.endsAt) || 0;
                root.swStart = Number(j.swStart) || 0;
                root.swBanked = Number(j.swBanked) || 0;
                root.laps = Array.isArray(j.laps) ? j.laps : [];
                // gone off while the shell was down: said, not rung
                late = root.endsAt > 0 ? Date.now() - root.endsAt : 0;
                if (late > 60000) {
                    Toasts.show("TIMER", `${root.format(root.setMs, false)} went off at ${Qt.formatTime(new Date(root.endsAt), "hh:mm")}`, "timer", "info", -1, "app:timer");
                    root.endsAt = 0;
                    root.leftMs = 0;
                }
            }
            root.loaded = true;
            if (late > 60000)
                root.save();
        }
    }

    // ---- IPC --------------------------------------------------------------

    IpcHandler {
        target: "timer"

        // the timer and stopwatch plate, on the timer
        function toggle(): void {
            ShellState.chronoRequested(true, "timer");
        }
        function open(): void {
            ShellState.chronoRequested(false, "timer");
        }
        function close(): void {
            ShellState.chronoCloseRequested();
        }
        // set it and start it: 90s, 5m, 1h30m, 1:30, or minutes; "" starts it
        // as set
        function start(duration: string): string {
            if (!store.canChange()) {
                root.quiet();
                return root.refusal;
            }
            if (duration) {
                const ms = root.parse(duration);
                if (ms <= 0)
                    return "not a duration: " + duration + " (as 90s, 5m, 1h30m, 1:30, or minutes)";
                root.set(ms);
            }
            root.start();
            return "running: " + root.format(root.remaining, false);
        }
        // as its keys do
        function pause(): void {
            root.pause();
        }
        function resume(): void {
            root.start();
        }
        function reset(): void {
            root.reset();
        }
        // stop the bell, and hold the timer where it is
        function stop(): void {
            root.quiet();
            root.pause();
        }
        // running, paused, stopped or ringing, and how long is left of how
        // long
        function status(): string {
            root.now = Date.now();
            return (root.ringing ? "ringing" : root.running ? "running" : root.paused ? "paused" : "stopped") + " " + root.format(root.remaining, false) + " of " + root.format(root.setMs, false);
        }
    }

    IpcHandler {
        target: "stopwatch"

        // the plate, on the stopwatch
        function toggle(): void {
            ShellState.chronoRequested(true, "stopwatch");
        }
        function open(): void {
            ShellState.chronoRequested(false, "stopwatch");
        }
        // as its keys do; lap says the lap and its split, status whether it
        // runs, the time and how many laps
        function start(): void {
            if (!root.swRunning)
                root.swToggle();
        }
        function stop(): void {
            if (root.swRunning)
                root.swToggle();
        }
        function lap(): string {
            if (!store.canChange())
                return root.refusal;
            root.lap();
            return root.laps.length > 0 ? "lap " + root.laps[0].n + " " + root.format(root.laps[0].split, true) : "not running";
        }
        function reset(): void {
            root.swReset();
        }
        function status(): string {
            root.now = Date.now();
            return (root.swRunning ? "running " : "stopped ") + root.format(root.elapsed, true) + (root.laps.length > 0 ? ", " + root.laps.length + " laps" : "");
        }
    }
}
