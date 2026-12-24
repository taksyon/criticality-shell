// components/AmbientWindow.qml
import QtQuick
import Quickshell
import Quickshell.Wayland

// A small window laid over the frame window, for something that never
// stops moving (the bar's core).
//
// The frame, bar and drawers are one screen-sized window, and Qt redraws
// all of a window when anything in it changes; the compositor then puts
// the whole screen together again. A part that moves all the time, drawn
// here instead, has only these few pixels redrawn.
//
// `rect` is where it goes, in the screen's coordinates (the frame window's
// own, as that fills the screen); what it shows is placed inside from 0,0.
// It sits on the frame window's layer and takes no input: the pointer goes
// through to whatever is under it there. Within a layer the compositor
// stacks surfaces in the order they came up, so this one waits for the
// frame window (`over`) to be up, and comes up again after it if that one
// ever does: otherwise it could end up underneath, behind the frame.
PanelWindow {
    id: root

    property rect rect
    // the frame window this lies over
    property var over: null
    // Its layer's name, which Hyprland's layer rules go by
    // (hypr/criticality.lua). "criticality-ambient" fades in with the
    // frame, as the bar's core comes up. One made while the frame is
    // already up, to take over something it shows (the dashboard's core),
    // is "criticality-core", which comes up at once: a fade would show
    // what it takes over dim for a moment.
    property string namespace: "criticality-ambient"

    screen: over?.screen ?? null
    visible: over?.backingWindowVisible ?? false
    color: "transparent"
    mask: Region {}
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        top: true
    }
    margins.left: Math.round(rect.x)
    margins.top: Math.round(rect.y)
    implicitWidth: Math.max(1, Math.round(rect.width))
    implicitHeight: Math.max(1, Math.round(rect.height))

    WlrLayershell.namespace: root.namespace
    WlrLayershell.layer: WlrLayer.Top
}
