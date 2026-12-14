pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The auxiliary console: a machined plate lowered out of the top of the
// frame, holding four pages behind a selector (dashboard, media,
// performance, weather). Touch the top edge above it to bring it down;
// opened over IPC or the global shortcut it stays down ("pinned") and takes
// the keyboard: 1-4 or arrows switch pages, Escape raises it again. The lock
// key in its top-left corner keeps it down however it was opened: moving
// away, clicking elsewhere and Escape leave it be, and it lets go of the
// keyboard so the windows below can be used. Its toggle shortcut still
// raises it (and unlocks it).
Item {
    id: root

    required property real leftEdge
    required property real thickness
    property bool available: true

    property bool isOpen: false
    property bool pinned: false
    property bool locked: false
    property int tab: 0

    readonly property alias hitbox: clipper
    readonly property alias trigger: trigger
    readonly property real gusset: Math.max(8, Config.border.rounding)
    readonly property real gap: 14
    readonly property real centreX: Math.round(leftEdge + (width - leftEdge - thickness) / 2)

    // 0 up in the frame .. 1 fully down; driven by `stroke`, never bound
    property real reveal: 0
    property real bodyWidth: board.implicitWidth + gap * 2
    property real bodyHeight: board.implicitHeight + gap * 2

    function open(page: int, pin: bool): void {
        closeTimer.stop();
        if (page >= 0)
            tab = page;
        isOpen = true;
        if (pin) {
            pinned = true;
            keys.forceActiveFocus();
        }
        Weather.touch();
    }

    // `force`: close even when locked (its own shortcut, IPC, fullscreen)
    function close(force) {
        if (locked && !force)
            return;
        closeTimer.stop();
        locked = false;
        pinned = false;
        isOpen = false;
    }

    function setLocked(on: bool): void {
        locked = on;
        if (on)
            open(-1, false);
        else if (!pinned && !plateHover.hovered)
            closeTimer.restart();
    }

    // next/previous page, wrapping round
    function step(by: int): void {
        const n = ShellState.dashboardTabs.length;
        tab = ((tab + by) % n + n) % n;
    }

    function toggle(page: int): void {
        if (isOpen && (page < 0 || page === tab))
            close(true);
        else
            open(page, true);
    }

    onAvailableChanged: if (!available)
        close(true)

    // It locks open and locks shut: the same stroke both ways, catching just
    // short of the end and snapping in with a knock (Tokens.anim.strokes.lock).
    onIsOpenChanged: drive()

    property real knockProgress: -1
    property bool knocked: false

    function drive(): void {
        const m = Tokens.anim.strokes.lock;
        stroke.stop();
        stroke.from = reveal;
        stroke.to = isOpen ? 1 : 0;
        const distance = Math.abs(stroke.to - stroke.from);
        stroke.duration = Math.max(60, m.duration * distance);
        stroke.easing.bezierCurve = m.curve;
        // the knock pushes back against the way it was going
        knock.amount = isOpen ? m.amount : -m.amount;
        knockProgress = distance > 0.2 ? m.knockAt : -1;
        knocked = false;
        stroke.start();
    }

    function checkKnock(): void {
        if (knocked || knockProgress < 0 || stroke.to === stroke.from)
            return;
        const progress = (reveal - stroke.from) / (stroke.to - stroke.from);
        if (progress >= knockProgress - 0.002) {
            knocked = true;
            knock.restart();
        }
    }

    NumberAnimation {
        id: stroke

        target: root
        property: "reveal"
        easing.type: Easing.BezierSpline
        onFinished: root.checkKnock()
    }
    onRevealChanged: if (stroke.running)
        checkKnock()
    Behavior on bodyWidth {
        enabled: root.reveal > 0.99
        Anim {}
    }
    Behavior on bodyHeight {
        enabled: root.reveal > 0.99
        Anim {}
    }

    Recoil {
        id: knock

        target: kick
        axis: "y"
        amount: 3
    }

    Timer {
        id: closeTimer

        interval: 300
        onTriggered: if (!root.pinned && !root.locked && !triggerHover.hovered && !plateHover.hovered)
            root.isOpen = false
    }

    // the strip of frame above the plate that brings it down. Once it's
    // down the strip runs the plate's whole width, so the pointer can run
    // along the edge to the corners (the lock key) without it going up.
    Item {
        id: trigger

        x: root.centreX - width / 2
        y: 0
        // zero-sized when off, so the input mask lets the top edge through
        width: !visible ? 0 : root.isOpen ? root.bodyWidth + root.gusset * 2 : Math.max(240, root.bodyWidth * 0.5)
        height: visible ? Math.max(4, root.thickness) : 0
        visible: root.available && Config.dashboard.showOnHover

        HoverHandler {
            id: triggerHover

            onHoveredChanged: {
                if (hovered)
                    root.open(-1, false);
                else if (!root.pinned)
                    closeTimer.restart();
            }
        }
    }

    Item {
        id: clipper

        x: root.centreX - root.bodyWidth / 2 - root.gusset - 1
        y: root.thickness - 1
        width: root.bodyWidth + root.gusset * 2 + 2
        height: (root.bodyHeight + 2) * Math.min(1, root.reveal)
        clip: true
        visible: root.reveal > 0

        HoverHandler {
            id: plateHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!root.pinned)
                    closeTimer.restart();
            }
        }

        Item {
            id: drawer

            x: 1
            y: 1 - root.bodyHeight * (1 - Math.min(1, root.reveal))
            width: root.bodyWidth + root.gusset * 2
            height: root.bodyHeight

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it
            Rectangle {
                y: -1
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            // and keeps the frame's own row the frame's colour while the
            // plate moves: its knock at the end stop would otherwise push
            // the plate's edge into the frame for an instant (a grey strip)
            Rectangle {
                z: 10
                y: -drawer.y - kick.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            MachinedPlate {
                edge: "top"
                along: root.bodyWidth
                out: root.bodyHeight
                gusset: root.gusset
                cutStart: 26
                cutEnd: 12
                notchAt: 0.22
                accent: Colours.hazard
            }

            Board {
                id: board

                x: root.gusset + root.gap
                y: root.gap
                tab: root.tab
                locked: root.locked
                active: root.reveal > 0
                onTabRequested: t => root.tab = t
                onLockRequested: on => root.setLocked(on)
            }

            // A two-finger horizontal swipe on the touchpad (or a tilt wheel)
            // turns the page: fingers to the left for the next one. It
            // arrives as horizontal scrolling; this sits on top, takes only
            // that, and lets every other wheel and click through. One page
            // per swipe: the swipe has to stop before it can turn another.
            // It turns after dashboard.swipeDistance px of scrolling.
            MouseArea {
                id: swipe

                property real travel: 0
                property bool spent: false

                anchors.fill: parent
                acceptedButtons: Qt.NoButton

                onWheel: w => {
                    if (Math.abs(w.angleDelta.x) <= Math.abs(w.angleDelta.y)) {
                        w.accepted = false;
                        return;
                    }
                    swipeRest.restart();
                    if (spent)
                        return;
                    const d = w.pixelDelta.x !== 0 ? w.pixelDelta.x : w.angleDelta.x;
                    // which way the fingers went. Under Hyprland the event
                    // doesn't say whether scrolling is "natural", so this
                    // reads it as natural (the touchpad default): a negative
                    // delta is the fingers going left.
                    const left = d < 0;
                    travel += left ? Math.abs(d) : -Math.abs(d);
                    if (Math.abs(travel) >= Math.max(5, Config.dashboard.swipeDistance)) {
                        // a swipe stops at the first and last page
                        root.tab = Math.max(0, Math.min(ShellState.dashboardTabs.length - 1, root.tab + (travel > 0 ? 1 : -1)));
                        spent = true;
                    }
                }

                Timer {
                    id: swipeRest

                    interval: 220
                    onTriggered: {
                        swipe.travel = 0;
                        swipe.spent = false;
                    }
                }
            }
        }
    }

    Item {
        id: keys

        focus: root.pinned
        Keys.onPressed: event => {
            const n = ShellState.dashboardTabs.length;
            if (event.key === Qt.Key_Escape)
                root.close(false);
            else if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab)
                root.step(1);
            else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab)
                root.step(-1);
            else if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + n)
                root.tab = event.key - Qt.Key_1;
            else
                return;
            event.accepted = true;
        }
    }

    // keep the weather fresh while it's on show
    Timer {
        interval: 60000
        repeat: true
        running: root.isOpen
        onTriggered: Weather.touch()
    }
}
