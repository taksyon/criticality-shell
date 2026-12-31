// services/TouchTest.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The touch test page's state (modules/touchtest): what the gesture daemon
// last reported, what the frame's touch zones made of a finger, and
// whether the page is up. Everything here waits for the page: the
// daemon's file is watched only while it is open, the zones in the frame
// say nothing and draw nothing while it is shut, and no timer runs either
// way.
//
// The daemon makes its gestures known to Hyprland, not to the shell, so for
// this page it also writes each one to touch.gestureFile, in place, as one
// line: "<n> <kind> <fingers> <direction>", n counted up so that the same
// gesture made twice is read as two ("17 swipe 3 up", "18 tap 1 -").
//   crit-shell ipc call touchtest toggle | open | close
//   crit-shell ipc call touch gesture swipe 3 up
Singleton {
    id: root

    // the page's window is up (its entry in services/ShellApps.qml)
    property bool open: false
    readonly property bool watching: open
    readonly property string gesturePath: Config.touch.gestureFile || ((Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-gestures")
    // how many of each the page keeps
    readonly property int kept: 10

    // what the daemon reported, the latest first: { kind, fingers,
    // direction, at (ms since the epoch; 0: before the page opened), by
    // ("file" or "ipc") }
    property var gestures: []
    // what the frame's zones made of a touch, the latest first: { zone,
    // what ("tap", "stroke" or "hand": palm rejection turned it down), at }
    property var zones: []
    // the zones with a finger on them now: { name: true }
    property var held: ({})
    readonly property string heldNames: Object.keys(held).sort().join(", ")
    // the count on the daemon's last line (-1: none read yet)
    property int lastCount: -1

    onOpenChanged: if (!open) {
        gestures = [];
        zones = [];
        held = {};
        lastCount = -1;
    }

    function clear(): void {
        gestures = [];
        zones = [];
    }

    function gesture(kind: string, fingers: int, direction: string, by: string, at: real): void {
        gestures = [
            {
                kind: kind,
                fingers: fingers,
                direction: direction === "-" ? "" : direction,
                at: at,
                by: by
            }
        ].concat(gestures).slice(0, kept);
    }

    // the daemon's file as it stands
    function read(text: string): void {
        const parts = text.trim().split(/\s+/);
        const count = parseInt(parts[0]);
        // (empty for a moment while it is rewritten in place, and one
        // write can be read twice)
        if (parts.length < 4 || isNaN(count) || count === lastCount)
            return;
        // the line that was there as the page opened: made some time before
        const before = lastCount < 0 && !fresh;
        lastCount = count;
        gesture(parts[1], parseInt(parts[2]) || 0, parts[3], "file", before ? 0 : Date.now());
    }
    // the file has changed since the page opened: what is read is new
    property bool fresh: false

    // a zone of the frame (modules/drawers/ContentWindow.qml) on a touch
    function zoneEvent(zone: string, what: string): void {
        if (!watching)
            return;
        zones = [
            {
                zone: zone,
                what: what,
                at: Date.now()
            }
        ].concat(zones).slice(0, kept);
    }
    function zoneHeld(zone: string, on: bool): void {
        if (!watching || (held[zone] === true) === on)
            return;
        const all = Object.assign({}, held);
        if (on)
            all[zone] = true;
        else
            delete all[zone];
        held = all;
    }

    FileView {
        path: root.watching ? root.gesturePath : ""
        watchChanges: true
        printErrors: false
        onPathChanged: root.fresh = false
        onFileChanged: {
            root.fresh = true;
            reload();
        }
        onLoaded: root.read(text())
    }

    IpcHandler {
        target: "touch"

        // <kind> <fingers> <direction> a gesture was made (swipe 3 up, pinch
        // 4 in, tap 1 -), for the touch test page: from a daemon that does
        // not write touch.gestureFile, or to try the page. Nothing while
        // the page is shut
        function gesture(kind: string, fingers: int, direction: string): void {
            if (root.watching)
                root.gesture(kind, fingers, direction, "ipc", Date.now());
        }
        // what the touch test page shows, as JSON
        function state(): string {
            return JSON.stringify({
                open: root.open,
                gestureFile: root.gesturePath,
                gestures: root.gestures,
                zones: root.zones,
                held: Object.keys(root.held)
            });
        }
    }
}
