// services/KeepAwake.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Keep awake: holds off the idle timeouts (dimming, locking, sleeping) for
// a while or until turned off. The content windows carry a Wayland idle
// inhibitor bound to `active`; hypridle honours those. Lid and power-key
// actions are logind's and still apply.
//   criticality-shell ipc call keepAwake set 60   (minutes; 0 off, -1 until off)
Singleton {
    id: root

    // minutes chosen: 0 off, -1 until turned off
    property int minutes: 0
    property real until: 0
    readonly property bool active: minutes !== 0
    // the choices the control panel offers, in minutes
    readonly property var choices: [0, 30, 60, 120, 240, -1]

    function set(m: int): void {
        minutes = m;
        until = m > 0 ? Date.now() + m * 60000 : 0;
        // only a number of minutes runs out: restarted for -1 (until off)
        // the timer ran once and put it off again a second later
        if (m > 0)
            expiry.restart();
        else
            expiry.stop();
    }

    function label(m: int): string {
        return m === 0 ? "OFF" : m < 0 ? "∞" : m < 60 ? m + "M" : (m / 60) + "H";
    }

    // what's left, e.g. "1:24" (h:mm) or "12M"
    function remaining(now: real): string {
        if (minutes === 0)
            return "OFF";
        if (minutes < 0)
            return "UNTIL OFF";
        const left = Math.max(0, Math.ceil((until - now) / 60000));
        return left >= 60 ? Math.floor(left / 60) + ":" + String(left % 60).padStart(2, "0") + " LEFT" : left + "M LEFT";
    }

    Timer {
        id: expiry

        interval: Math.max(1000, root.until - Date.now())
        onTriggered: if (root.minutes <= 0)
            return;
        else if (Date.now() >= root.until - 500)
            root.set(0);
        else
            restart();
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
