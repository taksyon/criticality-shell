// modules/drawers/WheelAway.qml
import QtQuick

// The wheel's half of a click away: under every plate of the frame, a
// wheel beside them all while the frame holds its focus grab (the
// launcher out, a pinned popout) does what a click there does
// (`away`). Hyprland sends the frame every wheel tick while it holds the
// grab, wherever the pointer is, and only a press ends the grab: without
// this, the wheel over an app window did nothing while the launcher was
// out. A plate that takes the wheel gets it first (this lies under them
// all); a tick over one of the input mask's regions that nothing took is
// let be, as before. It takes the wheel only: no press, no hover, no
// cursor of its own.
//
// One touchpad stroke is many ticks, and a mouse wheel spun is many more:
// the first one beside the plates puts them away, and the rest of the
// stroke is taken and does nothing (`swallowing`, which the frame counts
// as holding the grab, so the rest still comes here and not to the window
// under the pointer, nor to a plate put out meanwhile). The stroke is over
// at its ScrollEnd, or once the ticks have stopped a moment. Its keys come
// here too, and do nothing, unless a plate still wants them.
//
// Only on the frame's own screen: Hyprland sends a wheel on another
// screen to this frame as well, but at a point outside its window, and Qt
// gives that to no item, so the wheel there leaves the plates out (a
// click there still puts them away).
MouseArea {
    id: root

    // the frame window's input mask (a Region and those inside it)
    required property var mask

    // whether a plate still wants the keyboard (the frame's wantsKeyboard)
    property bool keyboardWanted: false

    // the rest of a stroke that put the plates away is being taken
    property bool swallowing: false

    // a wheel beside every plate: the frame does what a click away does
    signal away

    // (x, y) in the window lies over the region `r` or one inside it, as
    // Quickshell makes the mask of them (the item's box, mapped to the
    // window, whether or not it is shown)
    function over(r: var, x: real, y: real): bool {
        if (!r)
            return false;
        const it = r.item;
        if (it) {
            const p = it.mapFromItem(null, x, y);
            if (p.x >= 0 && p.y >= 0 && p.x < it.width && p.y < it.height)
                return true;
        } else if (x >= r.x && y >= r.y && x < r.x + r.width && y < r.y + r.height) {
            return true;
        }
        const kids = r.regions;
        for (let i = 0; i < kids.length; i++)
            if (over(kids[i], x, y))
                return true;
        return false;
    }

    // A tick at (x, y) in the window, of a stroke in phase `phase`
    // (Qt.NoScrollPhase for a mouse wheel): whether it was taken.
    function take(x: real, y: real, phase: int): bool {
        if (swallowing) {
            if (phase === Qt.ScrollEnd)
                end();
            else
                quiet.restart();
            return true;
        }
        if (over(mask, x, y))
            return false;
        // (the end of a stroke that began elsewhere, or its echo: nothing
        // left to put away)
        if (phase === Qt.ScrollEnd)
            return true;
        // first, so the grab is held through what the plates do now
        swallowing = true;
        quiet.restart();
        away();
        // Hyprland leaves the keyboard on the frame while the grab is
        // held, so the keys of the rest of the stroke would go to the
        // plate put away (Enter launching the launcher's pick): with no
        // plate wanting them now, they come here and do nothing. (A
        // plate put out meanwhile takes the focus back as it opens.)
        if (!keyboardWanted)
            forceActiveFocus();
        return true;
    }

    function end(): void {
        quiet.stop();
        swallowing = false;
    }

    acceptedButtons: Qt.NoButton
    cursorShape: undefined
    hoverEnabled: false

    onWheel: w => {
        const p = mapToItem(null, w.x, w.y);
        w.accepted = take(p.x, p.y, w.phase);
    }

    // a mouse wheel's notches have no phases: the stroke ends when they
    // stop, and a touchpad's when its ScrollEnd never came here
    Timer {
        id: quiet

        interval: 300
        onTriggered: root.end()
    }
}
