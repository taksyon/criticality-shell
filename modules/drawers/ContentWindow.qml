pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.config
import qs.services
import qs.components
import qs.modules.bar
import qs.modules.popouts
import qs.modules.dashboard

// One full-screen, click-through layer per screen. It draws the frame, the
// bar, the popouts and the dashboard; the input mask covers only the bar, an
// open popout, the dashboard and the strip of top frame that lowers it.
PanelWindow {
    id: win

    property bool barEnabled: true

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    // Real fullscreen (mode 2) hides the frame and bar; a maximized window
    // (mode 1) keeps them. Hyprland says only that the workspace has a
    // fullscreen window, so read the mode off its windows; if that isn't
    // known yet, assume real fullscreen.
    readonly property int fullscreenMode: {
        const ws = monitor?.activeWorkspace;
        if (!ws?.hasFullscreen)
            return 0;
        const modes = (ws.toplevels?.values ?? []).map(t => t.lastIpcObject?.fullscreen ?? 0);
        const mode = Math.max(0, ...modes);
        return mode > 0 ? mode : 2;
    }
    readonly property bool fullscreen: fullscreenMode === 2
    readonly property int thickness: fullscreen ? 0 : Config.border.thickness

    // the bar is either pinned open, or tucked into the frame until hovered
    readonly property bool persistent: Config.bar.persistent && !ShellState.barHidden
    readonly property bool barOpen: barEnabled && !fullscreen && (persistent || barHover.hovered || popouts.isOpen)
    property real barReveal: barOpen ? 1 : 0
    readonly property real barWidth: fullscreen ? 0 : thickness + (Tokens.bar.width - thickness) * barReveal

    // The space reserved for the frame and bar stays put through fullscreen.
    // A fullscreen window ignores it anyway, and Hyprland doesn't re-tile
    // the windows already there when it comes back: dropping it for
    // fullscreen left them stretched behind the bar afterwards, until the
    // workspace was switched.
    readonly property int exclusiveLeft: barEnabled && persistent ? Tokens.bar.width : Config.border.thickness
    readonly property int exclusiveOther: Config.border.thickness

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    WlrLayershell.namespace: "criticality-shell"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: popouts.pinned || dash.pinned ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    mask: Region {
        item: barArea

        Region {
            item: popouts.hitbox
        }
        Region {
            item: dash.hitbox
        }
        Region {
            item: dash.trigger
        }
    }

    Behavior on barReveal {
        Anim { duration: Tokens.anim.spatial }
    }

    // a click anywhere else closes a pinned popout (session, tray menu) or
    // raises a pinned dashboard
    HyprlandFocusGrab {
        active: popouts.pinned || dash.pinned
        windows: [win]
        onCleared: {
            popouts.close();
            dash.close();
        }
    }

    Connections {
        target: ShellState

        function onOpenRequested(name: string): void {
            if (Hypr.focusedMonitor === win.monitor || !Hypr.available) {
                dash.close();
                popouts.openPinned(name, bar.anchorFor(name));
            }
        }

        function onCloseRequested(): void {
            popouts.close();
        }

        function onDashboardRequested(tab: int, toggle: bool): void {
            if (Hypr.focusedMonitor !== win.monitor && Hypr.available) {
                dash.close();
                return;
            }
            popouts.close();
            if (toggle)
                dash.toggle(tab);
            else
                dash.open(tab, true);
        }

        function onDashboardCloseRequested(): void {
            dash.close();
        }

        function onDashboardStepRequested(step: int): void {
            if (dash.isOpen)
                dash.step(step);
        }
    }

    Frame {
        anchors.fill: parent
        visible: !win.fullscreen
        leftEdge: win.barWidth
        thickness: win.thickness
    }

    Item {
        id: barArea

        width: win.barWidth
        height: parent.height
        clip: true

        HoverHandler {
            id: barHover
        }

        Bar {
            id: bar

            x: win.barWidth - width
            width: Tokens.bar.width
            height: parent.height
            screen: win.screen
            monitor: win.monitor
            popouts: popouts
            opacity: win.barReveal
            visible: win.barReveal > 0
        }
    }

    Popouts {
        id: popouts

        anchors.fill: parent
        barWidth: win.barWidth
        thickness: Math.max(win.thickness, 6)
        screen: win.screen
        barHovered: barHover.hovered
    }

    Dashboard {
        id: dash

        anchors.fill: parent
        leftEdge: win.barWidth
        thickness: win.thickness
        available: Config.dashboard.enabled && !win.fullscreen
    }

    Shortcut {
        enabled: popouts.pinned
        sequence: "Escape"
        onActivated: popouts.close()
    }
}
