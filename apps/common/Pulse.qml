// apps/common/Pulse.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// The clock of the ambient motion in an app process, in place of
// services/Pulse.qml: the core's rings in a window's header (CoreView) at
// the same rate. No battery is drawn here, so UPower is not asked, and the
// tick stops while the window is hidden.
Singleton {
    id: root

    property real time: 0
    readonly property int cap: Math.max(0, Math.min(60, Config.appearance.ambientFps))
    readonly property int floor: 5
    readonly property int fps: cap <= floor ? cap : Math.min(cap, Math.max(floor, 2 * Math.ceil(cap * Plant.activity / 2)))
    readonly property bool running: fps > 0 && Tokens.anim.speed > 0
    // what steps on the tick now (each reader counts itself)
    property int users: 0
    readonly property bool ticking: running && users > 0 && CoreLink.shown

    readonly property double start: Date.now()

    Timer {
        interval: Math.round(1000 / Math.max(1, root.fps))
        repeat: true
        running: root.ticking
        onTriggered: root.time = (Date.now() - root.start) / 1000
    }
}
