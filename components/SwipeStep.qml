// components/SwipeStep.qml
import QtQuick
import qs.config
import qs.services

// Two fingers across the touchpad over something that steps (a month): one
// step a swipe however long it runs, the way the fingers go as a page
// would be pushed: to the left for the next, to the right for the one
// before. It steps once the fingers have come far enough, and then not
// again until they have lifted. What the fingers do first decides: a
// scroll up or down stays the wheel's, however it wanders. A mouse wheel,
// a tilt wheel with it, is never a swipe.
//
// Laid over what it steps, it passes on all but a swipe: the presses, and
// every wheel that is not one (as modules/files/SwipeNav.qml, which shows
// where it leads and goes as the fingers lift).
MouseArea {
    id: root

    property bool on: true
    // in one of the shell's windows, where Hyprland scales the touchpad by
    // another factor than on the frame (services/Scroll.qml)
    property bool inWindow: false
    // how far the fingers have to come, in px of the touchpad's own (some
    // one and a half centimetres)
    property real enough: 60
    // their way so far: right and down are more than 0
    property real across: 0
    property real along: 0
    // 0 not yet known, 1 a swipe, 2 a swipe done or given up (swallowed
    // to its end), -1 not ours
    property int owns: -1

    // 1 for the next (the fingers went left), -1 for the one before
    signal stepped(int by)

    function rest(): void {
        owns = -1;
        quiet.stop();
    }
    function moved(x: real, y: real): void {
        // the fingers' way, whichever way the scrolling is set to go, and
        // with Hyprland's factor and scroll.speed taken back out
        const k = Scroll.gain(inWindow) / Math.max(0.1, Config.scroll.speed) / 12;
        const turn = Scroll.natural ? k : -k;
        across += x * turn;
        along += y * turn;
        const ax = Math.abs(across), ay = Math.abs(along);
        if (owns === 0) {
            if (ay > 8 && ay * 2 > ax)
                owns = -1;
            else if (ax > 14)
                owns = 1;
        } else if (owns === 1 && ay > 40 && ay > ax) {
            // (it turned into something else on the way)
            owns = 2;
        }
        if (owns === 1 && ax >= enough) {
            owns = 2;
            stepped(across > 0 ? -1 : 1);
        }
    }

    acceptedButtons: Qt.NoButton
    cursorShape: undefined
    visible: on
    onOnChanged: rest()
    onWheel: w => {
        w.accepted = false;
        if (w.phase === Qt.ScrollBegin) {
            across = 0;
            along = 0;
            owns = 0;
            quiet.restart();
        } else if (w.phase === Qt.ScrollUpdate && owns >= 0 && !(w.modifiers & Qt.ControlModifier)) {
            quiet.restart();
            moved(w.angleDelta.x, w.angleDelta.y);
            w.accepted = owns > 0;
        } else if (w.phase === Qt.ScrollEnd && owns >= 0) {
            w.accepted = owns > 0;
            rest();
        }
    }
    // the fingers' lifting never heard of (the pointer went off the window)
    Timer {
        id: quiet

        interval: 2000
        onTriggered: root.rest()
    }
}
