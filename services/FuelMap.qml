// services/FuelMap.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The fuel map (modules/fuelmap): the workspaces zoomed out to a line of
// cards, as the bar's fuel cells are a line of them, to pick one from.
//
// The touchpad's four-finger swipe up brings it: Hyprland's gestures.lua
// writes the gesture's course to `path` as it goes, one line, "<id>
// <live|done> <x>": the gesture's own id, whether the fingers are still
// down, and how far they have gone across since it began (touchpad units,
// right positive). The fingers carry on left or right to run along the
// line (fuelmap.swipeDistance a workspace; left for the next, as the
// three-finger swipe goes), and letting go zooms into the workspace
// picked. Also
//
//   crit-shell ipc call fuelmap toggle | open | close
//
// opened by hand, it waits for a click, a tap, or the arrows and Enter.
Singleton {
    id: root

    readonly property bool enabled: Config.fuelmap.enabled
    property bool open: false
    // held by the fingers: the gesture goes on
    property bool steered: false
    // how far the fingers have taken it along the line since it opened,
    // in workspaces (positive: on to the next)
    property real drift: 0

    // the fingers lifted: go to the workspace picked (`landing` until the
    // map is put away, for a map not up yet to see)
    signal landed
    property bool landing: false

    readonly property string path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-fuelmap"
    // what the file said last: it is read again on any change, and its
    // first reading is an old gesture's
    property string last: ""
    property bool primed: false

    function toggle(): void {
        if (open)
            close();
        else
            show();
    }

    function show(): void {
        if (!enabled)
            return;
        steered = false;
        landing = false;
        drift = 0;
        open = true;
    }

    function close(): void {
        open = false;
        steered = false;
        landing = false;
        drift = 0;
    }

    function take(text: string): void {
        const line = text.trim();
        if (!line || line === last)
            return;
        last = line;
        if (!primed) {
            primed = true;
            return;
        }
        const m = line.match(/^(\S+)\s+(live|done)\s+(-?[\d.]+)/);
        if (!m || !enabled)
            return;
        const across = -Number(m[3]) / Math.max(20, Config.fuelmap.swipeDistance);
        if (m[2] === "live") {
            if (!open || !steered) {
                landing = false;
                steered = true;
                open = true;
            }
            drift = across;
            return;
        }
        // let go: a swipe too quick to have been read while it went opens
        // and lands at once
        drift = across;
        steered = false;
        landing = true;
        open = true;
        landed();
    }

    FileView {
        path: root.path
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.take(text())
        onLoadFailed: root.primed = true
    }

    IpcHandler {
        target: "fuelmap"

        function toggle(): void {
            root.toggle();
        }
        function open(): void {
            root.show();
        }
        function close(): void {
            root.close();
        }
    }
}
