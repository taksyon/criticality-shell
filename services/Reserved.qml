// services/Reserved.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// The screen edges the frame and the bar keep clear of windows. Where
// Hyprland runs a Lua config it is asked to reserve them itself, as part
// of each monitor's rule: the reservation is then the compositor's, not
// this process's, so it stays through a restart of the shell and the
// windows are never resized for one (see hypr/restart.sh). Anywhere else,
// invisible layer surfaces hold the edges (modules/drawers/Exclusions.qml)
// and go when the shell does.
//
// A reload of Hyprland's config starts its Lua afresh. What is reserved is
// kept in $XDG_RUNTIME_DIR/criticality-edges (the shell's pid, then a
// "name left top right bottom" line a screen) so criticality.lua can put
// it back as the config loads; without that module it is put back from
// here a moment after the reload.
Singleton {
    id: root

    // Whether Hyprland takes Lua is asked of it here: Hyprland.usingLua
    // isn't known as the shell starts and doesn't say when it is. Until
    // the answer is in (decided) nothing holds the edges, so that a start
    // doesn't put up the layer surfaces only to take them down again.
    readonly property bool hyprland: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    property bool compositor: false
    property bool decided: !hyprland
    // screen name -> [left, top, right, bottom]
    property var zones: ({})
    readonly property string path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-edges"

    function set(name: string, edges: var): void {
        const now = zones[name];
        if (now && now.join() === edges.join())
            return;
        zones[name] = edges.slice();
        settle.restart();
    }

    // a screen that has gone: nothing to give back (and nothing is given
    // back when the shell itself goes, which is the point)
    function forget(name: string): void {
        delete zones[name];
    }

    function apply(): void {
        if (!compositor)
            return;
        const names = Object.keys(zones);
        file.setText(Quickshell.processId + "\n" + names.map(n => n + " " + zones[n].join(" ")).join("\n") + "\n");
        if (names.length === 0)
            return;
        Quickshell.execDetached(["hyprctl", "eval", names.map(n => {
                const z = zones[n];
                return `hl.monitor({ output = "${n}", reserved = { left = ${z[0]}, top = ${z[1]}, right = ${z[2]}, bottom = ${z[3]} } })`;
            }).join("; ")]);
    }

    // one change at a time: a bar being switched on moves two edges
    Timer {
        id: settle

        interval: 60
        onTriggered: root.apply()
    }

    Process {
        running: root.hyprland
        command: ["hyprctl", "eval", "local criticality = 1"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.compositor = text.trim() === "ok";
                root.decided = true;
            }
        }
    }

    FileView {
        id: file

        path: root.path
        printErrors: false
        blockLoading: true
    }

    Connections {
        target: Hyprland
        enabled: root.compositor

        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "configreloaded")
                settle.restart();
        }
    }
}
