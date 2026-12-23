// services/NightLight.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// Night light: the screen warms toward nightLight.night in the evening and
// back to nightLight.day in the morning, on the sun's own timetable where
// you are (the weather's location: dashboard.weather.location, or found by
// IP). The evening ramp starts nightLight.evening minutes before sunset and
// is full nightLight.dusk minutes after it; the morning one is the same
// turned round (from `dusk` before sunrise to `evening` after it), so it
// follows the seasons. nightLight.schedule "21:00-07:00" sets fixed times
// instead, with half-hour ramps outside them.
//
// AUTO follows that. ON or OFF holds warm or neutral until the next sunrise
// or sunset (or schedule time), then it is AUTO again. The night warmth set
// on the control panel is kept with them in
// $XDG_STATE_HOME/criticality/nightlight.json.
//
// Hyprland's colour transform does the warming (hyprsunset, run by the
// shell while this is on, and set over `hyprctl hyprsunset`): the screen
// goes back to neutral when the shell stops. Not with gammastep or wlsunset
// running too: they would warm it twice.
//   crit-shell ipc call nightlight status | auto | on | off | toggle | warmth 3400
Singleton {
    id: root

    readonly property bool enabled: Config.nightLight.enabled && !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    // "auto", "on" (warm), "off" (neutral)
    property string mode: "auto"
    // when an ON or OFF gives way to AUTO again (ms); 0 never
    property real holdUntil: 0
    // the night's temperature, K: the control panel's rod, else the setting
    property int night: Config.nightLight.night
    readonly property int day: Config.nightLight.day
    // the place the sun is reckoned for: the weather's, kept for offline starts
    property real lat: NaN
    property real lon: NaN
    readonly property bool located: !isNaN(lat) && !isNaN(lon)
    readonly property var fixed: parseSchedule(Config.nightLight.schedule)

    // ticked every half minute (and on any change of plan)
    property real now: Date.now()
    // 0 neutral .. 1 full night, on the schedule alone
    readonly property real autoWarmth: warmthAt(now)
    readonly property real warmth: mode === "on" ? 1 : mode === "off" ? 0 : autoWarmth
    readonly property int temperature: Math.round(mix(warmth) / 10) * 10
    // a peek at the night's warmth while the rod is moved by day
    property bool previewing: false
    readonly property int shown: previewing ? night : temperature
    readonly property bool warm: shown < day - 50
    // today's (or the next) sun events, for the panel: {rise, set} as Dates
    readonly property var sun: eventsFor(new Date(now))
    // the next turn: {at, rise} where rise says morning or evening
    readonly property var next: nextTurn(now)

    // mired steps are even steps to the eye: mix in those
    function mix(w: real): real {
        const a = 1e6 / Math.max(1000, day), b = 1e6 / Math.max(1000, night);
        return 1e6 / (a + (b - a) * Math.max(0, Math.min(1, w)));
    }

    // "HH:MM-HH:MM" -> {start, end} in minutes after midnight; null for "sun"
    function parseSchedule(s: string): var {
        const m = /^\s*(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\s*$/.exec(s ?? "");
        if (!m)
            return null;
        return {
            start: (Number(m[1]) % 24) * 60 + Number(m[2]),
            end: (Number(m[3]) % 24) * 60 + Number(m[4])
        };
    }

    // Sunrise and sunset on the local day of `d` (NOAA's sunrise equation,
    // to a minute or so): {rise, set} in ms, or {polar: "day"/"night"}.
    function sunOn(d: date, la: real, lo: real): var {
        const rad = Math.PI / 180;
        const noon = new Date(d.getFullYear(), d.getMonth(), d.getDate(), 12).getTime();
        const n = Math.round(noon / 86400000 + 2440587.5 - 2451545.0 + 0.0008);
        const jStar = n - lo / 360;
        const M = (357.5291 + 0.98560028 * jStar) % 360;
        const C = 1.9148 * Math.sin(M * rad) + 0.02 * Math.sin(2 * M * rad) + 0.0003 * Math.sin(3 * M * rad);
        const L = (M + C + 180 + 102.9372) % 360;
        const transit = 2451545.0 + jStar + 0.0053 * Math.sin(M * rad) - 0.0069 * Math.sin(2 * L * rad);
        const sinD = Math.sin(L * rad) * Math.sin(23.4397 * rad);
        const cosD = Math.cos(Math.asin(sinD));
        const cosW = (Math.sin(-0.833 * rad) - Math.sin(la * rad) * sinD) / (Math.cos(la * rad) * cosD);
        if (cosW > 1)
            return {
                polar: "night"
            };
        if (cosW < -1)
            return {
                polar: "day"
            };
        const w = Math.acos(cosW) / rad / 360;
        const ms = j => (j - 2440587.5) * 86400000;
        return {
            rise: ms(transit - w),
            set: ms(transit + w)
        };
    }

    // the day's turning points, either way: {rise, set} in ms
    function turnsOn(d: date): var {
        const midnight = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
        if (fixed)
            return {
                rise: midnight + fixed.end * 60000,
                set: midnight + fixed.start * 60000
            };
        if (!located)
            // nowhere yet: a plain 07:00 to 19:00 day
            return {
                rise: midnight + 7 * 3600000,
                set: midnight + 19 * 3600000
            };
        const s = sunOn(d, lat, lon);
        if (s.polar === "night")
            return {
                rise: midnight + 12 * 3600000,
                set: midnight + 12 * 3600000
            };
        if (s.polar === "day")
            return {
                rise: midnight,
                set: midnight + 86400000
            };
        return s;
    }
    function eventsFor(d: date): var {
        const t = turnsOn(d);
        return {
            rise: new Date(t.rise),
            set: new Date(t.set)
        };
    }

    // 0 .. 1 at `t`: the evening ramp up, the morning one down
    function warmthAt(t: real): real {
        const d = new Date(t);
        const turns = turnsOn(d);
        // fixed times ramp for half an hour outside them
        const before = (fixed ? 30 : Math.max(0, Config.nightLight.evening)) * 60000;
        const after = (fixed ? 0 : Math.max(0, Config.nightLight.dusk)) * 60000;
        const span = Math.max(60000, before + after);
        const evening = Math.max(0, Math.min(1, (t - (turns.set - before)) / span));
        // fixed: from the end time to half an hour after it
        const morning = fixed ? Math.max(0, Math.min(1, 1 - (t - turns.rise) / span)) : Math.max(0, Math.min(1, 1 - (t - (turns.rise - after)) / span));
        if (fixed && fixed.start < fixed.end)
            // a window inside the day ("13:00-15:00"): warm only in it
            return Math.min(evening, Math.max(0, Math.min(1, 1 - (t - turns.rise) / span)));
        return Math.max(morning, evening);
    }

    // the next sunrise or sunset (or schedule time) after `t`
    function nextTurn(t: real): var {
        const d = new Date(t);
        for (let i = 0; i < 3; i++) {
            const day = new Date(d.getFullYear(), d.getMonth(), d.getDate() + i, 12);
            const turns = turnsOn(day);
            const list = [
                {
                    at: turns.rise,
                    rise: true
                },
                {
                    at: turns.set,
                    rise: false
                }
            ].sort((a, b) => a.at - b.at);
            for (const e of list)
                if (e.at > t + 1000)
                    return e;
        }
        return {
            at: t + 86400000,
            rise: true
        };
    }

    function setMode(m: string): void {
        if (m !== "on" && m !== "off")
            m = "auto";
        mode = m;
        now = Date.now();
        // held until the sun next turns
        holdUntil = m === "auto" ? 0 : nextTurn(now).at;
        save();
    }
    function toggle(): void {
        setMode(warm ? "off" : "on");
    }
    function setNight(k: int): void {
        night = Math.max(1500, Math.min(day, Math.round(k / 50) * 50));
        previewing = true;
        peek.restart();
        save();
    }

    // follows the setting when it is changed there
    Connections {
        target: Config.nightLight

        function onNightChanged(): void {
            root.night = Config.nightLight.night;
            root.save();
        }
    }

    Timer {
        id: peek

        interval: 2500
        onTriggered: root.previewing = false
    }

    // the clock: the ramps move by a few kelvin a minute
    Timer {
        running: root.enabled
        interval: 30000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.now = Date.now();
            if (root.holdUntil > 0 && root.now >= root.holdUntil)
                root.setMode("auto");
        }
    }

    // ---- where: from the weather, which looks it up ------------------------
    Connections {
        target: Weather

        function onLatChanged(): void {
            root.takePlace();
        }
        function onLonChanged(): void {
            root.takePlace();
        }
    }
    function takePlace(): void {
        if (isNaN(Weather.lat) || isNaN(Weather.lon))
            return;
        if (Math.abs(Weather.lat - lat) < 0.01 && Math.abs(Weather.lon - lon) < 0.01)
            return;
        lat = Weather.lat;
        lon = Weather.lon;
        save();
    }
    // the sun's timetable needs a place: have the weather find it, once a
    // day (the forecast it fetches with it is the dashboard's too)
    Timer {
        running: root.enabled && !root.fixed
        interval: 6 * 3600000
        repeat: true
        triggeredOnStart: true
        onTriggered: Weather.touch()
    }

    // ---- the screen: hyprsunset, set over hyprctl ------------------------
    Process {
        id: sunset

        running: root.enabled
        // One hyprsunset to a compositor: one left by an earlier shell (a
        // crash or a restart leaves it running) keeps the screen and makes
        // this one exit at once, and then nothing here changes anything.
        // So any other on THIS compositor goes first: only those whose
        // environment names our Hyprland instance. Another session's (or a
        // test shell's under a nested or fake compositor) is left alone;
        // killing it switched that screen's night light off.
        command: ["sh", "-c", "sig=\"HYPRLAND_INSTANCE_SIGNATURE=$HYPRLAND_INSTANCE_SIGNATURE\"; ours() { for p in $(pgrep -x -u \"$(id -u)\" hyprsunset); do tr '\\0' '\\n' < /proc/$p/environ 2>/dev/null | grep -qxF \"$sig\" && echo $p; done; }; old=$(ours); if [ -n \"$old\" ]; then kill $old; i=0; while [ -n \"$(ours)\" ] && [ $i -lt 20 ]; do sleep 0.1; i=$((i+1)); done; fi; exec setpriv --pdeathsig TERM hyprsunset --identity"]
        onStarted: settle.restart()
        onExited: (code, status) => {
            if (root.enabled)
                Logger.warn("nightlight", `hyprsunset exited (${code}); the screen is neutral`);
        }
    }
    // (it needs a moment to bind its socket)
    Timer {
        id: settle

        interval: 600
        onTriggered: {
            root.sent = -1;
            root.apply();
        }
    }

    // what hyprsunset was last told, K; -1 nothing yet
    property int sent: -1
    property bool dirty: false
    onShownChanged: apply()
    onDayChanged: apply()

    function apply(): void {
        if (!enabled || !sunset.running || settle.running)
            return;
        const k = shown;
        if (k === sent)
            return;
        if (setter.running) {
            dirty = true;
            return;
        }
        dirty = false;
        sent = k;
        setter.command = k >= 6500 && day >= 6500 ? ["hyprctl", "hyprsunset", "identity"] : ["hyprctl", "hyprsunset", "temperature", String(k)];
        setter.running = true;
    }
    Process {
        id: setter

        onExited: if (root.dirty)
            root.apply()
    }

    // two warmers would warm twice: say so once
    Process {
        running: root.enabled
        command: ["sh", "-c", "pgrep -x 'gammastep|wlsunset|redshift' | head -1"]
        stdout: StdioCollector {
            onStreamFinished: if (text.trim() !== "")
                Logger.warn("nightlight", "gammastep, wlsunset or redshift is running too: the screen will be warmed twice. Stop it, or set nightLight.enabled false")
        }
    }

    // ---- kept -------------------------------------------------------------
    property bool loaded: false

    function save(): void {
        if (!loaded)
            return;
        store.setText(JSON.stringify({
            mode: mode,
            holdUntil: holdUntil,
            night: night,
            setting: Config.nightLight.night,
            lat: located ? lat : null,
            lon: located ? lon : null
        }));
    }

    FileView {
        id: store

        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/nightlight.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const j = JSON.parse(text());
                const held = Number(j.holdUntil) || 0;
                if ((j.mode === "on" || j.mode === "off") && held > Date.now()) {
                    root.mode = j.mode;
                    root.holdUntil = held;
                }
                // the rod's warmth, unless the setting has moved since
                if (Number(j.night) > 0 && Number(j.setting) === Config.nightLight.night)
                    root.night = Number(j.night);
                if (j.lat !== null && j.lon !== null && j.lat !== undefined) {
                    root.lat = Number(j.lat);
                    root.lon = Number(j.lon);
                }
            } catch (e) {}
            root.loaded = true;
            root.takePlace();
        }
        onLoadFailed: {
            root.loaded = true;
            root.takePlace();
        }
    }

    IpcHandler {
        target: "nightlight"

        // the night light: its mode, the temperature, the sun's times
        function status(): string {
            root.now = Date.now();
            const f = d => Qt.formatTime(d, "HH:mm");
            const where = root.fixed ? "schedule " + Config.nightLight.schedule : root.located ? `sun at ${root.lat.toFixed(2)}, ${root.lon.toFixed(2)}: rise ${f(root.sun.rise)}, set ${f(root.sun.set)}` : "no place yet (07:00-19:00)";
            return `${root.enabled ? "on" : "off"} · ${root.mode}${root.holdUntil > 0 ? " until " + f(new Date(root.holdUntil)) : ""} · ${root.temperature} K (night ${root.night} K, day ${root.day} K) · ${where}`;
        }
        // hold it warm (on) or neutral (off) until the sun next turns, follow
        // the schedule again (auto), or swap (toggle)
        function on(): void {
            root.setMode("on");
        }
        function off(): void {
            root.setMode("off");
        }
        function auto(): void {
            root.setMode("auto");
        }
        function toggle(): void {
            root.toggle();
        }
        // the night's colour temperature, in kelvin (from 1500 up to the
        // day's, in steps of 50)
        function warmth(kelvin: int): void {
            root.setNight(kelvin);
        }
    }
}
