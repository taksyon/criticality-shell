// services/Time.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// The clock: `now`, to the minute, its hours, minutes and seconds as the bar
// shows them (bar.clock.twentyFourHour), and durations as text.
//
// It goes by the second only while something shows the seconds (`readers`,
// counted by components/SecondsReader.qml) and the screens are on, else by
// the minute: `seconds` is then "00". `now` changes once a minute either
// way, so what follows the day or the minute is not worked out every second.
Singleton {
    id: root

    // the minute it is (Date.now() has the moment)
    readonly property date now: {
        const t = clock.date;
        return new Date(t.getFullYear(), t.getMonth(), t.getDate(), t.getHours(), t.getMinutes());
    }
    // what shows the seconds now
    property int readers: 0
    readonly property bool ticking: readers > 0 && !Idle.screensOff
    readonly property bool twentyFour: Config.bar.clock.twentyFourHour

    readonly property string hours: {
        const h = now.getHours();
        return pad(twentyFour ? h : (h % 12 || 12));
    }
    readonly property string minutes: pad(now.getMinutes())
    readonly property string seconds: pad(clock.date.getSeconds())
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

    // Look at the time again: its timer stands still while the machine
    // sleeps, and by the minute it would be up to a minute behind on waking
    // (Lock, at logind's word).
    function look(): void {
        clock.enabled = false;
        clock.enabled = true;
    }

    // (it looks at the time as the precision changes, so the seconds are
    // right as the screens come on)
    SystemClock {
        id: clock

        precision: root.ticking ? SystemClock.Seconds : SystemClock.Minutes
    }
}
