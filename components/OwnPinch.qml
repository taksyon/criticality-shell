// components/OwnPinch.qml
import QtQuick
import Quickshell
import qs.services

// The touchpad's pinch for a part of an app window that zooms by itself:
// the map, the grapher's paper, a PDF's pages. Never a bare PinchHandler
// there: Qt hands a touchpad's pinch to every handler under the pointer,
// and does not stop at the first, so the window's own (AppWindow) would
// magnify the window while the part zooms. This one is known to the window
// (Zoom.pinchTaken), which leaves a pinch begun over the part alone.
// It goes in the item that zooms; `zoomed` is each step of the pinch: how
// many times larger, and about which place in that item.
PinchHandler {
    id: root

    signal zoomed(by: real, at: point)

    // `at`, a place in the window `win`, is on the part. (Also while the
    // handler is off, as with no document open: the part is still its own.)
    function covers(win: var, at: point): bool {
        const part = root.parent;
        return !!part && part.visible && part.QsWindow.window === win && part.contains(part.mapFromItem(null, at));
    }

    target: null
    // (a pinch that began beside the part, and has it under the pointer
    // only now, as the picture moved, is the window's to its end: this
    // one was never told of its beginning, so it is not active)
    onScaleChanged: delta => {
        if (active && delta > 0)
            zoomed(delta, centroid.position);
    }
    Component.onCompleted: Zoom.ownPinches = Zoom.ownPinches.concat([root])
    Component.onDestruction: Zoom.ownPinches = Zoom.ownPinches.filter(p => p !== root)
}
