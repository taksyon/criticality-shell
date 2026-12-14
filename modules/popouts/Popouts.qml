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
// It moves like a mechanism, and not every drawer is the same mechanism:
// most run out on a smooth slide or a servo, the core monitor catches on a
// detent partway, and plant power control slams into its stop
// (Tokens.anim.strokes). Where a stroke hits something, the plate glitches
// (GlitchHit) instead of knocking. The panel inside strikes up like a display.
//
// Hover-opened popouts close shortly after the pointer leaves both the bar
// and the popout. Click-opened ("pinned") ones stay until dismissed: Escape,
// a click outside, or clicking their bar item again.
Item {
    id: root

    required property real barWidth
    required property real thickness
    required property ShellScreen screen
    property bool barHovered

    property string current: ""
    property Item anchorItem: null
    property var payload: null // e.g. the tray item for a tray menu
    property bool pinned: false

    readonly property bool isOpen: current !== ""
    readonly property alias hitbox: clipper
    // the gussets bracing the plate into the frame
    readonly property real rounding: Math.max(8, Config.border.rounding)
    // room round the panel for the plate's bevel and bolts
    readonly property real gap: Math.max(12, thickness + 4)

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
    property real knockAt: -1
    property bool knocked: false

    onIsOpenChanged: drive()

    function drive(): void {
        const m = Tokens.anim.strokes[Tokens.anim.popoutStrokes[current] ?? "slide"];
        stroke.stop();
        stroke.from = reveal;
        stroke.to = isOpen ? 1 : 0;
        const distance = Math.abs(stroke.to - stroke.from);
        if (isOpen) {
            stroke.duration = Math.max(60, m.duration * distance);
            stroke.easing.bezierCurve = m.curve;
            // where on this stroke the knock falls (it may start part-way out)
            knockAt = m.knockAt > 0 ? stroke.from + distance * m.knockAt : -1;
            knock.amount = m.amount;
        } else {
            stroke.duration = Math.max(60, Tokens.anim.retract * distance);
            stroke.easing.bezierCurve = Tokens.anim.retractCurve;
            knockAt = -1;
        }
        knocked = false;
        stroke.start();
    }

    function hoverOpen(name: string, item: Item): void {
        if (pinned)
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
        if (pinned && current === name && payload === (data ?? null)) {
            close();
            return;
        }
        anchorItem = item;
        payload = data ?? null;
        current = name;
        pinned = true;
    }

    function close(): void {
        closeTimer.stop();
        pinned = false;
        current = "";
    }

    function requestClose(): void {
        if (!pinned)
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
            if (!root.barHovered && !popHover.hovered && !root.pinned)
                root.current = "";
        }
    }

    NumberAnimation {
        id: stroke

        target: root
        property: "reveal"
        easing.type: Easing.BezierSpline
        onFinished: root.checkKnock()
    }

    // the hit, where this stroke has one (on a detent or at the stop): a
    // glitch, not a mechanical knock
    onRevealChanged: if (stroke.running)
        checkKnock()

    function checkKnock(): void {
        if (!knocked && knockAt > 0 && reveal >= knockAt - 0.002) {
            knocked = true;
            knock.hit();
        }
    }

    // keeps the last content's size while sliding shut
    readonly property real contentWidth: Math.max(60, loader.item?.implicitWidth ?? 0)
    readonly property real contentHeight: Math.max(40, loader.item?.implicitHeight ?? 0)
    property real bodyWidth: contentWidth + gap * 2
    property real bodyHeight: contentHeight + gap * 2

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
        id: clipper

        x: root.barWidth - 1
        y: root.animatedY - root.rounding
        width: (root.bodyWidth + 2) * root.reveal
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

            x: 1 - root.bodyWidth * (1 - root.reveal)
            width: root.bodyWidth
            height: parent.height

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the drawer joins it
            Rectangle {
                x: -1
                y: 0
                width: 1.5
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: "left"
                along: root.bodyHeight
                out: root.bodyWidth
                gusset: root.rounding
                accent: loader.item?.accent ?? Colours.accent
            }

            GlitchHit {
                id: knock

                kick: kick
                tone: loader.item?.accent ?? Colours.accent
            }

            Loader {
                id: loader

                x: root.gap
                y: root.rounding + root.gap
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
                    }
                    return null;
                }

                Behavior on opacity {
                    enabled: !strike.running
                    NumberAnimation { duration: Tokens.anim.fast }
                }
            }

            PowerOn {
                id: strike

                target: loader.item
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

        CoreMonitor {}
    }
    Component {
        id: audioComp

        AudioPanel {}
    }
    Component {
        id: networkComp

        NetworkPanel {}
    }
    Component {
        id: bluetoothComp

        BluetoothPanel {}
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
