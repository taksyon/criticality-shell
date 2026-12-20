// components/TouchSwipe.qml
import QtQuick
import qs.config

// A one-finger stroke on a touchscreen, watched without taking the touch:
// whatever lies under it (a slot's click, a list's flick, a key) still
// gets the touch as it would, and the mouse never comes here at all. Lay
// it over what it watches, after it, so it sees the touch first.
// `swiped` fires on lifting the finger after a stroke at least `distance`
// long and mostly along `direction` (any way at all for "any"); `tapped`
// after one that hardly moved.
// (Two fingers and more are the gesture daemon's, through Hyprland.)
Item {
    id: root

    // the way the stroke goes: "left", "right", "up", "down" or "any"
    property string direction: "left"
    property real distance: Tokens.s(36)
    // read as the finger lands: a stroke begun while it's false counts for
    // nothing (a list that would scroll instead, say)
    property bool armed: true
    // a finger is down on it
    readonly property bool touching: watch.active

    signal swiped
    signal tapped

    property bool live: false
    property vector2d travel: Qt.vector2d(0, 0)

    PointHandler {
        id: watch

        acceptedDevices: PointerDevice.TouchScreen
        enabled: root.enabled && root.visible

        onTranslationChanged: if (active)
            root.travel = translation
        onActiveChanged: {
            if (active) {
                root.live = root.armed;
                root.travel = Qt.vector2d(0, 0);
                return;
            }
            if (!root.live)
                return;
            root.live = false;
            const t = root.travel;
            if (root.direction === "any") {
                if (t.length() >= root.distance)
                    root.swiped();
                else if (Math.abs(t.x) < Tokens.s(10) && Math.abs(t.y) < Tokens.s(10))
                    root.tapped();
                return;
            }
            const flat = root.direction === "left" || root.direction === "right";
            const along = root.direction === "left" ? -t.x : root.direction === "right" ? t.x : root.direction === "up" ? -t.y : t.y;
            const across = Math.abs(flat ? t.y : t.x);
            if (along >= root.distance && along > across * 1.5)
                root.swiped();
            else if (Math.abs(t.x) < Tokens.s(10) && Math.abs(t.y) < Tokens.s(10))
                root.tapped();
        }
    }
}
