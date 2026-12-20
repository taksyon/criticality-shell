// services/FrameTools.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// How the tools in the frame show themselves (border.tools):
//
//   "slots"  a lit slot for each in the frame, shining softly at rest
//   "dark"   the same slots, unlit at rest: an edge wakes its slots while
//            the pointer is against it, and a slot lights by itself only
//            when what it opens wants looking at
//   "bay"    no slots: one service bay at mid-height of the tool edge,
//            marked by two seam ticks, which puts out a rail of labelled
//            keys with their readouts (modules/bay). Only a tool that
//            wants looking at shows in the frame, as a flag at its key's
//            place
//
// "dark" and "bay" keep the frame unlit while all is well (the dark
// cockpit rule), so nothing at the edge of the screen draws the eye from
// the window being worked in.
Singleton {
    readonly property string mode: ["slots", "dark", "bay"].includes(Config.border.tools) ? Config.border.tools : "slots"
    // unlit at rest
    readonly property bool dark: mode !== "slots"
    readonly property bool bay: mode === "bay"
    // ms the pointer rests against an edge before it wakes, or the bay's
    // rail comes out
    readonly property int dwell: Math.max(0, Config.border.toolsDwell)
}
