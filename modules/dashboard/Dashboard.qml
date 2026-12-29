// modules/dashboard/Dashboard.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.popouts

// The auxiliary console: a machined plate lowered out of the top of the
// frame, holding six pages behind a selector (dashboard, media,
// performance, weather, operator, simulator). Touch the top edge above it to bring it down;
// opened over IPC or the global shortcut it stays down ("pinned") and takes
// the keyboard: 1-6 or arrows switch pages, Escape raises it again, as does
// a second click on the key of the page already up. The lock key in its
// top-left corner keeps it down however it was opened: moving
// away, clicking elsewhere and Escape leave it be, and it lets go of the
// keyboard so the windows below can be used. Its toggle shortcut still
// raises it (and unlocks it).
//
// A terminal tray ejects from under the plate (TerminalTray), from the key
// at the right of the selector: a plate of its own, as the fuel channels'
// tray is to the core monitor. Out, it has the keyboard, Escape included,
// so the dashboard is raised by its shortcut or a click elsewhere; the tray
// goes back in with it. Its session is kept for the next time.
Item {
    id: root

    required property real leftEdge
    required property real thickness
    // Under a top bar it comes down out of the bar's pocket (the window's,
    // see Frame): centred on it (`centreAt`, which holds with the bar
    // tucked away too), its hover strip up in the top
    // frame there, `triggerLift` above the bar's inner edge the plate
    // drops from, and no wider than the pocket's floor (`triggerRoom`).
    // With no pocket there (`stripless`) only the shortcut and a finger
    // bring it down.
    property real centreAt: -1
    property real triggerLift: 0
    property real triggerRoom: -1
    property bool stripless: false
    // no hover strip for now (the bar is being carried, or a tucked one is
    // on its way out of the frame or back)
    property bool quiet: false
    property bool available: true

    property bool isOpen: false
    property bool pinned: false
    property bool locked: false
    property int tab: 0

    // the terminal tray: out, and holding the keyboard (a locked plate
    // lets go of it on a click elsewhere, and takes it back on a click in
    // the terminal)
    property bool termOpen: false
    property bool termFocus: false
    // loaded since it was first out, with its session
    property bool termLoaded: false
    readonly property bool termAvailable: Config.terminal.enabled && available
    readonly property bool wantsKeyboard: (pinned && !locked) || (termOpen && termFocus)
    // the tray goes once the plate is all the way down, and is heard then
    // (on the plate's way up it goes with it, under the plate's own sound).
    // Once out it stays: the plate dips a hair short of its stop again
    // before the last step home.
    property bool termOut: false
    function seatTerm(): void {
        termOut = termOpen && (termOut || reveal > 0.99);
    }
    onTermOpenChanged: seatTerm()
    onTermOutChanged: if (isOpen)
        Sounds.move(termOut ? "tray-out" : "tray-in")
    // how far the tray is out from under the plate
    property real trayShown: termOut ? trayPlate.height : 0

    // the fuel channels' tray: out of the plate's right edge, off the
    // performance page's key, while that page is up
    property bool channelsOpen: false
    property real channelsShown: channelsOpen && tab === 2 && reveal > 0.99 ? chanPlate.width : 0
    onChannelsOpenChanged: if (isOpen)
        Sounds.move(channelsOpen ? "tray-out" : "tray-in")

    readonly property alias hitbox: clipper
    readonly property alias trayHitbox: trayClip
    readonly property alias channelsHitbox: chanClip
    readonly property alias trigger: trigger
    readonly property bool triggerHovered: triggerHover.hovered
    readonly property real gusset: Math.max(Tokens.s(8), Tokens.border.rounding)
    readonly property real gap: Tokens.s(14)
    // by itself, the middle of the screen, as the launcher is (and clear of
    // the bar on a screen too narrow for that)
    readonly property real homeX: Math.round(Math.max(Math.min(centreAt >= 0 ? centreAt : width / 2, width - thickness - bodyWidth / 2 - gusset - Tokens.s(8)), leftEdge + bodyWidth / 2 + gusset + Tokens.s(8)))
    // as far left and right as its middle can be dragged: clear of the
    // frame's cut corners, unless its own place is not
    readonly property real endGap: PlateSizes.endGap(width - leftEdge - thickness - bodyWidth - gusset * 2, Tokens.s(8))
    readonly property real leastX: Math.min(homeX, leftEdge + bodyWidth / 2 + gusset + endGap)
    readonly property real mostX: Math.max(homeX, width - thickness - bodyWidth / 2 - gusset - endGap)
    // where the operator dragged it along the frame, if they did (the
    // frame's mover, through its `placing`; kept in PlateSizes)
    readonly property real restX: PlateSizes.place("dashboard", "x", leastX, mostX, homeX)
    // with the fuel channels' tray out, dragged so far right that the tray
    // has no room beside it, it makes way
    readonly property real trayMostX: channelsShown > chanClip.rim ? width - thickness - Tokens.s(10) - (channelsShown - chanClip.rim) - bodyWidth / 2 : mostX
    readonly property real centreX: PlateSizes.placed("dashboard", "x") ? Math.round(Math.max(leastX, Math.min(restX, trayMostX))) : restX
    // its hover strip goes with it along the frame; in a bar's pocket it
    // stays there
    readonly property real slotCentre: triggerRoom >= 0 ? homeX : restX
    // dragged clear of that pocket: the pointer has further to go to it
    readonly property bool apart: Math.abs(restX - slotCentre) > bodyWidth / 2
    readonly property var placing: {
        const half = bodyWidth / 2 + gusset + 1;
        return {
            axis: "x",
            edge: "top",
            at: centreX - half,
            from: leastX - half,
            to: mostX - half,
            most: Math.max(leastX, Math.min(mostX, trayMostX)) - half,
            home: homeX - half
        };
    }

    // 0 up in the frame .. 1 fully down; driven by `stroke`, never bound
    property real reveal: 0
    property real bodyWidth: board.implicitWidth + gap * 2
    property real bodyHeight: board.implicitHeight + gap * 2

    function open(page: int, pin: bool): void {
        closeTimer.stop();
        if (page >= 0)
            tab = page;
        isOpen = true;
        Stacking.raise("dashboard");
        if (pin) {
            pinned = true;
            if (termOpen && termFocus)
                tray.item?.grabKeys();
            else
                keys.forceActiveFocus();
        }
        Weather.touch();
    }

    // The tray out, with the keyboard. It pins the plate (the pointer can
    // leave), unless the lock already holds it.
    function openTerm(): void {
        if (!termAvailable)
            return;
        closeTimer.stop();
        termLoaded = true;
        isOpen = true;
        Stacking.raise("dashboard");
        termOpen = true;
        focusTerm();
        tray.item?.start();
    }

    function closeTerm(): void {
        termOpen = false;
        termFocus = false;
    }

    function toggleTerm(): void {
        if (termOpen)
            closeTerm();
        else
            openTerm();
    }

    function focusTerm(): void {
        if (!termOpen)
            return;
        if (!locked)
            pinned = true;
        termFocus = true;
        tray.item?.grabKeys();
    }

    onTermFocusChanged: if (!termFocus)
        keys.forceActiveFocus()
    onTermAvailableChanged: if (!termAvailable)
        closeTerm()

    // `force`: close even when locked (its own shortcut, IPC, fullscreen)
    function close(force) {
        if (locked && !force) {
            termFocus = false;
            return;
        }
        closeTimer.stop();
        locked = false;
        pinned = false;
        isOpen = false;
    }

    function setLocked(on: bool): void {
        locked = on;
        if (on)
            open(-1, false);
        else if (!pinned && !plateHover.hovered && !trayHover.hovered)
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

    onTabChanged: {
        if (isOpen)
            Sounds.play("tab");
        if (tab !== 2)
            channelsOpen = false;
    }

    onAvailableChanged: if (!available)
        close(true)

    // It is run down out of the top frame on a motorised rail and back up
    // into it (Tokens.anim.strokes.drop and .lift, the rail curves): even
    // speed-up, one speed, braked to a hair short of the bottom stop, then
    // one quick last step home, where it locks (`lock` flashes). Going back
    // up the motor takes hold first (a faint flash) and brakes it in.
    onIsOpenChanged: {
        if (!isOpen) {
            closeTerm();
            channelsOpen = false;
        }
        drive();
    }

    function drive(): void {
        const m = isOpen ? Tokens.anim.strokes.drop : Tokens.anim.strokes.lift;
        stroke.stop();
        stroke.from = reveal;
        stroke.to = isOpen ? 1 : 0;
        stroke.duration = Math.max(60, m.duration * Math.abs(stroke.to - stroke.from));
        stroke.easing.bezierCurve = m.curve;
        // only a whole stroke locks with a flash, as only it sounds
        stroke.locked = Math.abs(stroke.to - stroke.from) <= 0.5;
        // the rail's run down and its lock (or its run back up): cut to a
        // whole stroke, so a reversal is silent
        if (Math.abs(stroke.to - stroke.from) > 0.5) {
            Sounds.stop(isOpen ? "lift" : "drop");
            Sounds.move(isOpen ? "drop" : "lift");
            if (!isOpen)
                lock.release();
        }
        stroke.start();
    }

    // the lock, as the last step puts it home
    onRevealChanged: {
        seatTerm();
        if (stroke.running && isOpen && !stroke.locked && reveal >= 0.998) {
            stroke.locked = true;
            lock.hit();
        }
    }

    NumberAnimation {
        id: stroke

        property bool locked: false

        target: root
        property: "reveal"
        easing.type: Easing.BezierSpline
        onFinished: {
            // stowed: the next time down it shows its first page again
            if (!root.isOpen && root.reveal === 0)
                root.tab = 0;
        }
    }
    Behavior on bodyWidth {
        enabled: root.reveal > 0.99
        Anim {}
    }
    Behavior on bodyHeight {
        enabled: root.reveal > 0.99
        Anim {}
    }
    Behavior on channelsShown {
        Anim {
            duration: Tokens.anim.normal
        }
    }
    Behavior on trayShown {
        Anim {
            duration: Tokens.anim.normal
        }
    }

    Timer {
        id: closeTimer

        interval: root.apart ? 900 : 300
        onTriggered: if (!root.pinned && !root.locked && !triggerHover.hovered && !plateHover.hovered && !trayHover.hovered && !chanHover.hovered && PlateSizes.held !== "dashboard")
            root.isOpen = false
    }
    // brought down by the pointer and moved: let go of out of it, it goes
    // as if the pointer had just left
    Connections {
        target: PlateSizes

        function onHeldChanged(): void {
            if (PlateSizes.held === "" && root.isOpen && !root.pinned)
                closeTimer.restart();
        }
    }

    // the strip of frame above the plate that brings it down. Once it's
    // down the strip runs the plate's whole width, so the pointer can run
    // along the edge to the corners (the lock key) without it going up
    // (out of a bar's pocket: as wide as the pocket, and down to the plate
    // over the bar that has closed the pocket).
    Item {
        id: trigger

        readonly property real most: root.triggerRoom >= 0 ? root.triggerRoom : Number.POSITIVE_INFINITY

        x: root.slotCentre - width / 2
        y: -root.triggerLift
        // zero-sized when off, so the input mask lets the top edge through
        width: !visible ? 0 : Math.min(most, root.isOpen ? root.bodyWidth + root.gusset * 2 : Math.max(Tokens.s(240), root.bodyWidth * 0.5))
        height: visible ? Math.max(Tokens.s(4), root.thickness) + (root.isOpen ? root.triggerLift : 0) : 0
        visible: root.available && Config.dashboard.showOnHover && !root.stripless && !root.quiet

        HoverHandler {
            id: triggerHover

            onHoveredChanged: {
                if (hovered) {
                    root.open(-1, false);
                } else if (!root.pinned) {
                    closeTimer.restart();
                }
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

            // hides the frame's hairline where the plate joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                y: -1
                width: parent.width
                height: 1.5
                color: Colours.frame
            }
            // and keeps the frame's own row the frame's colour while the
            // plate moves, so its edge never shows in the frame as a strip
            // (only over an opaque frame: on a see-through one it would
            // darken that row for good)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                y: -drawer.y
                width: parent.width
                height: 1
                color: Colours.frame
            }

            MachinedPlate {
                id: slab

                edge: "top"
                along: root.bodyWidth
                out: root.bodyHeight
                gusset: root.gusset
                cutStart: Tokens.s(26)
                cutEnd: Tokens.s(12)
                notchAt: 0.22
                accent: Colours.hazard
                relief: Tokens.s(6)
            }

            Board {
                id: board

                x: root.gusset + root.gap
                y: root.gap
                tab: root.tab
                locked: root.locked
                active: root.reveal > 0
                down: root.isOpen && root.reveal > 0
                terminal: root.termAvailable
                termOpen: root.termOpen
                onTabRequested: t => root.tab = t
                // as a click elsewhere does: the lock still holds it down
                onCloseRequested: root.close(false)
                onLockRequested: on => root.setLocked(on)
                onTermRequested: root.toggleTerm()
                channelsOpen: root.channelsOpen
                onChannelsRequested: root.channelsOpen = !root.channelsOpen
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
                cursorShape: undefined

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

            RailLock {
                id: lock

                x: root.gusset
                width: root.bodyWidth
                height: root.bodyHeight
                plate: slab
                tone: Colours.hazard
                fade: drawer
            }
        }
    }

    // The terminal tray: a plate of its own that ejects from under the
    // dashboard's, braced into its lower edge the way the dashboard is
    // braced into the frame. Clipped from just inside that edge: it comes
    // out over the rim, so the two plates overlap there.
    Item {
        id: trayClip

        readonly property real rim: Tokens.s(8)

        // under the middle of the plate; a tray wider than it is kept on
        // the screen where the plate was dragged to an end
        x: PlateSizes.placed("dashboard", "x") ? Math.max(root.leftEdge, Math.min(root.width - root.thickness - width, root.centreX - width / 2)) : root.centreX - width / 2
        y: clipper.y + clipper.height - 1 - rim
        width: trayPlate.width
        height: root.trayShown
        clip: true
        visible: root.trayShown > 0

        HoverHandler {
            id: trayHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!root.pinned)
                    closeTimer.restart();
            }
        }

        MachinedPlate {
            id: trayPlate

            // (never past the stop: a rebound would pull it off the plate)
            y: Math.min(0, root.trayShown - height)
            edge: "top"
            gusset: Tokens.s(10)
            cutStart: Tokens.s(14)
            cutEnd: Tokens.s(8)
            notchAt: 0.8
            along: (tray.item?.implicitWidth ?? Tokens.s(600)) + Tokens.s(18) * 2
            out: (tray.item?.implicitHeight ?? Tokens.s(280)) + trayClip.rim + Tokens.s(14) + Tokens.s(18)
            accent: Colours.coolant

            Loader {
                id: tray

                x: trayPlate.gusset + Tokens.s(18)
                y: trayClip.rim + Tokens.s(14)
                active: root.termLoaded && Config.terminal.enabled

                sourceComponent: TerminalTray {
                    focused: root.termOpen && root.termFocus
                    // what's left of the screen under the dashboard
                    maxHeight: root.height - root.thickness - root.bodyHeight - Tokens.s(14) - Tokens.s(18) - Tokens.s(28)
                    onPressed: root.focusTerm()
                    onEnded: root.closeTerm()
                }
            }
        }
    }

    // The fuel channels' tray: a plate of its own that ejects from the
    // dashboard's right edge, level with the top of the page, braced into
    // that edge the way the core monitor's tray once was into its panel.
    // Clipped from just inside the edge: it comes out over the rim.
    Item {
        id: chanClip

        readonly property real rim: Tokens.s(8)

        // (from the plate's own edge, not its gussets', which brace it
        // into the frame higher up)
        x: clipper.x + 1 + root.gusset + root.bodyWidth - rim
        y: clipper.y + 1 + board.y + board.pagesY - Tokens.s(10)
        width: root.channelsShown
        height: chanPlate.height
        clip: true
        visible: root.channelsShown > 0

        HoverHandler {
            id: chanHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!root.pinned)
                    closeTimer.restart();
            }
        }

        MachinedPlate {
            id: chanPlate

            // (never past the stop)
            x: Math.min(0, root.channelsShown - width)
            edge: "left"
            gusset: Tokens.s(10)
            cutStart: Tokens.s(14)
            cutEnd: Tokens.s(8)
            along: chanLoader.height + Tokens.s(14) * 2
            // as wide as there's room for between the plate and the
            // screen's edge (the list gives way: names elide, rods shorten),
            // by where the plate rests, not where it makes way to for this
            out: Math.max(Tokens.s(300), Math.min(Tokens.s(452), root.width - (root.restX + root.bodyWidth / 2) - root.thickness - Tokens.s(10))) + chanClip.rim
            accent: Colours.coolant

            // only while it's out: the list holds timers and hover state
            Loader {
                id: chanLoader

                x: Tokens.s(18) + chanClip.rim
                y: chanPlate.gusset + Tokens.s(14)
                width: chanPlate.width - x - Tokens.s(16)
                height: item?.implicitHeight ?? Tokens.s(300)
                active: root.channelsOpen || root.channelsShown > 0

                sourceComponent: ChannelsList {}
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
