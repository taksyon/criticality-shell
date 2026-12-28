// components/HoverFocus.qml
import QtQuick

// Focus goes with the pointer: put one in each part of an app window that can
// have the keys, and give the keys to the part on `entered`, as Hyprland does
// from window to window. It is said once each time the pointer comes in, at
// its first movement there: a part that opens under a resting pointer takes
// nothing, and keys sent on to another part by the keyboard stay there until
// the pointer goes over an edge again. A click still picks what it is on.
HoverHandler {
    id: root

    // Not while the keys must stay where they are: something half typed in
    // another part (a name, a path, a prompt), a menu or a sheet over the
    // window, a drag. Come in meanwhile, it is said when this is true again,
    // at the next movement.
    property bool when: true
    // it has been said for this visit
    property bool said: false
    property point from: Qt.point(-1, -1)

    signal entered

    // (nothing taken from what is under it: a HoverHandler that blocks would
    // keep the hover from the parts below)
    blocking: false
    onHoveredChanged: {
        said = false;
        from = point.scenePosition;
    }
    onPointChanged: {
        if (said || !hovered)
            return;
        const at = point.scenePosition;
        if (Math.abs(at.x - from.x) + Math.abs(at.y - from.y) < 1)
            return;
        if (!when) {
            from = at;
            return;
        }
        // (a button held is a drag or a selection come in from elsewhere)
        if (point.pressedButtons !== Qt.NoButton)
            return;
        said = true;
        entered();
    }
}
