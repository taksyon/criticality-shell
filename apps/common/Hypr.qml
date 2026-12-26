// apps/common/Hypr.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

// Hyprland as an app process needs it, in place of services/Hypr.qml: its
// own window, and nothing sent. What the shell has set in Hyprland (the
// blur, the borders, the plugin's options, the tiling) is the core's.
// No window shapes: an app drawn as a cut-corner plate stays a rectangle.
Singleton {
    readonly property bool available: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    readonly property bool shapeLoaded: false
    readonly property int shapeRound: 0

    function ours(pid: var): bool {
        return pid === Quickshell.processId;
    }
    function shellToplevel(title: string): HyprlandToplevel {
        if (!available)
            return null;
        return Hyprland.toplevels.values.find(t => t.title === title && ours(t.lastIpcObject?.pid ?? Quickshell.processId)) ?? null;
    }
    function setPlateShape(address: string, spec: string): void {
    }
    function clearPlateShape(address: string): void {
    }
}
