// services/Brightness.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The screens' brightness: the backlight, or a desktop's monitors.
// The backlight is read from /sys/class/backlight. Its brightness file is
// watched, so a change from anywhere (keys, a gesture, the idle dimmer,
// wluma) shows up in the level. Only the shell's own changes (the keys'
// shortcuts, `brightness` over IPC, a rod or slider) bring the level
// panel out (`asked`): one from outside, wluma's above all, is quiet.
// Changes go through brightnessctl, which asks logind, so the shell needs
// no write access to sysfs. On a machine with no backlight the monitors
// that take DDC/CI stand in for it (Displays has them, and writes to
// them): one level for all, a step moves each from where it is. With a
// backlight they are left alone: each has its own in the displays window.
Singleton {
    id: root

    property list<string> devices: []
    readonly property string device: Config.osd.backlight && devices.includes(Config.osd.backlight) ? Config.osd.backlight : (devices[0] ?? "")
    readonly property string dir: device ? "/sys/class/backlight/" + device : ""

    property real max: 0
    property real raw: 0
    readonly property bool backlit: device !== ""
    // each monitor's level, 0..1, where they stand in
    readonly property list<real> monitors: backlit ? [] : Displays.ddcNames.map(n => Displays.ddc[n]).filter(d => !!d).map(d => d.value / d.max)
    readonly property bool available: max > 0 && (backlit || monitors.length > 0)
    readonly property real value: available ? Math.max(0, Math.min(1, raw / max)) : 0

    readonly property real step: 0.05

    // set as a share of the maximum (0..1); never quite off
    function set(v: real): void {
        look();
        if (!available)
            return;
        ask();
        v = Math.max(0.01, Math.min(1, v));
        if (!backlit) {
            for (const n of Displays.ddcNames)
                Displays.setDdc(n, Math.max(v, 1 / (Displays.ddc[n]?.max ?? 100)));
            return;
        }
        raw = v * max; // show it now; the file catches up
        pending = Math.round(v * 100);
        coalesce.restart();
    }

    // a step of any size from where it is (`brightness set +5`)
    function stepBy(v: real): void {
        if (backlit) {
            set(value + v);
            return;
        }
        look();
        ask();
        stepMonitors(v);
    }

    // each monitor a step from where it is, one of its own units at
    // least, and never quite off
    function stepMonitors(by: real): void {
        for (const n of Displays.ddcNames) {
            const d = Displays.ddc[n];
            if (d)
                Displays.setDdc(n, Math.max(Math.min(1, d.value) / d.max, d.value / d.max + Math.sign(by) * Math.max(Math.abs(by), 1 / d.max)));
        }
    }

    onMonitorsChanged: {
        if (backlit)
            return;
        max = monitors.length > 0 ? 100 : 0;
        raw = monitors.length > 0 ? 100 * monitors.reduce((a, b) => a + b, 0) / monitors.length : 0;
    }

    function increment(): void {
        look();
        ask();
        if (!backlit) {
            stepMonitors(step);
            return;
        }
        run(["brightnessctl", "-q", "-d", device, "set", Math.round(step * 100) + "%+"]);
    }

    function decrement(): void {
        look();
        ask();
        if (!backlit) {
            stepMonitors(-step);
            return;
        }
        run(["brightnessctl", "-q", "-d", device, "set", Math.round(step * 100) + "%-"]);
    }

    function run(cmd: list<string>): void {
        if (available)
            Quickshell.execDetached(cmd);
    }

    // no backlight: ask the monitors, once, if a gauge is to show them, or
    // else at the first change asked for (Displays asks again as screens
    // come and go)
    property bool looked: false
    readonly property bool wantsMonitors: looked && !backlit && Config.osd.brightness
    onWantsMonitorsChanged: if (wantsMonitors)
        look()

    function look(): void {
        if (looked && !backlit && Displays.ddcState === "")
            Displays.probeDdc();
    }

    property int pending: -1

    // the shell asked for a change a moment ago: the change the file shows
    // next is that one. It holds a little past the ask, as the file
    // catches up, and again from each step of a held key.
    property bool asked: false

    function ask(): void {
        if (!available)
            return;
        asked = true;
        unask.restart();
    }

    Timer {
        id: unask

        interval: 1500
        onTriggered: root.asked = false
    }

    // a change nobody asked for by hand (the idle dimmer): the level panel
    // stays in while this holds. The file catches up a moment after the
    // set, so it holds a little past it.
    property bool hushed: false

    function setQuietly(v: real): void {
        hushed = true;
        unhush.restart();
        set(v);
    }

    Timer {
        id: unhush

        interval: 1500
        onTriggered: root.hushed = false
    }

    // a drag sets it many times a second: send at most one every 40 ms
    Timer {
        id: coalesce

        interval: 40
        onTriggered: {
            if (root.pending >= 0)
                root.run(["brightnessctl", "-q", "-d", root.device, "set", root.pending + "%"]);
            root.pending = -1;
        }
    }

    Process {
        running: true
        command: ["sh", "-c", "ls -1 /sys/class/backlight 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.devices = text.split("\n").map(s => s.trim()).filter(s => s.length > 0);
                root.looked = true;
            }
        }
    }

    FileView {
        path: root.dir ? root.dir + "/max_brightness" : ""
        printErrors: false
        onLoaded: root.max = parseInt(text()) || 0
    }

    FileView {
        path: root.dir ? root.dir + "/brightness" : ""
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const v = parseInt(text());
            if (!isNaN(v))
                root.raw = v;
        }
    }
}
