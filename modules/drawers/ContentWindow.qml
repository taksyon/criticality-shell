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

// One full-screen, click-through layer per screen. It draws the frame, the
// bar and the popouts; the input mask covers only the bar and an open popout.
PanelWindow {
    id: win

    property bool barEnabled: true

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property bool fullscreen: !!monitor?.activeWorkspace?.hasFullscreen
    readonly property int thickness: fullscreen ? 0 : Config.border.thickness

    // the bar is either pinned open, or tucked into the frame until hovered
    readonly property bool persistent: Config.bar.persistent && !ShellState.barHidden
    readonly property bool barOpen: barEnabled && !fullscreen && (persistent || barHover.hovered || popouts.isOpen)
    property real barReveal: barOpen ? 1 : 0
    readonly property real barWidth: fullscreen ? 0 : thickness + (Tokens.bar.width - thickness) * barReveal

    readonly property int exclusiveLeft: barEnabled && persistent && !fullscreen ? Tokens.bar.width : thickness
    readonly property int exclusiveOther: thickness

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
    WlrLayershell.keyboardFocus: popouts.pinned ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    mask: Region {
        item: barArea

        Region {
            item: popouts.hitbox
        }
    }

    Behavior on barReveal {
        Anim { duration: Tokens.anim.spatial }
    }

    // a click anywhere else closes a pinned popout (session, tray menu)
    HyprlandFocusGrab {
        active: popouts.pinned
        windows: [win]
        onCleared: popouts.close()
    }

    Connections {
        target: ShellState

        function onOpenRequested(name: string): void {
            if (Hypr.focusedMonitor === win.monitor || !Hypr.available)
                popouts.openPinned(name, bar.anchorFor(name));
        }

        function onCloseRequested(): void {
            popouts.close();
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

    Shortcut {
        enabled: popouts.pinned
        sequence: "Escape"
        onActivated: popouts.close()
    }
}
