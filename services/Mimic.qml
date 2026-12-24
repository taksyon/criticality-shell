// services/Mimic.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// The MIMIC PANEL's state: whether the workspace overview is up. The
// overview itself (modules/mimic) is only made while it is, so nothing is
// captured or watched while it is shut.
//   crit-shell ipc call mimic toggle | open | close
Singleton {
    id: root

    property bool open: false
    onOpenChanged: Sounds.move(open ? "panel-out" : "panel-in")

    function toggle(): void {
        open = !open;
    }

    // move a window ("address:0x...") to a workspace (a number, or
    // "special:name") and stay where we are
    function move(target: string, ws: string): void {
        if (!target || !ws)
            return;
        Hypr.dispatch(Hyprland.usingLua ? `hl.dsp.window.move({ window = ${Hypr.lua(target)}, workspace = ${Hypr.lua(ws)}, follow = false })` : `movetoworkspacesilent ${ws},${target}`);
        refresh.restart();
    }

    // positions and workspaces only move in lastIpcObject on a refresh
    Timer {
        id: refresh

        interval: 120
        onTriggered: Hyprland.refreshToplevels()
    }

    IpcHandler {
        target: "mimic"

        // the mimic panel: every workspace at once
        function toggle(): void {
            root.toggle();
        }
        function open(): void {
            root.open = true;
        }
        function close(): void {
            root.open = false;
        }
    }

    // bind with hl.dsp.global("criticality:mimic")
    GlobalShortcut {
        appid: "criticality"
        name: "mimic"
        description: "Show or hide every workspace (the mimic panel)"
        onPressed: root.toggle()
    }
}
