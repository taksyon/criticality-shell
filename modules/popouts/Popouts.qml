// modules/popouts/Popouts.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.config
import qs.services
import qs.components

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
Item {
    id: root

    required property real barWidth
    required property real thickness
    required property ShellScreen screen
    property bool barHovered
    // the bar's side (bar.side): on the right the drawer comes out leftward
    readonly property bool barRight: Config.bar.side === "right"

    property string current: ""
    property Item anchorItem: null
    property var payload: null // e.g. the tray item for a tray menu
    property bool pinned: false
    // held out by the panel's lock key
    property bool locked: false
    // panels that come and go with one action have no use for a lock
    readonly property bool lockable: current !== "session" && current !== "traymenu"

    readonly property bool isOpen: current !== ""
    // the panel can't go now (the update panel while its rebuild runs):
    // nothing closes it or puts another in its place
    readonly property bool held: loader.item?.holding ?? false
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

    function drive(): void {
        stroke.stop();
        stroke.from = reveal;
        stroke.to = isOpen ? 1 : 0;
        const distance = Math.abs(stroke.to - stroke.from);
        if (isOpen) {
            if (distance > 0.5)
                Sounds.move("glitch", 0.7);
            stroke.duration = Math.max(60, Tokens.anim.popout * distance);
            stroke.easing.bezierCurve = Tokens.anim.popoutCurve;
        } else {
            stroke.duration = Math.max(60, Tokens.anim.retract * distance);
            stroke.easing.bezierCurve = Tokens.anim.retractCurve;
        }
        stroke.start();
    }

    function hoverOpen(name: string, item: Item): void {
        if (pinned || locked || held)
            return;
        closeTimer.stop();
        if (!name) {
            current = "";
            return;
        }
        payload = null;
        anchorItem = item;
        current = name;
    }

    function openPinned(name: string, item: Item, data: var): void {
        closeTimer.stop();
        if (held)
            return;
        if ((pinned || locked) && current === name && payload === (data ?? null)) {
            close(true);
            return;
        }
        locked = false;
        anchorItem = item;
        payload = data ?? null;
        current = name;
        pinned = true;
    }

    // `force`: close even when locked (its own bar item, IPC, fullscreen)
    function close(force = false): void {
        if (held)
            return;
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
        else if (!pinned && !popHover.hovered && !barHovered)
            requestClose();
    }

    // one panel hands over to another (the core monitor to its fuel
    // channels): same place, pinned or not as it was
    function swap(name: string): void {
        closeTimer.stop();
        if (held)
            return;
        payload = null;
        current = name;
    }

    function requestClose(): void {
        if (!pinned && !locked)
            closeTimer.restart();
    }

    onBarHoveredChanged: {
        if (barHovered)
            closeTimer.stop();
        else if (!popHover.hovered)
            requestClose();
    }

    Timer {
        id: closeTimer

        interval: 260
        onTriggered: {
            if (!root.barHovered && !popHover.hovered && !root.pinned && !root.locked && !root.held)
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
        const span = bodyWidth + 2;
        shown = Math.max(0, Math.min(1, Math.round(reveal * span / glitch.step) * glitch.step / span));
    }

    // keeps the last content's size while sliding shut
    readonly property real contentWidth: Math.max(Tokens.s(60), loader.item?.implicitWidth ?? 0)
    readonly property real contentHeight: Math.max(Tokens.s(40), loader.item?.implicitHeight ?? 0)
    property real bodyWidth: contentWidth + gap * 2
    // no taller than the screen between the frame's edges
    property real bodyHeight: Math.min(contentHeight + gap * 2, height - thickness * 2 - rounding * 2)

    Behavior on bodyWidth {
        enabled: root.reveal > 0.99
        Anim { duration: Tokens.anim.normal }
    }
    Behavior on bodyHeight {
        enabled: root.reveal > 0.99
        Anim { duration: Tokens.anim.normal }
    }

    readonly property real bodyY: {
        const top = thickness + rounding;
        const bottom = height - thickness - rounding - bodyHeight;
        return Math.round(Math.max(top, Math.min(bottom, anchorY - bodyHeight / 2)));
    }
    property real animatedY: bodyY

    Behavior on animatedY {
        enabled: root.reveal > 0.99
        Anim { duration: Tokens.anim.normal }
    }

    // the visible window of the drawer; everything outside is clipped away,
    // which is what makes it look like it slides out from under the bar
    Item {
        id: plateBox

        x: root.barRight ? clipper.x + clipper.width - width : clipper.x
        y: clipper.y
        width: (root.bodyWidth + 2) * root.shown
        height: clipper.height
    }
    Item {
        id: overhangBox

        // past the plate's far edge: rightward from a left bar, leftward
        // from a right one
        readonly property bool out: root.reveal > 0.99 && root.overhang.width > 0 && (!root.barRight || root.overhang.x < 0)

        x: clipper.x + drawer.x + root.gap + root.overhang.x
        y: clipper.y + root.rounding + root.gap + root.overhang.y
        width: out ? root.overhang.width : 0
        height: out ? root.overhang.height : 0
    }
    Item {
        id: clipper

        x: root.barRight ? root.width - root.barWidth + 1 - width : root.barWidth - 1
        y: root.animatedY - root.rounding
        // (wider by what the panel ejects past the plate)
        width: (root.bodyWidth + 2) * root.shown + (!overhangBox.out ? 0 : root.barRight ? Math.max(0, -root.overhang.x - root.gap) : Math.max(0, root.overhang.x + root.overhang.width - root.contentWidth - root.gap))
        height: root.bodyHeight + root.rounding * 2
        clip: true
        visible: root.reveal > 0

        HoverHandler {
            id: popHover

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!root.barHovered)
                    root.requestClose();
            }
        }

        Item {
            id: drawer

            x: root.barRight ? clipper.width - 1 - root.bodyWidth * root.shown : 1 - root.bodyWidth * (1 - root.shown)
            width: root.bodyWidth
            height: parent.height

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the drawer joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                x: root.barRight ? root.bodyWidth - 0.5 : -1
                y: 0
                width: 1.5
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: root.barRight ? "right" : "left"
                along: root.bodyHeight
                out: root.bodyWidth
                gusset: root.rounding
                accent: loader.item?.accent ?? Colours.accent
            }

            GlitchHit {
                id: glitch

                // over the plate's body, not the gussets above and below it
                anchors.topMargin: root.rounding
                anchors.bottomMargin: root.rounding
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

            // a panel taller than the screen (a large font scale on a
            // short screen) stops at the frame and scrolls
            Flickable {
                id: scroller

                Coast {
                    target: scroller
                }

                x: root.gap
                y: root.rounding + root.gap
                width: root.contentWidth
                height: root.bodyHeight - root.gap * 2
                contentWidth: root.contentWidth
                contentHeight: root.contentHeight
                clip: contentHeight > height + 1
                interactive: contentHeight > height + 1
                boundsBehavior: Flickable.StopAtBounds

                Loader {
                    id: loader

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
                        NumberAnimation { duration: Tokens.anim.fast }
                    }
                }
            }

            Binding {
                target: loader.item
                property: "lockable"
                value: root.lockable
                when: !!loader.item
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
        }
    }

    Component {
        id: audioComp

        AudioPanel {}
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
            barRight: root.barRight
            rim: root.gap
            // running a rebuild: keep the popout, and give it the keyboard
            onPin: {
                root.locked = false;
                root.pinned = true;
            }
            onDone: root.close(true)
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
        id: windowComp

        WindowPanel {}
    }
    Component {
        id: kbComp

        KbLayoutPanel {}
    }
}
