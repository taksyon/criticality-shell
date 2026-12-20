// services/WorldClocks.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The world clocks on the clock panel (modules/chrono/ClockExtras.qml):
// clock.zones, each { label, tz } with tz a name from the TZ database
// ("Asia/Tokyo"). QML's Date knows only the local zone, so each zone's
// offset from UTC is asked of `date` (TZ set) once a minute, and only
// while a panel showing them is out (it counts itself in `watchers`).
// The time then comes from the offset and the shell's own clock.
Singleton {
    id: root

    readonly property var zones: (Config.clock?.zones ?? []).filter(z => z && z.tz)
    property int watchers: 0
    // tz -> minutes east of UTC, as last asked
    property var offsets: ({})

    // { label, tz, time "HH:MM", offset "+09:00", days (-1, 0, +1 from
    // here), known } for `now` (epoch ms)
    function rows(now: real): var {
        const here = new Date(now);
        const hereDay = Math.floor((now - here.getTimezoneOffset() * 60000) / 86400000);
        return zones.map(z => {
            const off = offsets[z.tz];
            if (off === undefined)
                return {
                    label: z.label || z.tz,
                    tz: z.tz,
                    time: "--:--",
                    offset: "",
                    days: 0,
                    known: false
                };
            const t = now + off * 60000;
            const d = new Date(t);
            const two = n => String(n).padStart(2, "0");
            const a = Math.abs(off);
            const rel = off + here.getTimezoneOffset();
            return {
                label: z.label || z.tz.split("/").pop().replace(/_/g, " "),
                tz: z.tz,
                time: two(d.getUTCHours()) + ":" + two(d.getUTCMinutes()),
                offset: "UTC" + (off < 0 ? "-" : "+") + two(Math.floor(a / 60)) + ":" + two(a % 60),
                relative: (rel < 0 ? "-" : "+") + Math.floor(Math.abs(rel) / 60) + (Math.abs(rel) % 60 ? ":" + two(Math.abs(rel) % 60) : "") + "h",
                days: Math.floor(t / 86400000) - hereDay,
                known: true
            };
        });
    }

    Process {
        id: ask

        command: ["sh", "-c", "for z in \"$@\"; do TZ=\"$z\" date +%z; done", "sh", ...root.zones.map(z => String(z.tz))]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const o = {};
                root.zones.forEach((z, i) => {
                    const m = (lines[i] ?? "").match(/^([+-])(\d\d)(\d\d)$/);
                    if (m)
                        o[z.tz] = (m[1] === "-" ? -1 : 1) * (Number(m[2]) * 60 + Number(m[3]));
                });
                root.offsets = o;
            }
        }
    }

    // (an unknown name gives UTC from `date`, so it reads +00:00)
    Timer {
        running: root.watchers > 0 && root.zones.length > 0
        interval: 60000
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!ask.running)
            ask.running = true
    }
}
