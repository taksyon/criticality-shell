// components/Coast.qml
import QtQuick
import Quickshell
import qs.config
import qs.services

// Two-finger touchpad scrolling for a Flickable (a ListView, a GridView, a
// TableView): put one inside it, `Coast { target: list }`. It moves out of
// the content to lie over it, as a child of the view itself, and takes the
// fingers' scrolling before the view can; a mouse wheel, and whatever it
// doesn't take, goes on as before (to the content, then the view).
//
// The fingers move the list as far as they travel times Scroll.gain(): the
// factor Hyprland scaled the scroll by, divided back out, and scroll.speed
// (services/Scroll.qml). When they lift it coasts on, as fast as they were
// going and slowing to a stop, like a flicked list (scroll.coast); fingers
// back on the pad catch it. Fast fingers move it further than they travel,
// and more with each flick that follows another the same way
// (scroll.accel, Scroll.boost), so a long list is crossed in a few flicks
// and still read line by line with slow ones.
//
// A finger scroll comes as ScrollBegin, the moves (ScrollUpdate), then
// ScrollEnd. Each one is decided at its first move: of the views under the
// fingers (this one, and any inside it), the innermost that can go that
// way takes the whole of it. If none can, it is passed on: sideways to a
// notification's swipe, say, or up to a view round this one. But a scroll
// along this view's own way, which it can't take only because it is at
// its end, is kept and does nothing: passed on, it reached the view's own
// wheel handling, which threw a list at its bottom back to the top.
MouseArea {
    id: root

    required property Flickable target

    // the shell's own windows get a factor of their own from Hyprland
    readonly property bool inWindow: {
        const w = QsWindow.window;
        return !!w && w.exclusiveZone === undefined;
    }
    readonly property real gain: Scroll.gain(inWindow)

    // A view that does something of its own with a mouse wheel (a row of
    // tabs that steps sideways, say): a function given each notch's
    // WheelEvent, true when it took it. Left null, a mouse wheel goes on
    // to the views as before. (The view itself takes a wheel it can't
    // use and does nothing with it: a handler behind it never hears one.)
    property var mouseWheel: null

    // this gesture: undecided, ours, or passed on; and the view it moves
    property int owns: 0 // 0 undecided, 1 ours, -1 not ours, 2 held at an end
    property Flickable active: null
    // recent movement: {t, x, y} in px of content as it was moved, and
    // {rx, ry} as the fingers went, before Scroll.boost
    property var samples: []
    // flicks in a row the same way before this one; when the last lifted
    // (0: it was no flick) and which way it went (1 down, 2 right, minus
    // for the other way)
    property int streak: 0
    property real liftAt: 0
    property int liftWay: 0
    // px/s of content while coasting; 0 at rest
    property real vx: 0
    property real vy: 0
    // the last event, to know its echo
    property string lastSig: ""
    property real lastAt: 0
    property bool lastTaken: true

    acceptedButtons: Qt.NoButton
    cursorShape: undefined
    // over the content (z 0), so the view itself never sees the fingers
    // (under it, at a negative z, it would be under the view too)
    z: 1
    anchors.fill: parent

    Component.onCompleted: parent = target

    function stop(): void {
        vx = 0;
        vy = 0;
        samples = [];
    }

    // a Flickable, by what it has
    function isFlick(it: var): bool {
        return !!it && it.contentItem !== undefined && it.flickableDirection !== undefined && it.contentY !== undefined;
    }

    // could `f` move by (dx, dy)
    function canMove(f: var, dx: real, dy: real): bool {
        if (!f.interactive || !f.visible)
            return false;
        const top = f.originY, bottom = top + Math.max(0, f.contentHeight - f.height);
        const left = f.originX, right = left + Math.max(0, f.contentWidth - f.width);
        if (Math.abs(dy) >= Math.abs(dx))
            return f.flickableDirection !== Flickable.HorizontalFlick && bottom > top && (dy < 0 ? f.contentY > top + 0.5 : f.contentY < bottom - 0.5);
        return f.flickableDirection !== Flickable.VerticalFlick && right > left && (dx < 0 ? f.contentX > left + 0.5 : f.contentX < right - 0.5);
    }

    // does `f` scroll along the way of (dx, dy) at all (whether or not it
    // can go further)
    function runsAlong(f: var, dx: real, dy: real): bool {
        if (!f.interactive || !f.visible)
            return false;
        if (Math.abs(dy) >= Math.abs(dx))
            return f.flickableDirection !== Flickable.HorizontalFlick && f.contentHeight > f.height + 0.5;
        return f.flickableDirection !== Flickable.VerticalFlick && f.contentWidth > f.width + 0.5;
    }

    // the views under (x, y) in this one's content, innermost first, then
    // this one
    function viewsAt(x: real, y: real): var {
        const out = [];
        function walk(item: var, depth: int): void {
            if (depth > 40)
                return;
            const kids = item.children;
            for (let i = kids.length - 1; i >= 0; i--) {
                const k = kids[i];
                if (!k || !k.visible || k === root)
                    continue;
                // (an item's children can lie outside it, unless it clips)
                const p = k.mapFromItem(root, x, y);
                if (k.clip && !k.contains(p))
                    continue;
                walk(k, depth + 1);
                if (root.isFlick(k) && k.contains(p))
                    out.push(k);
            }
        }
        walk(target.contentItem, 0);
        out.push(target);
        return out;
    }

    // move `f`, held within its ends; false once it is at one
    function moveBy(f: var, dx: real, dy: real): bool {
        const top = f.originY, bottom = top + Math.max(0, f.contentHeight - f.height);
        const left = f.originX, right = left + Math.max(0, f.contentWidth - f.width);
        let moving = false;
        if (dy !== 0 && bottom > top && f.flickableDirection !== Flickable.HorizontalFlick) {
            const y = f.contentY + dy;
            f.contentY = Math.max(top, Math.min(bottom, y));
            moving = moving || (y > top && y < bottom);
        }
        if (dx !== 0 && right > left && f.flickableDirection !== Flickable.VerticalFlick) {
            const x = f.contentX + dx;
            f.contentX = Math.max(left, Math.min(right, x));
            moving = moving || (x > left && x < right);
        }
        return moving;
    }

    onWheel: w => {
        // a Ctrl-zoom, a view that is switched off: not ours
        if (!target.interactive || !target.visible || w.modifiers & Qt.ControlModifier) {
            w.accepted = false;
            return;
        }
        const now = Date.now();
        // the markers reach us twice, back to back: the second goes where
        // the first did, and does nothing
        const sig = w.phase + "," + w.angleDelta.x + "," + w.angleDelta.y;
        if (sig === lastSig && now - lastAt < 3) {
            w.accepted = lastTaken;
            return;
        }
        lastSig = sig;
        lastAt = now;
        handle(w, now);
        lastTaken = w.accepted;
    }

    function handle(w: var, now: real): void {
        switch (w.phase) {
        case Qt.ScrollBegin:
            // fingers down: they take over from a coast
            stop();
            if (inWindow && !Scroll.windowKnown)
                Scroll.probeWindow();
            owns = 0;
            return;
        case Qt.ScrollEnd:
            if (owns === 2) {
                owns = 0;
                return;
            }
            if (owns !== 1) {
                owns = 0;
                w.accepted = false;
                return;
            }
            owns = 0;
            // fingers lifted: carry on at the speed of the last tenth of a
            // second
            // (a flick with or without the coast: the next one counts it)
            liftAt = 0;
            const recent = samples.filter(s => now - s.t <= 100);
            if (recent.length >= 2) {
                const span = Math.max(0.03, (now - recent[0].t) / 1000);
                const sx = recent.reduce((a, s) => a + s.x, 0) / span;
                const sy = recent.reduce((a, s) => a + s.y, 0) / span;
                // (a boosted stroke may coast as much faster)
                const most = 5000 * Scroll.boost(Infinity, streak);
                const fx = Math.abs(sx) < 60 ? 0 : Math.max(-most, Math.min(most, sx));
                const fy = Math.abs(sy) < 60 ? 0 : Math.max(-most, Math.min(most, sy));
                if (fx !== 0 || fy !== 0)
                    liftAt = now;
                if (Config.scroll.coast) {
                    vx = fx;
                    vy = fy;
                }
            }
            samples = [];
            return;
        case Qt.ScrollUpdate:
            break;
        default:
            // a mouse wheel: the views' own scrolling, unless this view
            // has a way of its own with it
            stop();
            w.accepted = !!root.mouseWheel && root.mouseWheel(w) === true;
            return;
        }
        // (angleDelta is twelve to the pixel, and keeps the fraction that
        // pixelDelta rounds away)
        const rx = -(w.angleDelta.x !== 0 ? w.angleDelta.x / 12 : w.pixelDelta.x) * gain;
        const ry = -(w.angleDelta.y !== 0 ? w.angleDelta.y / 12 : w.pixelDelta.y) * gain;
        if (rx === 0 && ry === 0)
            return;
        if (owns === 0) {
            active = viewsAt(w.x, w.y).find(f => canMove(f, rx, ry)) ?? null;
            owns = active ? 1 : runsAlong(target, rx, ry) ? 2 : -1;
            if (owns === 1) {
                // one more flick of a row, or the first of a new one
                const way = Math.abs(ry) >= Math.abs(rx) ? Math.sign(ry) : 2 * Math.sign(rx);
                streak = liftAt > 0 && now - liftAt < Scroll.streakWindow && way === liftWay ? Math.min(4, streak + 1) : 0;
                liftWay = way;
            }
        }
        if (owns === 2)
            return;
        if (owns !== 1 || !active) {
            w.accepted = false;
            return;
        }
        vx = 0;
        vy = 0;
        // how fast the fingers are going, over the last tenth of a second,
        // is how much further than they the list goes
        const recent = samples.filter(s => now - s.t <= 100);
        const span = Math.max(0.03, recent.length ? (now - recent[0].t) / 1000 : 0);
        const boost = Scroll.boost(Math.hypot(recent.reduce((a, s) => a + s.rx, rx), recent.reduce((a, s) => a + s.ry, ry)) / span, streak);
        const dx = rx * boost, dy = ry * boost;
        samples = recent.concat([
            {
                t: now,
                x: dx,
                y: dy,
                rx: rx,
                ry: ry
            }
        ]);
        moveBy(active, dx, dy);
    }

    FrameAnimation {
        running: (root.vx !== 0 || root.vy !== 0) && !!root.active && root.active.visible
        onTriggered: {
            const dt = Math.min(frameTime, 0.05);
            const moving = root.moveBy(root.active, root.vx * dt, root.vy * dt);
            // eases off like a flicked list: about a third of the speed gone
            // every tenth of a second
            const k = Math.exp(-dt * 4);
            root.vx *= k;
            root.vy *= k;
            if (!moving || Math.abs(root.vx) + Math.abs(root.vy) < 20)
                root.stop();
        }
    }
}
