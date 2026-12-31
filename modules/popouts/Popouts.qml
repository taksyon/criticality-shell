// modules/popouts/Popouts.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.dashboard

// The popout drawer. It is driven out of the bar as a machined plate braced
// into the frame (MachinedPlate: gussets, cut corners, a keyed notch) and
// holds one control panel at a time, centred on the bar item that opened it.
// It comes in with a flicker of bad signal rather than a machine's knock:
// for the first moments of the stroke the plate steps on a coarse grid and
// throws a few artefacts in its accent, then glides home and locks on with a
// faint stutter (GlitchHit, the workspace rail's glitch turned well down,
// and down again: intensity 0.4). The panel inside strikes up like a display.
//
// Hover-opened popouts close shortly after the pointer leaves both the bar
// and the popout. Click-opened ("pinned") ones stay until dismissed: Escape,
// a click outside, or clicking their bar item again. The lock key in a
// panel's header keeps it out through all of that, without the keyboard
// (so the windows under it stay usable), until the key is pressed again,
// its bar item is clicked, another panel is opened by a click, or it is
// closed over IPC.
//
// The update panel's REBUILD and UPDATE INPUTS run in a terminal that is
// kept here (`run`), not in the panel, and lent to the panel while it is
// out: the panel goes the same ways while the command runs, the command
// goes on, and the panel shows it again when it comes back.
Item {
    id: root

    required property real barWidth
    required property real thickness
    required property ShellScreen screen
    property bool barHovered
    // the mouth of the pocket cut in a bar along the top or bottom
    // (ContentWindow), from and to along the bar; both 0 with none
    property real mouthFrom: 0
    property real mouthTo: 0
    // the bar's side (bar.side): on the right the drawer comes out leftward;
    // from a bar along the top it drops down, from one along the bottom it
    // rises up, centred on its bar item
    // (the bar of the screen it is on: bar.screens can give one its own)
    readonly property string barSide: Tokens.bar.sideOn(screen?.name ?? "")
    readonly property bool barRight: barSide === "right"
    readonly property bool horizontal: barSide === "top" || barSide === "bottom"
    readonly property bool barBottom: barSide === "bottom"
    // which way a panel's side tray (`overhang`) goes: away from a right
    // bar; from a horizontal one, toward the wider side of the screen
    readonly property bool trayLeft: horizontal ? anchorX > width / 2 : barRight

    property string current: ""
    property Item anchorItem: null
    property var payload: null // e.g. the tray item for a tray menu
    property bool pinned: false
    // held out by the panel's lock key
    property bool locked: false
    // panels that come and go with one action have no use for a lock
    // (by what the plate is showing, which it goes on showing while it
    // is put away: by `current` the lock key came up on a menu sliding in)
    readonly property bool lockable: loader.shown !== "session" && loader.shown !== "traymenu" && loader.shown !== "barmenu"

    readonly property bool isOpen: current !== ""
    // the update panel's run: its terminal (TerminalTray), null while there
    // is none. It stays here when the panel goes, in `runSlot` while it is
    // out, and is dropped when its script ends (Enter, once finished).
    property Item run: null
    readonly property Item runSlot: loader.item?.termSlot ?? null
    // the pointer is on the run's screen, out in the panel: the popout
    // stays as it does over the rest of the panel
    readonly property bool runHovered: !!run && !!runSlot && run.parent === runSlot && run.screenHovered
    // the plate, for the input mask and the frame's opening, and whatever
    // a panel ejects past it (the core monitor's tray): `overhang` in the
    // panel, a rect in its own coordinates
    readonly property alias hitbox: plateBox
    readonly property alias overhangHitbox: overhangBox
    readonly property rect overhang: loader.item?.overhang ?? Qt.rect(0, 0, 0, 0)
    // the gussets bracing the plate into the frame
    readonly property real rounding: Math.max(Tokens.s(8), Tokens.border.rounding)
    // room round the panel for the plate's bevel and bolts
    readonly property real gap: Math.max(Tokens.s(12), thickness + Tokens.s(4))

    readonly property real anchorX: {
        if (!anchorItem)
            return width / 2;
        // re-evaluate when the anchor moves (bar layout changes)
        anchorItem.x;
        anchorItem.width;
        return anchorItem.mapToItem(root, anchorItem.width / 2, 0).x;
    }
    readonly property real anchorY: {
        if (!anchorItem)
            return height / 2;
        // re-evaluate when the anchor moves (bar layout changes)
        anchorItem.y;
        anchorItem.height;
        return anchorItem.mapToItem(root, 0, anchorItem.height / 2).y;
    }

    // 0 shut .. 1 fully out; driven by `stroke`, never bound
    property real reveal: 0
    // what's drawn of it: `reveal`, but sampled on the glitch's coarse clock
    // and grid for the first moments of a move
    property real shown: 0

    onIsOpenChanged: drive()

    // the pin a click puts in says so, except one a touch puts back
    // (ContentWindow's barTouch, which pins what its finger opened)
    property bool touched: false

    // Out already, and handed another bar item or another panel: the plate
    // travels to the item, or (staying where it is) the panel in it
    // changes, and one sound says either. Run along the bar the pointer
    // passes a dozen items: all one journey, so one sound, until it has
    // rested a moment.
    property real handedAt: 0
    onAnchorItemChanged: Qt.callLater(root.handOver)

    function handOver(): void {
        // (coming out or going in, the stroke has its own sound; and only
        // a plate that is right out glides: see animatedX)
        if (!isOpen || stroke.running || reveal <= 0.99)
            return;
        const travels = Math.abs(horizontal ? bodyX - animatedX : bodyY - animatedY) > Tokens.s(8);
        if (!travels && !loader.switching)
            return;
        const now = Date.now(), journey = now - handedAt < 400;
        handedAt = now;
        if (!journey)
            Sounds.move(travels ? Sounds.pick("popout-move", "tab") : Sounds.pick("popout-swap", "tab"));
    }

    function drive(): void {
        // (SCRAM's guard, lifting or dropping with its panel)
        const spoken = anchorItem?.speaks ?? false;
        stroke.stop();
        stroke.from = reveal;
        stroke.to = isOpen ? 1 : 0;
        const distance = Math.abs(stroke.to - stroke.from);
        if (isOpen) {
            if (distance > 0.5 && !spoken)
                Sounds.move("glitch", 0.7);
            stroke.duration = Math.max(60, Tokens.anim.popout * distance * haul);
            stroke.easing.bezierCurve = Tokens.anim.popoutCurve;
        } else {
            if (distance > 0.5 && !spoken)
                Sounds.move("drawer-in", 0.8);
            stroke.duration = Math.max(60, Tokens.anim.retract * distance * haul);
            stroke.easing.bezierCurve = Tokens.anim.retractCurve;
        }
        stroke.start();
    }

    function hoverOpen(name: string, item: Item): void {
        if (pinned || locked)
            return;
        // bar.clickToOpen: hover only ever closes (a click opens)
        if (name && Config.bar.clickToOpen)
            return;
        closeTimer.stop();
        if (!name) {
            current = "";
            return;
        }
        payload = null;
        anchorItem = item;
        current = name;
        Stacking.raise("popouts");
    }

    function openPinned(name: string, item: Item, data: var): void {
        closeTimer.stop();
        if ((pinned || locked) && current === name && payload === (data ?? null)) {
            close(true);
            return;
        }
        // out already on a hover, and kept: nothing moves, the click does
        if (isOpen && !touched && current === name && payload === (data ?? null))
            Sounds.play("tick");
        locked = false;
        anchorItem = item;
        payload = data ?? null;
        current = name;
        pinned = true;
        Stacking.raise("popouts");
    }

    // `force`: close even when locked (its own bar item, IPC, fullscreen)
    function close(force = false): void {
        if (locked && !force) {
            // only the keyboard is given up
            pinned = false;
            return;
        }
        closeTimer.stop();
        locked = false;
        pinned = false;
        current = "";
    }

    function setLocked(on: bool): void {
        locked = on;
        if (on)
            closeTimer.stop();
        else if (!pinned && !popHover.hovered && !runHovered && !barHovered)
            requestClose();
    }

    // one panel hands over to another (the core monitor to its fuel
    // channels): same place, pinned or not as it was
    function swap(name: string): void {
        closeTimer.stop();
        payload = null;
        current = name;
    }

    // the update panel's REBUILD or UPDATE INPUTS: the script in a
    // terminal of the drawer's, and the popout kept, with the keyboard
    function startRun(name: string, script: string): void {
        if (run || Updates.panelRun)
            return;
        run = runComp.createObject(runPark, {
            name: name,
            arguments: ["-c", script]
        });
        Updates.panelRun = true;
        Updates.panelRunScreen = screen?.name ?? "";
        locked = false;
        pinned = true;
    }

    // its script has ended: the terminal goes, and the update panel with
    // it if it is out
    function endRun(): void {
        const term = run;
        run = null;
        Updates.panelRun = false;
        Updates.panelRunScreen = "";
        term?.destroy();
        Updates.check();
        if (current === "updates")
            close(true);
    }

    Component.onDestruction: {
        if (run) {
            Updates.panelRun = false;
            Updates.panelRunScreen = "";
        }
    }

    // the keys to the run's terminal when it is on show and the drawer
    // has the keyboard (pinned, not locked): never on a hover, which
    // leaves them where they are (the launcher's line, say)
    function keysToRun(): void {
        Qt.callLater(() => {
            if (root.run && root.runSlot && root.run.parent === root.runSlot && root.pinned && !root.locked)
                root.run.grabKeys();
        });
    }

    onPinnedChanged: keysToRun()
    onLockedChanged: keysToRun()

    function requestClose(): void {
        if (!pinned && !locked)
            closeTimer.restart();
    }

    onBarHoveredChanged: {
        if (barHovered)
            closeTimer.stop();
        else if (!popHover.hovered && !runHovered)
            requestClose();
    }

    Timer {
        id: closeTimer

        interval: 260
        onTriggered: {
            if (!root.barHovered && !popHover.hovered && !root.runHovered && !root.pinned && !root.locked)
                root.current = "";
        }
    }

    NumberAnimation {
        id: stroke

        target: root
        property: "reveal"
        easing.type: Easing.BezierSpline
        onFinished: {
            root.shown = root.reveal;
            if (root.isOpen)
                glitch.hit();
        }
    }

    onRevealChanged: if (!glitch.live)
        shown = reveal

    // the stroke, on the glitch's grid
    function sample(): void {
        const span = (horizontal ? bodyHeight : bodyWidth + ride) + 2;
        shown = Math.max(0, Math.min(1, Math.round(reveal * span / glitch.step) * glitch.step / span));
    }

    // keeps the last content's size while sliding shut
    readonly property real contentWidth: Math.max(Tokens.s(60), loader.item?.implicitWidth ?? 0)
    readonly property real contentHeight: Math.max(Tokens.s(40), loader.item?.implicitHeight ?? 0)
    // no wider than the screen between the frame's edges (a horizontal
    // bar's drawer runs along it)
    property real bodyWidth: horizontal ? Math.min(contentWidth + gap * 2, width - thickness * 2 - rounding * 2) : contentWidth + gap * 2
    // no taller than the screen between the frame's edges, or between a
    // horizontal bar and the far edge
    property real bodyHeight: Math.min(contentHeight + gap * 2, horizontal ? height - Tokens.bar.widthOn(screen?.name ?? "") - thickness - Tokens.s(4) : height - thickness * 2 - rounding * 2)

    Behavior on bodyWidth {
        enabled: root.reveal > 0.99
        Anim {
            duration: Tokens.anim.normal
        }
    }
    Behavior on bodyHeight {
        enabled: root.reveal > 0.99
        Anim {
            duration: Tokens.anim.normal
        }
    }

    readonly property real bodyY: {
        const top = thickness + rounding;
        const bottom = height - thickness - rounding - bodyHeight;
        return Math.round(Math.max(top, Math.min(bottom, anchorY - bodyHeight / 2)));
    }
    property real animatedY: bodyY

    Behavior on animatedY {
        enabled: root.reveal > 0.99
        Anim {
            duration: Tokens.anim.normal
        }
    }
    // A horizontal bar's: along it, centred on the item, or from its left
    // edge when the item asks (`popoutAlign: "start"`, the window legend;
    // `popoutLead` px further back, to the entry before it).
    // One that would come within `snap` of either end of the screen sits
    // in that corner instead (`corner`), joined to the side frame as well
    // as the bar's: flush with it, a pixel into it, and braced up (down,
    // from a top bar) along it with a gusset, as the event log is in its
    // corner.
    readonly property real anchorLeft: {
        if (!anchorItem)
            return width / 2;
        anchorItem.x;
        anchorItem.width;
        return anchorItem.mapToItem(root, -(anchorItem.popoutLead ?? 0), 0).x;
    }
    // A panel of an item beside the bar's pocket keeps to that item's side
    // of it (`beside`), gussets and all: from the pocket's mouth to the
    // screen's corner. So the pocket, with the window's name in it, keeps
    // its shape while the lamps' panels come and go. One hung from the
    // pocket itself (the window's, the bar's menu) stays where it is.
    readonly property string beside: !horizontal || !anchorItem || mouthTo <= mouthFrom ? "" : anchorX >= mouthTo ? "after" : anchorX <= mouthFrom ? "before" : ""
    // the widest a panel can be and fit there (0: as wide as it likes),
    // for one that can draw itself in
    readonly property real panelRoom: beside === "" ? 0 : Math.max(1, Math.floor((beside === "after" ? width - thickness + 1 - mouthTo : mouthFrom - thickness + 1) - rounding - gap * 2) - 1)
    readonly property real wantX: {
        const at = anchorItem?.popoutAlign === "start" ? anchorLeft : anchorX - bodyWidth / 2;
        return beside === "after" ? Math.max(at, Math.ceil(mouthTo + rounding)) : beside === "before" ? Math.min(at, Math.floor(mouthFrom - rounding - bodyWidth)) : at;
    }
    readonly property real snap: Tokens.s(120)
    readonly property string corner: !horizontal ? "" : wantX + bodyWidth > width - thickness - snap ? "right" : wantX < thickness + snap ? "left" : ""
    // the plate's lengths before and after the body (its gussets), and how
    // far a corner's brace runs along the side frame past the body
    readonly property real leadPad: corner === "left" ? 0 : rounding
    readonly property real tailPad: corner === "right" ? 0 : rounding
    readonly property real rise: corner !== "" ? rounding : 0
    readonly property real plateLength: bodyWidth + leadPad + tailPad
    readonly property real bodyX: {
        if (corner === "right")
            return width - thickness + 1 - bodyWidth;
        if (corner === "left")
            return thickness - 1;
        const left = thickness + rounding;
        const right = Math.max(left, width - thickness - rounding - bodyWidth);
        return Math.round(Math.max(left, Math.min(right, wantX)));
    }
    property real animatedX: bodyX
    // where the plate lies along the bar's edge, gussets and all, once it
    // has come to rest: the frame closes the bar's pocket over under it,
    // or draws its mouth in (ContentWindow's panelShuts)
    readonly property real alongFrom: horizontal ? bodyX - leadPad : bodyY - rounding
    readonly property real alongTo: horizontal ? bodyX + bodyWidth + tailPad : bodyY + bodyHeight + rounding

    Behavior on animatedX {
        enabled: root.reveal > 0.99
        Anim {
            duration: Tokens.anim.normal
        }
    }
    // and where it lies at this moment, gliding along a horizontal bar
    readonly property real nowFrom: animatedX - leadPad
    readonly property real nowTo: animatedX + bodyWidth + tailPad
    // What a side tray reaches past the plate, on its side. A tray that is
    // out goes in and comes out with the plate, as one piece: from a bar
    // down the side of the screen it follows the plate into the edge, so
    // there the stroke is longer by this much (`ride`, and `haul` for the
    // time it takes: not in proportion, or it would drag).
    readonly property real ride: horizontal ? 0 : trayExtra
    readonly property real haul: 1 + 0.5 * Math.min(1, ride / Math.max(1, bodyWidth))
    readonly property real trayExtra: overhang.width <= 0 ? 0 : trayLeft ? Math.max(0, -overhang.x - gap) : Math.max(0, overhang.x + overhang.width - contentWidth - gap)
    // How far a tray may stand past the plate on its side and still be on
    // the screen, inside the frame, with a little air: for a panel whose
    // tray takes what room there is (the update panel's terminal). By
    // where the plate comes to rest, so it does not change as it glides.
    readonly property real trayRoom: {
        const air = Tokens.s(12);
        if (!horizontal)
            return width - barWidth - bodyWidth - thickness - air;
        return trayLeft ? bodyX - thickness - air : width - thickness - air - (bodyX + bodyWidth);
    }

    // the visible window of the drawer; everything outside is clipped away,
    // which is what makes it look like it slides out from under the bar
    Item {
        id: plateBox

        x: root.horizontal ? clipper.x + drawer.x : root.barRight ? clipper.x + clipper.width - width : clipper.x
        y: !root.horizontal ? clipper.y : root.barBottom ? clipper.y + clipper.height - height : clipper.y
        // (a tray following the plate in is all there is by the bar in the
        // end: the frame stays open for it)
        width: root.horizontal ? root.plateLength : Math.min(root.bodyWidth + 2, clipper.width)
        height: root.horizontal ? (root.bodyHeight + root.rise + 2) * root.shown : clipper.height
    }
    Item {
        id: overhangBox

        // past the plate's far edge: rightward from a left bar, leftward
        // from a right one; from a horizontal bar, to the wider side. It
        // takes the pointer only at rest: on its way in it is let go of
        // at once.
        readonly property bool out: root.reveal > 0.99 && root.overhang.width > 0 && (!root.trayLeft || root.overhang.x < 0)

        x: clipper.x + drawer.x + (root.horizontal ? root.leadPad : 0) + root.gap + root.overhang.x
        y: clipper.y + drawer.y + (root.horizontal ? (root.barBottom ? root.rise : 0) : root.rounding) + root.gap + root.overhang.y
        width: out ? root.overhang.width : 0
        height: out ? root.overhang.height : 0
    }
    Item {
        id: clipper
        objectName: "popoutClip"

        x: root.horizontal ? root.animatedX - root.leadPad - (root.trayLeft ? root.trayExtra : 0) : root.barRight ? root.width - root.barWidth + 1 - width : root.barWidth - 1
        y: !root.horizontal ? root.animatedY - root.rounding : root.barBottom ? root.height - root.barWidth + 1 - height : root.barWidth - 1
        // (wider by what the panel ejects past the plate)
        width: root.horizontal ? root.plateLength + root.trayExtra : (root.bodyWidth + 2 + root.ride) * root.shown
        height: root.horizontal ? (root.bodyHeight + root.rise + 2) * root.shown : root.bodyHeight + root.rounding * 2
        clip: true
        visible: root.reveal > 0

        HoverHandler {
            id: popHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!root.barHovered && !root.runHovered)
                    root.requestClose();
            }
        }

        Item {
            id: drawer

            x: root.horizontal ? (root.trayLeft ? root.trayExtra : 0) : root.barRight ? clipper.width - 1 - root.bodyWidth * root.shown + root.ride * (1 - root.shown) : 1 - (root.bodyWidth + root.ride) * (1 - root.shown)
            y: !root.horizontal ? 0 : root.barBottom ? clipper.height - 1 - (root.bodyHeight + root.rise) * root.shown : 1 - (root.bodyHeight + root.rise) * (1 - root.shown)
            width: root.horizontal ? root.plateLength : root.bodyWidth
            height: root.horizontal ? root.bodyHeight + root.rise : parent.height

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the drawer joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                x: root.horizontal ? 0 : root.barRight ? root.bodyWidth - 0.5 : -1
                y: !root.horizontal ? 0 : root.barBottom ? root.bodyHeight + root.rise - 0.5 : -1
                width: root.horizontal ? parent.width : 1.5
                height: root.horizontal ? 1.5 : parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: root.horizontal ? (root.barBottom ? "bottom" : "top") : root.barRight ? "right" : "left"
                along: root.horizontal ? root.bodyWidth : root.bodyHeight
                out: root.horizontal ? root.bodyHeight : root.bodyWidth
                gusset: root.rounding
                corner: root.corner !== ""
                reversed: root.corner === "right"
                accent: loader.item?.accent ?? Colours.accent
            }

            // over the plate's body, not the gussets either side of it. The
            // glitch throws its artefacts off its right edge, the leading
            // one from a left bar: from a horizontal bar it is turned so
            // that edge leads down (top bar) or up (bottom bar).
            Item {
                id: glitchHost

                z: 100

                x: root.horizontal ? root.leadPad : 0
                y: root.horizontal ? (root.barBottom ? root.rise : 0) : root.rounding
                width: root.horizontal ? root.bodyWidth : parent.width
                height: root.horizontal ? root.bodyHeight : parent.height - root.rounding * 2
            }
            Item {
                parent: glitchHost
                x: !root.horizontal || root.barBottom ? 0 : glitchHost.width
                y: root.horizontal && root.barBottom ? glitchHost.height : 0
                width: root.horizontal ? glitchHost.height : glitchHost.width
                height: root.horizontal ? glitchHost.width : glitchHost.height
                transformOrigin: Item.TopLeft
                rotation: !root.horizontal ? 0 : root.barBottom ? -90 : 90

                GlitchHit {
                    id: glitch

                    kick: kick
                    fade: drawer
                    tone: loader.item?.accent ?? Colours.accent
                    // a hint of bad signal, not a dropout: fewer, fainter
                    // artefacts, a shorter glitchy stretch on a finer grid
                    intensity: 0.4
                    span: 120
                    step: 2
                    moving: stroke.running
                    onTicked: root.sample()
                }
            }

            // a panel taller than the screen (a large font scale on a
            // short screen) stops at the frame and scrolls
            Flickable {
                id: scroller

                Coast {
                    target: scroller
                }

                // A panel's tray past the plate is in here too: Qt gives no
                // press or hover to a MouseArea outside its Flickable's own
                // box (a list of devices on the audio panel's plate was
                // dead), so the box reaches as far as the tray does, and
                // the panel keeps its place inside it (`lead`).
                readonly property real lead: root.trayLeft ? root.trayExtra : 0

                x: (root.horizontal ? root.leadPad + root.gap : root.gap) - lead
                y: root.horizontal ? (root.barBottom ? root.rise : 0) + root.gap : root.rounding + root.gap
                width: root.contentWidth + root.trayExtra
                height: root.bodyHeight - root.gap * 2
                contentWidth: width
                contentHeight: root.contentHeight
                clip: contentHeight > height + 1
                interactive: contentHeight > height + 1
                boundsBehavior: Flickable.StopAtBounds

                Loader {
                    id: loader

                    x: scroller.lead
                    active: root.current !== "" || root.reveal > 0
                    opacity: switching ? 0 : 1
                    property bool switching: false
                    property string shown: ""

                    // each new panel strikes up like a display
                    onLoaded: strike.restart()

                    sourceComponent: {
                        switch (shown) {
                        case "core":
                            return coreComp;
                        case "audio":
                            return audioComp;
                        case "network":
                            return networkComp;
                        case "bluetooth":
                            return bluetoothComp;
                        case "battery":
                            return batteryComp;
                        case "clock":
                            return clockComp;
                        case "session":
                            return sessionComp;
                        case "traymenu":
                            return trayComp;
                        case "barmenu":
                            return barMenuComp;
                        case "window":
                            return windowComp;
                        case "kblayout":
                            return kbComp;
                        case "alarms":
                            return alarmComp;
                        case "notifs":
                            return notifComp;
                        case "channels":
                            return channelsComp;
                        case "updates":
                            return updatesComp;
                        case "drives":
                            return drivesComp;
                        case "lamps":
                            return lampsComp;
                        }
                        return null;
                    }

                    Behavior on opacity {
                        enabled: !strike.running
                        NumberAnimation {
                            duration: Tokens.anim.fast
                        }
                    }
                }
            }

            Binding {
                target: loader.item
                property: "lockable"
                value: root.lockable
                when: !!loader.item
            }
            // (the core monitor's core turns in a window of its own only
            // while nothing moves it)
            Binding {
                target: loader.item
                property: "settled"
                value: root.reveal >= 1 && !stroke.running && !loader.switching && !strike.running && loader.opacity === 1
                when: loader.shown === "core" && !!loader.item
            }
            Binding {
                target: loader.item
                property: "locked"
                value: root.locked
                when: !!loader.item
            }
            Connections {
                target: loader.item
                ignoreUnknownSignals: true

                function onLockRequested(on: bool): void {
                    root.setLocked(on);
                }
            }

            PowerOn {
                id: strike

                target: loader.item
                // a shallow drop-out, not a blackout
                dip: 0.6
            }
        }
    }

    // swap content with a quick fade, but only once the drawer is open; a
    // closing drawer keeps its last content so it slides away intact
    onCurrentChanged: {
        if (current === "")
            return;
        if (loader.shown === "" || reveal < 0.05) {
            loader.shown = current;
        } else if (loader.shown !== current) {
            loader.switching = true;
            swapTimer.restart();
            Qt.callLater(root.handOver);
        } else if (loader.item?.payloadChanged) {
            loader.item.payloadChanged();
        }
    }

    Timer {
        id: swapTimer

        interval: Tokens.anim.fast
        onTriggered: {
            loader.shown = root.current || loader.shown;
            loader.switching = false;
        }
    }

    Component {
        id: coreComp

        CoreMonitor {
            onGo: name => root.swap(name)
        }
    }
    Component {
        id: channelsComp

        ChannelsPanel {
            onGo: name => root.swap(name)
        }
    }
    Component {
        id: notifComp

        NotifPanel {
            onOpenLog: {
                root.close();
                ShellState.logRequested(false);
            }
        }
    }
    Component {
        id: alarmComp

        AlarmPanel {
            rim: root.gap
            room: root.panelRoom
            trayLeft: root.trayLeft
        }
    }

    Component {
        id: audioComp

        AudioPanel {
            trayLeft: root.trayLeft
            rim: root.gap
        }
    }
    Component {
        id: networkComp

        NetworkPanel {
            // typing a key: keep the popout, and give it the keyboard
            onPin: {
                root.locked = false;
                root.pinned = true;
            }
            onDone: root.close(true)
        }
    }
    Component {
        id: bluetoothComp

        BluetoothPanel {
            onDone: root.close(true)
        }
    }
    Component {
        id: updatesComp

        UpdatePanel {
            screenWidth: root.screen?.width ?? Tokens.s(1600)
            barRight: root.trayLeft
            rim: root.gap
            room: root.trayRoom
            session: root.run
            onRunRequested: (name, script) => root.startRun(name, script)
            onDone: root.close(true)
        }
    }

    // where the run's terminal waits while the update panel is away
    // (hidden)
    Item {
        id: runPark

        visible: false
    }
    Component {
        id: runComp

        TerminalTray {
            // the size it last had in the panel, kept while it waits, so the
            // screen keeps its columns and the command's lines don't wrap
            // anew
            property real keptWidth: 0
            property real keptHeight: 0

            parent: root.runSlot ?? runPark
            width: root.runSlot ? root.runSlot.width : keptWidth
            height: root.runSlot ? root.runSlot.height : keptHeight
            onWidthChanged: {
                if (root.runSlot && width > 0)
                    keptWidth = width;
            }
            onHeightChanged: {
                if (root.runSlot && height > 0)
                    keptHeight = height;
            }
            fill: true
            program: "/bin/sh"
            focused: hasKeys
            // a press on the screen of a panel a hover brought out keeps
            // it, with the keyboard (as the network panel's typing does)
            onPressed: {
                closeTimer.stop();
                if (!root.pinned || root.locked) {
                    root.locked = false;
                    root.pinned = true;
                }
                grabKeys();
            }
            onEnded: root.endRun()
            onScreenHoveredChanged: {
                if (screenHovered)
                    closeTimer.stop();
                else if (!popHover.hovered && !root.barHovered)
                    root.requestClose();
            }
            // back on show with the panel: the keys to it again, if the
            // drawer has them
            onParentChanged: root.keysToRun()
            Component.onCompleted: {
                start();
                grabKeys();
            }
        }
    }
    Component {
        id: drivesComp

        DrivesPanel {
            // typing a passphrase: keep the popout, and give it the keyboard
            onPin: {
                root.locked = false;
                root.pinned = true;
            }
        }
    }
    Component {
        id: lampsComp

        LampsPanel {}
    }
    Component {
        id: batteryComp

        BatteryPanel {}
    }
    Component {
        id: clockComp

        CalendarPanel {}
    }
    Component {
        id: sessionComp

        SessionPanel {
            onDone: root.close()
        }
    }
    Component {
        id: trayComp

        TrayMenu {
            trayItem: root.payload
            onDone: root.close()
        }
    }
    Component {
        id: barMenuComp

        BarMenu {
            screen: root.screen?.name ?? ""
            onDone: root.close()
        }
    }
    Component {
        id: windowComp

        WindowPanel {}
    }
    Component {
        id: kbComp

        KbLayoutPanel {}
    }
}
