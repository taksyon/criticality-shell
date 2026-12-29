// components/OverlayWindow.qml
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// A window laid over a whole screen, the bar and the frame with it (the
// window switcher, the cheatsheet, the password plate): on the overlay
// layer, over every edge kept clear of windows, and see-through where
// nothing is drawn.
//
// It comes up on the screen Hyprland has the focus on; one that belongs on
// each screen, or on one of its own choosing, sets `screen`.
//
// Each says for itself, where it is used, what is its own:
//   WlrLayershell.namespace      its layer's name, for Hyprland's rules
//   WlrLayershell.keyboardFocus  whether it takes the keys (unset, it
//                                takes none)
//   mask                         where it takes the pointer (unset, all
//                                over)
PanelWindow {
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
}
