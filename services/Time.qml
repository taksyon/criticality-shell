// services/Time.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// The clock, to the second: `now`, its hours and minutes as the bar shows
// them (bar.clock.twentyFourHour), and durations as text.
Singleton {
    id: root

    readonly property date now: clock.date
    readonly property bool twentyFour: Config.bar.clock.twentyFourHour

    readonly property string hours: {
        const h = now.getHours();
        return pad(twentyFour ? h : (h % 12 || 12));
    }
    readonly property string minutes: pad(now.getMinutes())
    readonly property string seconds: pad(now.getSeconds())
    readonly property string amPm: now.getHours() < 12 ? "AM" : "PM"

    function pad(n: int): string {
        return n < 10 ? "0" + n : String(n);
    }

    function format(fmt: string): string {
        return Qt.formatDateTime(now, fmt);
    }

    // "3d 04:12" / "04:12:09"
    function duration(seconds: real): string {
        const s = Math.floor(seconds);
        const d = Math.floor(s / 86400);
        const h = Math.floor((s % 86400) / 3600);
        const m = Math.floor((s % 3600) / 60);
        if (d > 0)
            return `${d}d ${pad(h)}:${pad(m)}`;
        return `${pad(h)}:${pad(m)}:${pad(s % 60)}`;
    }

    SystemClock {
        id: clock

        precision: SystemClock.Seconds
    }
}
