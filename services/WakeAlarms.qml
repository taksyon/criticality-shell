// services/WakeAlarms.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// Wake alarms: times of day that ring (the timer in services/Chrono.qml
// only counts down). Each is { id, time "HH:MM", days [0-6, Monday is 0;
// empty for every day], label, enabled }, kept in
// $XDG_STATE_HOME/criticality/wake-alarms.json and edited on the clock
// panel (modules/chrono/ClockExtras.qml) or over IPC.
//
// One Timer waits for the next one due, of all of them. Its clock stands
// still while the machine sleeps, so it is set again on waking (logind's
// PrepareForSleep false; the shell's clock, services/Time.qml, is put right
// at the same word), and anything that came due while asleep rings
// then if it is no more than `grace` late; older than that, it is let go.
//
// Going off: a toast that stays and the bell, over and over, until the
// toast is put away, STOP is pressed or SNOOZE (9 minutes) is.
//
//   crit-shell ipc call alarm add 07:30 mon-fri Wake
//   crit-shell ipc call alarm list
//   crit-shell ipc call alarm remove 2          (by id, or by time 07:30)
//   crit-shell ipc call alarm enable 2 | disable 2
//   crit-shell ipc call alarm stop | snooze
Singleton {
    id: root

    property var alarms: []
    // { id: epoch ms } for snoozed ones
    property var snoozed: ({})
    // the one ringing, or null
    property var ringing: null
    property var ringToast: null
    readonly property real snoozeMs: 9 * 60000
    readonly property real grace: 30 * 60000
    // the last moment looked at: everything due up to it has rung
    property real lastCheck: Date.now()
    readonly property var dayNames: ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    // ---- when -----------------------------------------------------------

    // the first moment after `from` (epoch ms) that `a` goes off, or 0
    function nextFire(a: var, from: real): real {
        if (!a || !a.enabled)
            return 0;
        const hm = String(a.time).split(":").map(Number);
        const base = new Date(from);
        for (let d = 0; d <= 7; d++) {
            const t = new Date(base.getFullYear(), base.getMonth(), base.getDate() + d, hm[0], hm[1], 0, 0);
            const wd = (t.getDay() + 6) % 7;
            if (t.getTime() > from && (!a.days || a.days.length === 0 || a.days.includes(wd)))
                return t.getTime();
        }
        return 0;
    }

    function nextOf(a: var): real {
        const s = snoozed[a.id] ?? 0;
        const n = nextFire(a, Date.now());
        return s > 0 && (n === 0 || s < n) ? s : n;
    }

    // ring whatever came due since the last look, then wait for the next
    function check(): void {
        const now = Date.now();
        let due = null;
        for (const a of alarms) {
            const s = snoozed[a.id] ?? 0;
            const at = s > 0 ? s : nextFire(a, lastCheck);
            if (at > 0 && at <= now && now - at <= grace)
                due = a;
            if (s > 0 && s <= now)
                delete snoozed[a.id];
        }
        lastCheck = now;
        if (due)
            goOff(due);
        arm();
    }

    function arm(): void {
        if (!loaded)
            return;
        let soonest = 0;
        for (const a of alarms) {
            const n = nextOf(a);
            if (n > 0 && (soonest === 0 || n < soonest))
                soonest = n;
        }
        if (soonest > 0) {
            due.interval = Math.max(1, Math.min(2147483000, soonest - Date.now() + 5));
            due.restart();
        } else {
            due.stop();
        }
    }

    Timer {
        id: due

        onTriggered: root.check()
    }

    // (for the rig, which has no logind to say it)
    readonly property alias logind: session
    LogindSession {
        id: session

        onPrepareForSleep: sleeping => {
            if (sleeping) {
                due.stop();
            } else {
                // (from here, as this is up from the start whatever is set:
                // the lock can be turned off, and its logind with it)
                Time.look();
                root.check();
            }
        }
    }

    // ---- ringing --------------------------------------------------------

    function goOff(a: var): void {
        if (ringing)
            quiet();
        ringing = a;
        const what = a.label || "Alarm";
        Logger.info("wake-alarm", what + " at " + a.time);
        // 0: it stays until put away, which also stops the bell
        ringToast = Toasts.show("Wake alarm", `${what}, ${a.time}`, "alarm", "warn", 0);
        Sounds.toastQuietUntil = Date.now() + 200;
        Sounds.loop("bell");
        // a ring nobody hears stops after ten minutes
        bellOff.restart();
    }

    function quiet(): void {
        if (!ringing)
            return;
        ringing = null;
        bellOff.stop();
        Sounds.stop("bell");
        if (ringToast) {
            const t = ringToast;
            ringToast = null;
            Toasts.dismiss(t);
        }
    }

    function snooze(): void {
        if (!ringing)
            return;
        // (wake-alarms.json can't be read: the bell stops, the snooze is refused)
        if (!store.canChange()) {
            quiet();
            return;
        }
        const s = Object.assign({}, snoozed);
        s[ringing.id] = Date.now() + snoozeMs;
        snoozed = s;
        quiet();
        save();
        arm();
    }

    Timer {
        id: bellOff

        interval: 10 * 60000
        onTriggered: root.quiet()
    }

    // the toast put away by hand stops it too
    Connections {
        target: root.ringToast ? Toasts : null

        function onToastsChanged(): void {
            if (root.ringToast && !Toasts.toasts.includes(root.ringToast)) {
                root.ringToast = null;
                root.quiet();
            }
        }
    }

    // ---- editing --------------------------------------------------------

    // "mon-fri", "sat,sun", "weekdays", "weekends", "daily"/"" -> [0-6]
    function parseDays(text: string): var {
        const t = String(text ?? "").trim().toLowerCase();
        if (t === "" || t === "daily" || t === "every" || t === "all")
            return [];
        if (t === "weekdays")
            return [0, 1, 2, 3, 4];
        if (t === "weekends")
            return [5, 6];
        const out = [];
        for (const part of t.split(",")) {
            const r = part.split("-").map(p => dayNames.indexOf(p.trim().slice(0, 3)));
            if (r.some(i => i < 0))
                return null;
            if (r.length === 1)
                out.push(r[0]);
            else
                for (let i = r[0]; ; i = (i + 1) % 7) {
                    out.push(i);
                    if (i === r[1])
                        break;
                }
        }
        return [...new Set(out)].sort();
    }

    function daysText(days: var): string {
        if (!days || days.length === 0 || days.length === 7)
            return "daily";
        const k = days.join(",");
        if (k === "0,1,2,3,4")
            return "mon-fri";
        if (k === "5,6")
            return "sat-sun";
        return days.map(d => dayNames[d]).join(",");
    }

    // "7:30", "07:30", "0730" -> "07:30", or ""
    function parseTime(text: string): string {
        const m = String(text).trim().match(/^(\d{1,2}):?(\d{2})$/);
        if (!m || Number(m[1]) > 23 || Number(m[2]) > 59)
            return "";
        return String(Number(m[1])).padStart(2, "0") + ":" + m[2];
    }

    // Each change looks at the file first (an outside change is taken, and
    // the change made on it). While wake-alarms.json can't be read it is
    // refused: add() gives null, update() and remove() do nothing, and
    // `refusal` says why.
    function add(time: string, days: var, label: string): var {
        if (!store.canChange())
            return null;
        const id = alarms.reduce((n, a) => Math.max(n, a.id), 0) + 1;
        const a = {
            id: id,
            time: time,
            days: days,
            label: label || "Alarm",
            enabled: true
        };
        alarms = [...alarms, a].sort((x, y) => x.time.localeCompare(y.time));
        changed();
        return a;
    }

    function update(id: int, fields: var): void {
        if (!store.canChange())
            return;
        alarms = alarms.map(a => a.id === id ? Object.assign({}, a, fields) : a).sort((x, y) => x.time.localeCompare(y.time));
        if (fields.enabled === false || fields.time !== undefined || fields.days !== undefined) {
            const s = Object.assign({}, snoozed);
            delete s[id];
            snoozed = s;
        }
        changed();
    }

    function remove(id: int): void {
        if (!store.canChange())
            return;
        if (ringing && ringing.id === id)
            quiet();
        alarms = alarms.filter(a => a.id !== id);
        const s = Object.assign({}, snoozed);
        delete s[id];
        snoozed = s;
        changed();
    }

    function changed(): void {
        lastCheck = Date.now();
        save();
        arm();
    }

    function find(key: string): var {
        const t = parseTime(key);
        return alarms.find(a => String(a.id) === String(key).trim() || (t !== "" && a.time === t)) ?? null;
    }

    function describe(a: var): string {
        const n = nextOf(a);
        return `${a.id}  ${a.time}  ${daysText(a.days)}  ${a.enabled ? "on " : "off"}  ${a.label}` + (n > 0 ? `  (next ${Qt.formatDateTime(new Date(n), "ddd hh:mm")}${snoozed[a.id] ? ", snoozed" : ""})` : "");
    }

    // ---- kept -----------------------------------------------------------

    property bool loaded: false
    // "", or what a refused change says: wake-alarms.json can't be read
    readonly property string refusal: store.refusal

    function save(): void {
        if (!loaded)
            return;
        store.save({
            alarms: alarms,
            snoozed: snoozed
        });
    }

    // what the file holds: at the start, and as it is changed elsewhere
    function takeFile(value: var): void {
        const j = value ?? {};
        root.alarms = (Array.isArray(j.alarms) ? j.alarms : []).filter(a => a && root.parseTime(a.time) !== "").map(a => ({
                    id: Number(a.id) || 0,
                    time: root.parseTime(a.time),
                    days: Array.isArray(a.days) ? a.days.map(Number).filter(d => d >= 0 && d < 7) : [],
                    label: String(a.label ?? "Alarm"),
                    enabled: a.enabled !== false
                }));
        root.snoozed = j.snoozed && typeof j.snoozed === "object" ? j.snoozed : {};
    }

    StateFile {
        id: store

        name: "wake-alarms.json"
        tag: "wake-alarm"
        onTaken: (value, outside) => {
            root.takeFile(value);
            if (!outside)
                root.loaded = true;
            else
                root.arm();
        }
    }
    onLoadedChanged: {
        // what came due while the shell was down is let go, not rung
        lastCheck = Date.now();
        arm();
    }

    IpcHandler {
        target: "alarm"

        // a wake alarm at HH:MM, on days mon-fri, sat,sun, weekdays, weekends
        // or daily ("" for every day; a word that is no days starts the label)
        function add(time: string, days: string, label: string): string {
            const t = root.parseTime(time);
            if (t === "")
                return "not a time: " + time;
            if (!store.canChange())
                return root.refusal;
            let d = root.parseDays(days);
            let l = label;
            if (d === null) {
                // no days given: that word starts the label
                d = [];
                l = (days + " " + (label ?? "")).trim();
            }
            return root.describe(root.add(t, d, l));
        }
        // the wake alarms; stop or snooze a ringing one
        function list(): string {
            return root.alarms.map(a => root.describe(a)).join("\n") || "no alarms";
        }
        function stop(): void {
            root.quiet();
        }
        function snooze(): void {
            root.snooze();
        }
        // one of them, by its id or its HH:MM
        function remove(which: string): string {
            if (!store.canChange())
                return root.refusal;
            const a = root.find(which);
            if (!a)
                return "no alarm " + which;
            root.remove(a.id);
            return "removed " + a.time + " " + a.label;
        }
        function enable(which: string): string {
            if (!store.canChange())
                return root.refusal;
            const a = root.find(which);
            if (!a)
                return "no alarm " + which;
            root.update(a.id, {
                enabled: true
            });
            return root.describe(root.find(String(a.id)));
        }
        function disable(which: string): string {
            if (!store.canChange())
                return root.refusal;
            const a = root.find(which);
            if (!a)
                return "no alarm " + which;
            root.update(a.id, {
                enabled: false
            });
            return root.describe(root.find(String(a.id)));
        }
    }
}
