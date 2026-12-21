// components/TouchSwipe.qml
import QtQuick
import qs.config

// A one-finger stroke on a touchscreen, watched without taking the touch:
// whatever lies under it (a slot's click, a list's flick, a key) still
// gets the touch as it would, and the mouse never comes here at all. Lay
// it over what it watches, after it, so it sees the touch first.
// `swiped` fires on lifting the finger after a stroke at least `distance`
// long and mostly along `direction` (any way at all for "any"); `tapped`
// after a short one that hardly moved.
// (Two fingers and more are the gesture daemon's, through Hyprland.)
//
// Palm rejection (touch.palmRejection): a hand gripping the screen's edge
// or a thumb holding the tablet lands here too. A finger that rests still
// for `holdTime` is a grip, and counts for nothing for the rest of its
// touch: no tap when it lifts, no stroke if it then slides. Two fingers
// down on it at once, or one landing within `clusterTime` of the last,
// are a hand: none of them counts until every one has lifted. (Touches
// while the pen is near never get here: the shell's Hyprland plugin holds
// them back.)
Item {
    id: root

    // the way the stroke goes: "left", "right", "up", "down" or "any"
    property string direction: "left"
    property real distance: Tokens.s(36)
    // read as the finger lands: a stroke begun while it's false counts for
    // nothing (a list that would scroll instead, say)
    property bool armed: true
    // palm rejection, from touch.*
    property bool palm: Config.touch.palmRejection
    property int holdTime: Config.touch.holdTime
    property int clusterTime: Config.touch.clusterTime
    // a finger (or a hand) is down on it
    readonly property bool touching: count > 0
    // the touch that last ended was a grip or a hand (palm rejection), not
    // a finger meaning it: set before `touching` goes false, cleared as the
    // next touch lands. For callers that act on `touching` itself.
    property bool rejected: false

    signal swiped
    signal tapped

    // fingers down on it now
    property int count: 0
    // the fingers down are a hand: nothing counts until all have lifted
    property bool spoilt: false
    property real lastLanding: -1e9
    // how far a finger may wander and still be still (a tap, a grip)
    readonly property real slop: Tokens.s(10)

    // one per finger: sibling PointHandlers each take a different point
    component Finger: PointHandler {
        id: finger

        required property Item zone
        property real at: 0
        // counts, if it lifts clean (armed as it landed, not a grip, not
        // part of a hand)
        property bool live: false
        property bool still: true
        property bool dead: false
        property vector2d travel: Qt.vector2d(0, 0)

        acceptedDevices: PointerDevice.TouchScreen
        enabled: zone.enabled && zone.visible

        onActiveChanged: active ? zone.land(finger) : zone.lift(finger)
        onTranslationChanged: if (active)
            zone.move(finger, translation)
    }

    Finger {
        zone: root
    }
    Finger {
        zone: root
    }
    Finger {
        zone: root
    }
    Finger {
        zone: root
    }
    Finger {
        zone: root
    }

    function land(f: var): void {
        const now = Date.now();
        if (count === 0)
            rejected = false;
        f.at = now;
        f.still = true;
        f.dead = false;
        f.travel = Qt.vector2d(0, 0);
        // without palm rejection only the first finger counts, as ever
        f.live = armed && (palm || count === 0);
        if (palm && (count > 0 || now - lastLanding < clusterTime))
            spoilt = true;
        lastLanding = now;
        count++;
    }

    function move(f: var, t: vector2d): void {
        f.travel = t;
        if (!f.still || (Math.abs(t.x) < slop && Math.abs(t.y) < slop))
            return;
        f.still = false;
        // it rested before it slid: a grip
        if (palm && Date.now() - f.at >= holdTime)
            f.dead = true;
    }

    function lift(f: var): void {
        if (f.still && palm && Date.now() - f.at >= holdTime)
            f.dead = true;
        const counts = f.live && !f.dead && !spoilt;
        f.live = false;
        // the last finger up decides whether the touch was a hand
        if (count <= 1)
            rejected = palm && (f.dead || spoilt);
        count = Math.max(0, count - 1);
        if (count === 0)
            spoilt = false;
        if (counts)
            judge(f.travel);
    }

    function judge(t: vector2d): void {
        const still = Math.abs(t.x) < slop && Math.abs(t.y) < slop;
        if (direction === "any") {
            if (t.length() >= distance)
                swiped();
            else if (still)
                tapped();
            return;
        }
        const flat = direction === "left" || direction === "right";
        const along = direction === "left" ? -t.x : direction === "right" ? t.x : direction === "up" ? -t.y : t.y;
        const across = Math.abs(flat ? t.y : t.x);
        if (along >= distance && along > across * 1.5)
            swiped();
        else if (still)
            tapped();
    }
}
