// services/KeepAwake.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Keep awake: holds off the idle timeouts (dimming, locking, sleeping) for
// a while or until turned off. The shell's own (services/Idle.qml) wait
// while `active`, and the content windows carry a Wayland idle inhibitor
// bound to it, which an idle daemon that honours those (hypridle does)
// waits for too. It is not a logind inhibitor: closing the lid or the
// power key still does what the system has them do (logind, or a service
// of the system's own).
//   criticality-shell ipc call keepAwake set 60   (minutes; 0 off, -1 until off)
//
// It is kept through a restart of the shell within the login session (a
// rebuild restarts it): $XDG_STATE_HOME/criticality/keep-awake.json holds
// {"minutes": 60, "until": <ms since the epoch>} ({"minutes": -1,
// "until": 0} until turned off, {"minutes": 0, "until": 0} off), and the
// start takes it back quietly (no toast): a number of minutes with the
// time it had left, or off if that ran out while the shell was down. In a
// new login (services/Login.qml) it starts off: nobody asked for it in
// this session.
// The file is the shell's alone (`follow: false`: IPC is the way in).
// Keep awake is not refused while it can't be read: the screen can still
// be kept awake, in memory, and what was chosen is written once it reads.
Singleton {
    id: root

    // minutes chosen: 0 off, -1 until turned off
    property int minutes: 0
    property real until: 0
    readonly property bool active: minutes !== 0
    // the choices the control panel offers, in minutes
    readonly property var choices: [0, 30, 60, 120, 240, -1]
    // the file was read at the start, and what it held taken
    readonly property bool ready: store.ready
    // a choice not yet in the file (made while it couldn't be read, or
    // before it was read): written once it can be
    property bool owed: false
    // the longest the expiry waits at a time before it looks again (a
    // Timer's interval is a 32-bit number of ms); a check shortens it
    property real longest: 86400000

    function set(m: int): void {
        apply(m, m > 0 ? Date.now() + m * 60000 : 0);
        keep();
    }

    function apply(m: int, u: real): void {
        minutes = m;
        until = u;
        // only a number of minutes runs out: restarted for -1 (until off)
        // the timer ran once and put it off again a second later
        if (m > 0)
            arm();
        else
            expiry.stop();
    }

    // the expiry, for the time left (or the longest wait): set now, as
    // Date.now() is no binding's to follow
    function arm(): void {
        expiry.interval = Math.min(longest, Math.max(1000, until - Date.now()));
        expiry.restart();
    }

    // into the file (a side effect of keep awake: never refused, and no
    // toast says it was)
    function keep(): void {
        owed = !(store.canWrite() && store.save({
                minutes: minutes,
                until: until
            }));
    }

    // what the file holds, at the start (or mended after it couldn't be
    // read): taken in the same login, off in a new one or once its time
    // is up. Off is written back when the file said on, so the next
    // start reads off too, and so is an `until` cut to its minutes, so the
    // next start doesn't give them all again.
    function restore(v: var): void {
        const m = Math.round(Number(v?.minutes) || 0);
        const u = Number(v?.until) || 0;
        const now = Date.now();
        if (Login.restarted && m < 0)
            apply(-1, 0);
        else if (Login.restarted && m > 0 && u > now && u <= now + m * 60000)
            apply(m, u);
        else if (Login.restarted && m > 0 && u > now) {
            // no more than it was set for (a clock put back)
            apply(m, now + m * 60000);
            keep();
        } else if (m !== 0 || minutes !== 0)
            set(0);
    }

    function label(m: int): string {
        return m === 0 ? "Off" : m < 0 ? "∞" : m < 60 ? m + "m" : (m / 60) + "h";
    }

    // what's left, e.g. "1:24 left" (h:mm) or "12m left"
    function remaining(now: real): string {
        if (minutes === 0)
            return "Off";
        if (minutes < 0)
            return "Until off";
        const left = Math.max(0, Math.ceil((until - now) / 60000));
        return left >= 60 ? Math.floor(left / 60) + ":" + String(left % 60).padStart(2, "0") + " left" : left + "m left";
    }

    // (its interval set by arm())
    Timer {
        id: expiry

        onTriggered: if (root.minutes <= 0)
            return
        else if (Date.now() >= root.until - 500)
            root.set(0)
        else
            root.arm()
    }

    StateFile {
        id: store

        name: "keep-awake.json"
        tag: "keep-awake"
        follow: false
        // a choice made before it was read, or while it couldn't be, is
        // written now; else what it holds is taken
        onTaken: (value, outside) => {
            if (root.owed)
                root.keep();
            else
                root.restore(value);
        }
    }

    IpcHandler {
        target: "keepAwake"

        // hold off the idle timeouts for that many minutes; -1 until turned
        // off, 0 off
        function set(minutes: int): void {
            root.set(minutes);
        }
        // let them run again (as set 0)
        function off(): void {
            root.set(0);
        }
    }
}
