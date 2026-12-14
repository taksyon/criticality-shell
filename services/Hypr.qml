pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Hyprland state and dispatchers. Hyprland 0.57+ with a Lua config takes Lua
// dispatch expressions (hl.dsp.*); older / hyprlang configs take the classic
// "workspace 3" form. Quickshell tells us which via Hyprland.usingLua.
Singleton {
    id: root

    readonly property bool available: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    readonly property var workspaces: Hyprland.workspaces
    readonly property var monitors: Hyprland.monitors
    readonly property HyprlandMonitor focusedMonitor: Hyprland.focusedMonitor
    readonly property HyprlandWorkspace focusedWorkspace: Hyprland.focusedWorkspace
    readonly property HyprlandToplevel activeToplevel: {
        const t = Hyprland.activeToplevel;
        // Hyprland keeps reporting the last window after its workspace empties
        if (!t || (focusedWorkspace && t.workspace !== focusedWorkspace && !isSpecial(t.workspace)))
            return null;
        return t;
    }

    // keyboard layout, short form ("US", "DE", ...)
    property string kbLayout: ""
    property string kbLayoutFull: ""

    function lua(s: string): string {
        return `"${String(s).replace(/\\/g, "\\\\").replace(/"/g, "\\\"")}"`;
    }

    function dispatch(request: string): void {
        Hyprland.dispatch(request);
    }

    function focusWorkspace(ws: var): void {
        if (Hyprland.usingLua)
            dispatch(`hl.dsp.focus({ workspace = ${lua(ws)} })`);
        else
            dispatch(`workspace ${ws}`);
    }

    function toggleSpecial(name: string): void {
        const n = trimSpecial(name);
        if (Hyprland.usingLua)
            dispatch(`hl.dsp.workspace.toggle_special(${lua(n)})`);
        else
            dispatch(`togglespecialworkspace ${n}`);
    }

    function isSpecial(ws: HyprlandWorkspace): bool {
        return !!ws && (ws.id < 0 || ws.name.startsWith("special:"));
    }

    function trimSpecial(name: string): string {
        return String(name).replace(/^special:/, "");
    }

    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        return Hyprland.monitorFor(screen);
    }

    function specialWorkspaceFor(mon: HyprlandMonitor): HyprlandWorkspace {
        const name = mon?.lastIpcObject?.specialWorkspace?.name;
        if (!name)
            return null;
        return workspaces.values.find(w => w.name === name) ?? null;
    }

    function workspaceById(id: int): HyprlandWorkspace {
        return workspaces.values.find(w => w.id === id) ?? null;
    }

    function shortLayout(full: string): string {
        // "English (US)" -> US, "German" -> DE-ish fallback: first two letters
        const m = full.match(/\(([A-Za-z]{2,3})\)/);
        if (m)
            return m[1].toUpperCase();
        return full.slice(0, 2).toUpperCase();
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n === "activelayout") {
                const layout = event.data.split(",").slice(1).join(",");
                root.kbLayoutFull = layout;
                root.kbLayout = root.shortLayout(layout);
                return;
            }
            if (n.endsWith("v2"))
                return;
            // Quickshell tracks most state itself, but special workspaces and
            // some window moves only show up in a fresh query
            if (["activespecial", "focusedmon", "moveworkspace"].includes(n)) {
                Hyprland.refreshMonitors();
                Hyprland.refreshWorkspaces();
            } else if (["openwindow", "closewindow", "movewindow", "fullscreen"].includes(n)) {
                // (fullscreen: to learn which kind, from the window's mode)
                Hyprland.refreshToplevels();
                Hyprland.refreshWorkspaces();
            } else if (n === "configreloaded") {
                devices.running = true;
            }
        }
    }

    // initial keyboard layout
    Process {
        id: devices

        running: root.available
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const kbs = JSON.parse(text).keyboards ?? [];
                    const kb = kbs.find(k => k.main) ?? kbs[0];
                    if (kb) {
                        root.kbLayoutFull = kb.active_keymap;
                        root.kbLayout = root.shortLayout(kb.active_keymap);
                    }
                } catch (e) {}
            }
        }
    }
}
