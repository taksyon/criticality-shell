// modules/dashboard/OverviewCore.qml
import QtQuick
import Quickshell
import qs.components

// The dashboard's core, turning in a small window of its own.
//
// (The core monitor popout carries its core the same way: `plate` names
// the plate it lies in, for coveredAt.)
//
// The dashboard is drawn in the frame window, one screen-sized surface,
// and Qt redraws all of a window when anything in it changes. A core
// turning there every display frame had the whole screen redrawn, and put
// together again, at the display's rate. So while it turns it is drawn by
// an AmbientWindow laid over its place, and only those few pixels are.
//
// That window lies over the frame window: the plate's edge cannot clip it
// and it cannot follow the plate as it moves, and whatever the frame draws
// over the dashboard would be under it. So it carries the core only while
// all of these hold:
// - `turning`: the core is to turn (the page is up, the dashboard down);
// - the core has stood still on the screen a moment (`settle`). The plate
//   dropping and coming off its stop, the pages gliding, the frame or a
//   top bar sliding, a change of layout or of scale all move it, and the
//   first frame of any of that puts it back in the frame;
// - nothing the frame draws over the dashboard lies across the window (a
//   plate raised over it, a toast, a notification, the bay's rail, the
//   carried bar: the frame's coveredAt).
// The rest of the time the frame draws it, held still. Each copy hands the
// other its angles, frame and glow as they change over, so it carries on
// where it was. The window is made as the core is to turn, at the place it
// has settled at (a window is never moved: a new one comes up where it has
// gone), and goes a while after it stops; nothing in it runs while it
// carries nothing.
Item {
    id: root

    // (the rig finds it by this)
    objectName: "dashCore"

    property bool turning: false
    // the frame's plate this lies in (its key in services/ShellPlates.qml)
    property string plate: "dashboard"
    property real activity: 0.3
    property bool scram: false

    readonly property var win: QsWindow.window
    // the glow reaches past the core (CoreView draws it 1.6 times as wide),
    // and a few px more for `snap`
    readonly property real pad: Math.ceil(width * 0.3) + 6
    // Where the core is on the screen while it is to turn, and the clip of
    // the items it lies in (the page's viewport, the plate's clipper),
    // which the window keeps inside. Read through every item it lies in, so
    // that this looks again as any of them moves.
    readonly property var place: {
        if (!turning)
            return null;
        let clip = null;
        for (let i = root; i; i = i.parent) {
            i.x;
            i.y;
            if (i.clip) {
                const c = i.mapToItem(null, 0, 0, i.width, i.height);
                clip = !clip ? c : Qt.rect(Math.max(clip.x, c.x), Math.max(clip.y, c.y), Math.max(0, Math.min(clip.x + clip.width, c.x + c.width) - Math.max(clip.x, c.x)), Math.max(0, Math.min(clip.y + clip.height, c.y + c.height) - Math.max(clip.y, c.y)));
            }
        }
        const p = mapToItem(null, 0, 0);
        return {
            x: p.x,
            y: p.y,
            width: width,
            height: height,
            clip: clip,
            dpr: win?.devicePixelRatio ?? 1
        };
    }
    // the window's rect on the screen, and the core's corner in it
    property rect frameRect
    property point corner
    // the window is made (`kept`), it is on the screen (`up`), and the
    // core has held still at its place (`placed`)
    property bool kept: false
    readonly property bool up: kept && !!lifted.item && lifted.item.backingWindowVisible
    property bool placed: false
    readonly property bool covered: turning && placed && (win?.coveredAt ? win.coveredAt(root.plate, frameRect) : true)
    readonly property bool afloat: turning && placed && up && !covered
    // the window and the copy in it, while there is one
    readonly property var pane: lifted.item ?? null
    readonly property Item liveCore: pane?.core ?? null
    property alias stillCore: still

    // The window's corner moved in to the first whole px that is also a
    // whole px of the screen's at a fractional scale (every 5 px at 1.6),
    // and its size cut to one (`by` -1). The frame window starts at 0,0
    // and is a whole number of screen px, so the core then lies at the
    // same fraction of a screen px in both and is drawn the same in both.
    // Else the compositor rounds the window's corner, or stretches it by
    // a hair to fit its size, and the core's rings come out a shade
    // different. (The few px it takes are within the pad.)
    function snap(v: real, dpr: real, by: int): real {
        for (let k = 0; k < 12; k++) {
            const d = (v + k * by) * dpr;
            if (Math.abs(d - Math.round(d)) < 0.001)
                return v + k * by;
        }
        return v;
    }

    function rectFor(p: var): rect {
        let l = Math.floor(p.x - pad);
        let t = Math.floor(p.y - pad);
        let r = Math.ceil(p.x + p.width + pad);
        let b = Math.ceil(p.y + p.height + pad);
        if (p.clip) {
            l = Math.max(l, Math.ceil(p.clip.x));
            t = Math.max(t, Math.ceil(p.clip.y));
            r = Math.min(r, Math.floor(p.clip.x + p.clip.width));
            b = Math.min(b, Math.floor(p.clip.y + p.clip.height));
        }
        l = snap(Math.max(0, l), p.dpr, 1);
        t = snap(Math.max(0, t), p.dpr, 1);
        return Qt.rect(l, t, Math.max(1, snap(r - l, p.dpr, -1)), Math.max(1, snap(b - t, p.dpr, -1)));
    }

    function same(a: rect, b: rect): bool {
        return a.x === b.x && a.y === b.y && a.width === b.width && a.height === b.height;
    }

    // Held still for `settle`'s while: a window there, made if there is
    // none, made again where the old one is somewhere else; once it is up
    // the core goes into it.
    function settled(): void {
        if (!turning || !place)
            return;
        const r = rectFor(place);
        if (kept && !same(r, frameRect)) {
            kept = false;
            settle.restart();
            return;
        }
        corner = Qt.point(place.x, place.y);
        // (a new window is shown at once, but has its first frame on the
        // screen a little later: the core goes into it a while after)
        if (!kept) {
            frameRect = r;
            kept = true;
            settle.restart();
        } else if (up) {
            placed = true;
        }
    }

    onPlaceChanged: {
        if (!place)
            return;
        if (placed && place.x === corner.x && place.y === corner.y && same(rectFor(place), frameRect))
            return;
        placed = false;
        settle.restart();
    }
    onUpChanged: if (up && !placed)
        settle.restart()
    onTurningChanged: {
        if (turning) {
            linger.stop();
        } else {
            placed = false;
            settle.stop();
            linger.restart();
        }
    }
    onAfloatChanged: {
        if (!liveCore)
            return;
        if (afloat)
            liveCore.adopt(still);
        else
            still.adopt(liveCore);
    }

    Timer {
        id: settle

        interval: 120
        onTriggered: root.settled()
    }
    // the window goes a while after the core stops, unless it turns again
    // (another page and back, the screens off and on again)
    Timer {
        id: linger

        interval: 1500
        onTriggered: root.kept = false
    }

    // in the frame: never turning (it only ever shows where the core is)
    CoreView {
        id: still

        anchors.fill: parent
        visible: !root.afloat
        running: false
        fluid: true
        activity: root.activity
        scram: root.scram
    }

    LazyLoader {
        id: lifted

        active: root.kept

        AmbientWindow {
            readonly property alias core: live

            over: root.win
            rect: root.frameRect
            // shown at once, not faded in: the core goes into it as soon
            // as it is up
            namespace: "criticality-core"

            // at the big cores' rate (see CoreView): this window is small
            CoreView {
                id: live

                x: root.corner.x - root.frameRect.x
                y: root.corner.y - root.frameRect.y
                width: root.width
                height: root.height
                visible: root.afloat
                running: root.afloat
                fluid: true
                activity: root.activity
                scram: root.scram
            }
        }
    }
}
