// components/Lift.qml
import QtQuick
import Quickshell
import qs.config

// Something on the bar that flashes or ticks, drawn in a small window of
// its own while it does.
//
// The frame, bar and drawers are one screen-sized window, and Qt redraws
// all of a window when anything in it changes; the compositor then puts
// the whole screen together again. A lamp flashing in the bar would do
// that twice a second. So while `active` (and the bar is out and still),
// `face` is drawn by an AmbientWindow laid over this item's place, and the
// frame window holds no copy of it at all: a hidden one would still have
// the window redrawn as it changed. Otherwise the frame window draws it,
// here, as it would anything else.
//
// `face` is drawn at this item's size, and this item takes the face's
// implicit size. It must hold what it shows and nothing that takes input:
// the small window lets the pointer through to the frame window under it,
// where the thing's own mouse areas stay.
Item {
    id: root

    property bool active: false
    required property Component face
    // room round it, for a glow that reaches past its edge
    property real pad: 0

    readonly property var win: QsWindow.window
    // (not while the bar is carried: the bar, and the copy of it that
    // follows the pointer, move)
    readonly property bool steady: active && visible && !!win && (win.barReveal ?? 1) === 1 && (win.frameReveal ?? 1) === 1 && !(win.barLifted ?? false)
    // this item's corner on the screen, found once the bar has settled
    property point origin
    property bool placed: false
    readonly property bool afloat: steady && placed
    // the small window is on the screen: until then the frame draws it
    readonly property bool up: afloat && !!lifted.item && lifted.item.backingWindowVisible
    readonly property Item shown: up ? lifted.item.faceItem : still.item

    // the face's own size, kept across the moment neither copy is there
    readonly property real faceWidth: shown?.implicitWidth ?? -1
    readonly property real faceHeight: shown?.implicitHeight ?? -1
    property real keptWidth: 0
    property real keptHeight: 0

    onFaceWidthChanged: if (faceWidth >= 0)
        keptWidth = faceWidth
    onFaceHeightChanged: if (faceHeight >= 0)
        keptHeight = faceHeight
    implicitWidth: keptWidth
    implicitHeight: keptHeight

    function place(): void {
        if (!steady)
            return;
        const p = mapToItem(null, 0, 0);
        const moved = p.x !== origin.x || p.y !== origin.y;
        if (moved)
            origin = Qt.point(p.x, p.y);
        // moved from under its small window (the bar put on another edge
        // as it stands, sliding in there; a lamp fitted above): the frame
        // draws it until it has held still, then a new small window comes
        // up there. Moved by its margins, the old one could stay where it
        // was, or not show at all, and the face with it.
        if (moved && placed) {
            placed = false;
            settle.restart();
            return;
        }
        placed = true;
    }

    onSteadyChanged: {
        if (steady)
            Qt.callLater(place);
        else
            placed = false;
    }
    Component.onCompleted: Qt.callLater(place)

    Timer {
        id: settle

        interval: 300
        onTriggered: root.place()
    }

    // The bar's entries can move it (a lamp fitted above, say): read through
    // every item it lies in, so that this looks again as any of them moves,
    // and a moment after, as a bar laid out again can move it there and back.
    readonly property point lying: {
        if (!afloat)
            return Qt.point(0, 0);
        for (let i = root; i; i = i.parent) {
            i.x;
            i.y;
        }
        return mapToItem(null, 0, 0);
    }
    onLyingChanged: if (afloat && !look.running)
        look.start()
    Timer {
        id: look

        interval: 250
        onTriggered: root.place()
    }

    Loader {
        id: still

        anchors.fill: parent
        active: !root.up
        sourceComponent: root.face
    }

    LazyLoader {
        id: lifted

        active: root.afloat

        AmbientWindow {
            id: pane

            readonly property Item faceItem: live.item
            // (kept on the screen)
            readonly property real left: Math.max(0, Math.floor(root.origin.x - root.pad))
            readonly property real top: Math.max(0, Math.floor(root.origin.y - root.pad))

            over: root.win
            rect: Qt.rect(left, top, Math.ceil(root.origin.x + root.width + root.pad) - left, Math.ceil(root.origin.y + root.height + root.pad) - top)

            Loader {
                id: live

                x: root.origin.x - pane.left
                y: root.origin.y - pane.top
                width: root.width
                height: root.height
                sourceComponent: root.face
            }
        }
    }
}
