// modules/drawers/ContentWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.config
import qs.services
import qs.components
import qs.modules.bar
import qs.modules.assistant
import qs.modules.bay
import qs.modules.calculator
import qs.modules.chrono
import qs.modules.popouts
import qs.modules.dashboard
import qs.modules.osd
import qs.modules.planner
import qs.modules.launcher
import qs.modules.controls
import qs.modules.apps
import qs.modules.emoji
import qs.modules.notifications
import qs.modules.toasts
import qs.modules.tools

// One full-screen, click-through layer per screen. It draws the frame, the
// bar, the popouts, the dashboard, the level gauges, the launcher, the
// control panel, the emoji picker, the notification log, the tool rack and
// the notification popups; the input mask covers only the bar, whatever is out,
// and the strips of frame (top, right, bottom right) that bring the
// dashboard, the gauges and the control panel out.
PanelWindow {
    id: win

    property bool barEnabled: true

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    // requests over IPC and shortcuts go to the focused monitor's window
    readonly property bool focused: Hypr.focusedMonitor === monitor || !Hypr.available
    // Real fullscreen (mode 2) hides the frame and bar; a maximized window
    // (mode 1) keeps them. Hyprland says only that the workspace has a
    // fullscreen window, so read the mode off its windows; if that isn't
    // known yet, assume real fullscreen. An open special workspace is over
    // the fullscreen window, so it's that workspace that counts (as for
    // Hyprland, which shows the shell's layer again).
    readonly property bool specialOpen: !!monitor?.lastIpcObject?.specialWorkspace?.name
    readonly property int fullscreenMode: {
        const ws = specialOpen ? Hypr.specialWorkspaceFor(monitor) : monitor?.activeWorkspace;
        if (!ws?.hasFullscreen)
            return 0;
        const modes = (ws.toplevels?.values ?? []).map(t => t.lastIpcObject?.fullscreen ?? 0);
        const mode = Math.max(0, ...modes);
        return mode > 0 ? mode : 2;
    }
    readonly property bool fullscreen: fullscreenMode === 2
    // Going fullscreen slides the frame and bar off the screen as the window
    // grows into it, rather than dropping them at once, and coming back
    // slides them in. Timed like Hyprland's window move (Caelestia's
    // windowsMove: 600 ms on the standard curve). Hyprland fades this layer
    // out over fullscreen too, and on the pinch gesture that fade follows the
    // fingers, so the slide leaves with it.
    property real frameReveal: fullscreen ? 0 : 1
    readonly property bool frameShown: frameReveal > 0
    readonly property real thickness: Tokens.border.thickness * frameReveal

    // the bar is either pinned open, or tucked into the frame until hovered
    readonly property bool persistent: Config.bar.persistent && !ShellState.barHidden
    readonly property bool barOpen: barEnabled && (persistent || barHover.hovered || popouts.isOpen || barTouched)
    // A finger on the tucked bar: it stays out a while after the finger
    // lifts (a finger hovers only while it is down), and as long as what
    // the touch opened is out. See barTouch.
    property bool barTouched: false
    // The bar pulled off its edge by the pointer or a finger (see barPull):
    // while it is held, `barTarget` is the edge it would drop on, the
    // nearest to the pointer.
    property bool barLifted: false
    property string barTarget: "left"
    // the press on the bar is held (it may yet lift it), and where the
    // pointer is while it is lifted
    property bool barHeld: false
    property point barCarryAt
    // the pointer is in the lit strip or near enough to it (the carried
    // bar has begun to grow back to its length there), where letting go
    // snaps the bar into place on that edge (anywhere else it goes back
    // to its own)
    readonly property bool barInReach: {
        const p = barCarryAt;
        const flat = barTarget === "top" || barTarget === "bottom";
        const off = barTarget === "left" ? p.x : barTarget === "right" ? width - p.x : barTarget === "top" ? p.y : height - p.y;
        return off <= Tokens.s(Math.max(40, flat ? Config.bar.height : Config.bar.width)) + barSnapReach;
    }
    readonly property real barSnapReach: Tokens.s(200)
    // let go: the carried bar runs on into its place (0 .. 1), then the
    // bar stands there
    property real barSnap: 0
    property bool barDropping: false
    property real barReveal: barOpen ? 1 : 0
    // (fullscreen scales the whole of it, so the bar slides out rather than
    // folding into the frame first)
    readonly property real barWidth: frameReveal * (Tokens.border.thickness + (Tokens.bar.width - Tokens.border.thickness) * barReveal)
    // The bar stands on one edge of the screen (bar.side): left, right,
    // top or bottom; `barWidth` is how far it reaches in from that edge.
    // The drawers are laid out in an area cut short by the insets, so those
    // hanging from the bar's edge (the gauges, log, calculator and timer on
    // the right; the dashboard at the top; the launcher, apparatus rack and
    // control panel at the bottom) come out from under it as they would
    // from the frame; on the other edges nothing moves. Those on the left
    // take `leftEdge`.
    readonly property string barSide: ["left", "right", "top", "bottom"].includes(Config.bar.side) ? Config.bar.side : "left"
    readonly property bool barRight: barSide === "right"
    readonly property bool barHorizontal: barSide === "top" || barSide === "bottom"
    readonly property real leftEdge: barSide === "left" ? barWidth : thickness
    readonly property real rightEdge: barSide === "right" ? barWidth : thickness
    readonly property real topEdge: barSide === "top" ? barWidth : thickness
    readonly property real bottomEdge: barSide === "bottom" ? barWidth : thickness
    readonly property real rightInset: rightEdge - thickness
    readonly property real topInset: topEdge - thickness
    readonly property real bottomInset: bottomEdge - thickness

    // The bar has a pocket where its spacer lies, between the window's
    // name and the tray: its edge angles back towards the frame there and
    // out again (Frame), in two steps with a ledge between. Along the top
    // or bottom it reaches the frame, and the drawer on that edge comes
    // out of it, the dashboard under a top bar and the launcher over a
    // bottom one: its hover strip and slot in the frame at the pocket's
    // floor. As the plate comes out the pocket closes over, so it comes
    // out of a straight edge. Up a side it is only a channel, as deep
    // whatever the bar's width (so a wide bar isn't split in two), with a
    // vent grille across its floor. No pocket where the spacer leaves too
    // little room between the slants for a drawer, along the top or
    // bottom; up a side a short spacer makes a shallower cut.
    readonly property real pocketReach: barHorizontal ? barWidth - thickness : Math.min(barWidth - thickness, Tokens.s(32))
    // the ledge between each side's two slants
    readonly property real pocketStep: Tokens.s(10)
    // Up a side the slants stand at 45°. Along the top or bottom they stand
    // at 45° on a bar of the usual height (bar.height 44), steepening as
    // it is made taller, to square to the edge at 120, so the deeper pocket
    // still leaves the drawer room. `pocketRun`: along the edge per pixel
    // deep.
    readonly property real pocketAngle: barHorizontal ? 45 + 45 * Math.max(0, Math.min(1, (Config.bar.height - 44) / (120 - 44))) : 45
    readonly property real pocketRun: pocketAngle >= 90 ? 0 : 1 / Math.tan(pocketAngle * Math.PI / 180)
    readonly property real pocketFloor: bar.pocketTo - bar.pocketFrom - 2 * (pocketReach * pocketRun + pocketStep)
    readonly property bool pocketed: barEnabled && Config.bar.entries.includes("spacer") && (barHorizontal ? pocketFloor >= Tokens.s(160) : bar.pocketTo - bar.pocketFrom >= Tokens.s(64))
    readonly property real pocketCentre: (bar.pocketFrom + bar.pocketTo) / 2
    readonly property real pocketShut: Math.min(1, 2.5 * Math.max(0, barSide === "top" ? dash.reveal : barSide === "bottom" ? launcher.reveal : 0))

    // The space reserved for the frame and bar stays put through fullscreen.
    // A fullscreen window ignores it anyway, and Hyprland doesn't re-tile
    // the windows already there when it comes back: dropping it for
    // fullscreen left them stretched behind the bar afterwards, until the
    // workspace was switched.
    readonly property int exclusiveBar: barEnabled && persistent ? Tokens.bar.width : Tokens.border.thickness
    readonly property int exclusiveLeft: barSide === "left" ? exclusiveBar : Tokens.border.thickness
    readonly property int exclusiveRight: barSide === "right" ? exclusiveBar : Tokens.border.thickness
    readonly property int exclusiveTop: barSide === "top" ? exclusiveBar : Tokens.border.thickness
    readonly property int exclusiveBottom: barSide === "bottom" ? exclusiveBar : Tokens.border.thickness

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    WlrLayershell.namespace: "criticality-shell"
    WlrLayershell.layer: WlrLayer.Top
    // On demand, not Exclusive, even for the launcher: Hyprland ends a focus
    // grab as soon as a layer takes exclusive focus, which shut the launcher
    // the moment it opened. The grab below moves the keyboard here anyway.
    // (A touch on the bar lets go of its popout's pin while the finger is
    // down; the keyboard and the focus grab are kept through it.)
    readonly property bool wantsKeyboard: (popouts.pinned && !popouts.locked) || (barTouch.touching && barTouch.wasPinned) || dash.wantsKeyboard || launcher.wantsKeyboard || controls.pinned || apps.pinned || emoji.isOpen || log.isOpen || tools.isOpen || calc.wantsKeyboard || chrono.wantsKeyboard || assistant.wantsKeyboard || planner.wantsKeyboard
    WlrLayershell.keyboardFocus: wantsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    mask: Region {
        item: barArea

        Region {
            item: popouts.hitbox
        }
        Region {
            item: popouts.overhangHitbox
        }
        Region {
            item: dash.hitbox
        }
        Region {
            item: dash.trigger
        }
        Region {
            item: dash.trayHitbox
        }
        Region {
            item: dash.channelsHitbox
        }
        Region {
            item: osdHitbox
        }
        Region {
            item: osdTrigger
        }
        Region {
            item: launcher.hitbox
        }
        Region {
            item: launcher.handle
        }
        Region {
            item: launcher.trigger
        }
        Region {
            item: controls.hitbox
        }
        Region {
            item: controls.trigger
        }
        Region {
            item: controls.triggerSide
        }
        Region {
            item: apps.hitbox
        }
        Region {
            item: apps.trigger
        }
        Region {
            item: apps.triggerSide
        }
        Region {
            item: emoji.hitbox
        }
        Region {
            item: logHitbox
        }
        Region {
            item: logHandle
        }
        Region {
            item: calcHitbox
        }
        Region {
            item: calcHandle
        }
        Region {
            item: chronoHitbox
        }
        Region {
            item: chronoHandle
        }
        Region {
            item: assistHitbox
        }
        Region {
            item: assistHandle
        }
        Region {
            item: bayEdge
        }
        Region {
            item: bayHitbox
        }
        Region {
            item: bayFlagbox
        }
        Region {
            item: toolEdgeSense
        }
        Region {
            item: bottomSense
        }
        Region {
            item: dashZone
        }
        Region {
            item: launcherZone
        }
        Region {
            item: controlsZone.along
        }
        Region {
            item: controlsZone.side
        }
        Region {
            item: appsZone.along
        }
        Region {
            item: appsZone.side
        }
        Region {
            item: bayZone
        }
        Region {
            item: tools.hitbox
        }
        Region {
            item: planner.hitbox
        }
        Region {
            item: specialSign.hitbox
        }
        Region {
            item: toastStack.hitbox
        }
        Region {
            item: notifPopups.hitbox
        }
    }

    Behavior on barReveal {
        Anim { duration: Tokens.anim.spatial }
    }
    // nothing stays open over a fullscreen window
    onFullscreenChanged: {
        if (fullscreen) {
            popouts.close(true);
            launcher.close(true);
            controls.close();
            apps.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close(true);
            chrono.close(true);
            assistant.close(true);
            bay.hide();
            planner.close();
        }
    }

    Behavior on frameReveal {
        NumberAnimation {
            duration: 600 * Tokens.anim.speed
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Tokens.anim.curve
        }
    }

    // a click anywhere else closes a pinned popout (session, tray menu), the
    // launcher, or raises a pinned dashboard (not a locked one)
    // (the on-screen keyboard is let through: it types into the launcher or
    // the emoji picker. So is the cheatsheet, which lies over all this: a
    // click beside it puts only the card away, the next one the rest)
    HyprlandFocusGrab {
        active: win.wantsKeyboard || bay.held
        windows: [win, Osk.window, ShellState.cheatsheetWindow].filter(w => w)
        onCleared: {
            popouts.close();
            dash.close();
            // (after the dashboard, so it goes back into the frame with it
            // and not into a panel that is leaving)
            planner.close();
            launcher.close();
            controls.close();
            apps.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close();
            chrono.close();
            assistant.close();
            bay.hide();
        }
    }

    // keep awake (the control panel): hypridle holds off while it's on
    IdleInhibitor {
        window: win
        enabled: KeepAwake.active
    }

    Connections {
        target: ShellState

        function onOpenRequested(name: string): void {
            if (win.focused) {
                dash.close();
                launcher.close();
                popouts.openPinned(name, bar.anchorFor(name));
            }
        }

        function onCloseRequested(): void {
            popouts.close(true);
        }

        // the alarm history takes over from the annunciator panel: the
        // panel stows, lock or no lock
        function onAlarmHistoryOpenChanged(): void {
            if (ShellState.alarmHistoryOpen && popouts.current === "alarms")
                popouts.close(true);
        }

        function onDashboardRequested(tab: int, toggle: bool): void {
            if (!win.focused) {
                dash.close();
                return;
            }
            popouts.close();
            launcher.close();
            if (toggle)
                dash.toggle(tab);
            else
                dash.open(tab, true);
        }

        function onDashboardCloseRequested(): void {
            dash.close(true);
        }

        function onTerminalRequested(toggle: bool): void {
            if (!win.focused) {
                dash.close();
                return;
            }
            if (win.fullscreen)
                return;
            popouts.close();
            launcher.close();
            if (toggle)
                dash.toggleTerm();
            else
                dash.openTerm();
        }

        function onTerminalCloseRequested(): void {
            dash.closeTerm();
        }

        function onDashboardStepRequested(step: int): void {
            if (dash.isOpen)
                dash.step(step);
        }

        function onLauncherRequested(toggle: bool): void {
            if (!win.focused) {
                launcher.close(true);
                return;
            }
            popouts.close();
            dash.close();
            emoji.close();
            tools.close();
            if (toggle)
                launcher.toggle();
            else if (!launcher.isOpen)
                launcher.open();
        }

        function onLauncherCloseRequested(): void {
            launcher.close(true);
        }

        function onLauncherCommandRequested(text: string): void {
            if (!win.focused)
                return;
            popouts.close();
            dash.close();
            emoji.close();
            launcher.openWith(text);
        }

        function onControlsRequested(toggle: bool): void {
            if (!win.focused) {
                controls.close();
                return;
            }
            popouts.close();
            launcher.close();
            apps.close();
            if (toggle)
                controls.toggle();
            else
                controls.open(true);
        }

        function onControlsCloseRequested(): void {
            controls.close();
        }

        function onAppsRequested(toggle: bool): void {
            if (!win.focused || win.fullscreen) {
                apps.close();
                return;
            }
            popouts.close();
            launcher.close();
            controls.close();
            emoji.close();
            tools.close();
            if (toggle)
                apps.toggle();
            else
                apps.open(true);
        }

        function onAppsCloseRequested(): void {
            apps.close();
        }

        function onEmojiRequested(toggle: bool, mode: string): void {
            if (!win.focused || win.fullscreen) {
                emoji.close();
                return;
            }
            popouts.close();
            launcher.close();
            tools.close();
            if (toggle)
                emoji.toggle(mode);
            else if (!emoji.isOpen)
                emoji.open(mode);
            else if (mode)
                emoji.setMode(mode);
        }

        function onEmojiCloseRequested(): void {
            emoji.close();
        }

        function onLogRequested(toggle: bool): void {
            if (!win.focused || win.fullscreen) {
                log.close();
                return;
            }
            popouts.close();
            controls.close();
            apps.close();
            calc.close();
            chrono.close();
            assistant.close();
            if (toggle)
                log.toggle();
            else
                log.open();
        }

        function onLogCloseRequested(): void {
            log.close();
        }

        function onDismissRequested(): void {
            if (!win.focused)
                return;
            if (planner.isOpen) {
                planner.close();
                ShellState.dismissed++;
                return;
            }
            if (!(popouts.pinned || (dash.isOpen && (dash.pinned || dash.locked)) || launcher.isOpen || controls.pinned || apps.pinned || emoji.isOpen || log.isOpen || tools.isOpen || calc.isOpen || chrono.isOpen || assistant.isOpen))
                return;
            popouts.close(true);
            dash.close(true);
            launcher.close(true);
            controls.close();
            apps.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close(true);
            chrono.close(true);
            assistant.close(true);
            ShellState.dismissed++;
        }

        function onCalendarRequested(toggle: bool, day: string): void {
            if (!win.focused || win.fullscreen) {
                planner.close();
                return;
            }
            popouts.close();
            launcher.close();
            emoji.close();
            tools.close();
            if (toggle)
                planner.toggle(day);
            else
                planner.open(day);
        }

        function onCalendarCloseRequested(): void {
            planner.close();
        }

        function onCalcRequested(toggle: bool): void {
            if (!win.focused || win.fullscreen) {
                calc.close(true);
                return;
            }
            popouts.close();
            launcher.close();
            emoji.close();
            log.close();
            tools.close();
            chrono.close(true);
            assistant.close();
            if (toggle)
                calc.toggle();
            else
                calc.open();
        }

        function onCalcCloseRequested(): void {
            calc.close(true);
        }

        function onChronoRequested(toggle: bool, mode: string): void {
            if (!win.focused || win.fullscreen) {
                chrono.close(true);
                return;
            }
            popouts.close();
            launcher.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close(true);
            assistant.close();
            if (toggle)
                chrono.toggle(mode);
            else
                chrono.open(mode);
        }

        function onChronoCloseRequested(): void {
            chrono.close(true);
        }

        function onAssistantRequested(toggle: bool, tab: string): void {
            if (!win.focused || win.fullscreen) {
                assistant.close(true);
                return;
            }
            popouts.close();
            launcher.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close();
            chrono.close();
            if (toggle)
                assistant.toggle(tab);
            else
                assistant.open(tab);
        }

        function onAssistantCloseRequested(): void {
            assistant.close(true);
        }

        function onToolsRequested(toggle: bool, page: string): void {
            if (!win.focused || win.fullscreen) {
                tools.close();
                return;
            }
            popouts.close();
            dash.close();
            launcher.close();
            emoji.close();
            controls.close();
            apps.close();
            if (toggle)
                tools.toggle(page);
            else if (!tools.isOpen)
                tools.open(page);
            else
                tools.showPage(page);
        }

        function onToolsCloseRequested(): void {
            tools.close();
        }

        function onToolRunRequested(key: string, delay: int): void {
            if (!win.focused || win.fullscreen)
                return;
            popouts.close();
            launcher.close();
            controls.close();
            apps.close();
            // not the rack's: the dashboard's terminal tray
            if (key === "term") {
                dash.openTerm();
                return;
            }
            dash.close();
            tools.run(key, delay);
        }

        function onOsdRequested(): void {
            if (win.focused)
                osd.show();
        }

        function onBayRequested(how: string): void {
            if (!win.focused || how === "hide")
                bay.hide();
            else if (how === "toggle")
                bay.toggle();
            else
                bay.show(true);
        }
    }

    Frame {
        anchors.fill: parent
        visible: win.frameShown
        leftEdge: win.leftEdge
        rightEdge: win.rightEdge
        topEdge: win.topEdge
        bottomEdge: win.bottomEdge
        thickness: win.thickness
        pocket: win.pocketed ? win.barSide : ""
        pocketFrom: bar.pocketFrom
        pocketTo: bar.pocketTo
        pocketDepth: win.pocketReach * (1 - win.pocketShut)
        pocketFloorMin: Tokens.s(24)
        pocketRun: win.pocketRun
        pocketStep: win.pocketStep
        pocketLip: Tokens.s(6)
        pocketGrille: !win.barHorizontal
        openings: [popouts.hitbox, dash.hitbox, osdHitbox, launcher.hitbox, controls.hitbox, apps.hitbox, emoji.hitbox, logHitbox, calcHitbox, chronoHitbox, assistHitbox, logTag, calcTag, chronoTag, assistTag, bayHitbox, bayFlagbox]
    }

    // The frame unlit at rest (border.tools "dark", "bay"): the pointer
    // resting against an edge wakes the slots in it, which stay lit a
    // moment after it has gone. Each is a strip of that edge UNDER the
    // drawers: a hover handler laid over them would take the hover from
    // every slot and hover strip beneath it (Qt gives hover to the topmost
    // item and its parents only). So a slot or strip on the edge takes the
    // hover from this one in turn, and says so through `also`.
    component EdgeWake: Item {
        id: sense

        property bool live: false
        // the pointer is on something else in this edge
        property bool also: false
        property bool awake: false
        readonly property bool touched: live && (senseHover.hovered || also)

        onLiveChanged: if (!live) {
            wake.stop();
            sleep.stop();
            awake = false;
        }
        onTouchedChanged: {
            if (touched) {
                sleep.stop();
                if (!awake)
                    wake.restart();
            } else {
                wake.stop();
                if (live)
                    sleep.restart();
            }
        }

        HoverHandler {
            id: senseHover
        }
        Timer {
            id: wake

            interval: FrameTools.dwell
            onTriggered: sense.awake = true
        }
        Timer {
            id: sleep

            interval: 600
            onTriggered: sense.awake = false
        }
    }
    // the tool edge: the right frame, or the left along a bar on the right
    EdgeWake {
        id: toolEdgeSense

        live: FrameTools.mode === "dark" && win.frameShown && !win.fullscreen && win.thickness > 2
        also: log.handle.hovered || assistant.handle.hovered || osd.triggerHovered || calc.handle.hovered || chrono.handle.hovered
        x: win.barRight ? 0 : parent.width - width
        y: win.topEdge
        // zero-sized when off, so the input mask lets the edge through
        width: live ? Math.max(Tokens.s(4), win.thickness) : 0
        height: live ? Math.max(0, parent.height - win.topEdge - win.bottomEdge) : 0
    }
    // the bottom frame, for the launcher's slot (it has one only up a side
    // bar)
    EdgeWake {
        id: bottomSense

        live: FrameTools.dark && win.frameShown && !win.fullscreen && win.thickness > 2 && !win.barHorizontal
        also: launcher.slotHovered || controls.triggerHovered || apps.triggerHovered
        x: win.leftEdge
        y: parent.height - height
        width: live ? Math.max(0, parent.width - win.leftEdge - win.rightEdge) : 0
        height: live ? Math.max(Tokens.s(4), win.thickness) : 0
    }

    // under the drawers: they come out over it
    SpecialSign {
        id: specialSign

        anchors.fill: parent
        monitor: win.monitor
        leftEdge: win.leftEdge
        rightEdge: win.rightEdge
        topEdge: win.topEdge
        bottomEdge: win.bottomEdge
        thickness: win.thickness
        suppressed: win.fullscreen || !Hypr.available
    }

    Item {
        id: barArea

        x: win.barRight ? parent.width - width : 0
        y: win.barSide === "bottom" ? parent.height - height : 0
        width: win.barHorizontal ? parent.width : win.barWidth
        height: win.barHorizontal ? win.barWidth : parent.height
        clip: true

        HoverHandler {
            id: barHover

            // the speakers sleep when nothing sounds and take a moment to
            // wake: start them as the pointer arrives, ahead of a click
            onHoveredChanged: if (hovered)
                Sounds.prime()
        }

        Bar {
            id: bar

            // slides out of the frame on its side
            x: win.barHorizontal ? 0 : win.barRight ? 0 : win.barWidth - width
            y: !win.barHorizontal ? 0 : win.barSide === "bottom" ? 0 : win.barWidth - height
            width: win.barHorizontal ? parent.width : Tokens.bar.width
            height: win.barHorizontal ? Tokens.bar.width : parent.height
            horizontal: win.barHorizontal
            side: win.barSide
            screen: win.screen
            monitor: win.monitor
            popouts: popouts
            // carried off (see barGhost): what's left is its imprint
            opacity: win.barReveal * (win.barLifted ? 0.12 : 1)
            // hidden once off the screen: its core would go on redrawing
            // the window under a fullscreen game
            visible: win.barReveal > 0 && win.frameShown
        }

        // Touch on the bar. A finger hovers a bar item only while it is
        // down, so the popout its hover opened went again as it lifted. A
        // touch pins what it opened instead, as a click does: tapping the
        // same item again puts it away, tapping another swaps to that one,
        // and a tap anywhere else goes to the focus grab below, like a
        // click elsewhere. A stroke toward the edge puts it all away. The
        // touch is only watched (the items' own clicks still get it), and
        // the mouse never comes here. A grip or a hand resting on the bar
        // (palm rejection) pins and closes nothing, and gets back the
        // popout it unpinned as it landed.
        TouchSwipe {
            id: barTouch

            property string wasCurrent: ""
            property Item wasAnchor: null
            property var wasPayload: null
            property bool wasPinned: false
            property bool spent: false

            anchors.fill: parent
            direction: win.barSide === "bottom" ? "down" : win.barSide === "top" ? "up" : win.barSide

            onTouchingChanged: {
                if (touching) {
                    spent = false;
                    win.barTouched = true;
                    barRest.stop();
                    wasCurrent = popouts.current;
                    wasAnchor = popouts.anchorItem;
                    wasPayload = popouts.payload;
                    wasPinned = popouts.pinned && !popouts.locked;
                    // let go for the touch, so the item under the finger
                    // can open its own over it (hoverOpen won't past a pin)
                    if (wasPinned)
                        popouts.pinned = false;
                } else {
                    // after the items' clicks and the hover's end
                    Qt.callLater(settle);
                }
            }
            onSwiped: {
                spent = true;
                popouts.close(true);
                win.barTouched = false;
            }

            function settle(): void {
                if (spent || touching)
                    return;
                barRest.restart();
                if (rejected) {
                    // a grip: what its hover opened goes with the hover,
                    // and a pinned popout it let go of comes back
                    if (wasPinned && wasCurrent && wasAnchor && !popouts.locked)
                        popouts.openPinned(wasCurrent, wasAnchor, wasPayload);
                    return;
                }
                if (!popouts.current || popouts.locked)
                    return;
                if (wasPinned && popouts.current === wasCurrent && popouts.anchorItem === wasAnchor)
                    popouts.close(true);
                else
                    popouts.pinned = true;
            }
        }

        // The bar dragged to another edge. A press on the bar that is
        // carried well off it lifts the bar, which goes with the pointer
        // (barGhost): each edge of the screen then shows where the bar
        // would stand, the nearest to the pointer lit, and letting go in
        // that strip writes bar.side (back on its own edge, or anywhere
        // short of the strip, changes nothing). The press is only watched, so the bar's items
        // still get their clicks: one let go this far from its item isn't
        // a click. The pointer goes on being reported past the bar until
        // the button is let go.
        // Laid over the bar, after it, to see the press first: a handler
        // under the item that takes a press is never shown it.
        Item {
            anchors.fill: parent

            PointHandler {
                id: barPull

                // how far off the bar before it lifts
                readonly property real reach: Tokens.s(72)

                // the button was let go (the grab can also be taken away:
                // a window going fullscreen under it, the session locking)
                property bool released: false

                acceptedButtons: Qt.LeftButton
                enabled: win.frameShown && !win.fullscreen

                function nearest(p: point): string {
                    const to = {
                        left: p.x,
                        right: win.width - p.x,
                        top: p.y,
                        bottom: win.height - p.y
                    };
                    // the one it is on keeps it until another is clearly nearer
                    let best = win.barTarget;
                    for (const side of ["left", "right", "top", "bottom"])
                        if (to[side] < to[best] - Tokens.s(24))
                            best = side;
                    return best;
                }

                onPointChanged: {
                    if (!active)
                        return;
                    const p = point.scenePosition;
                    win.barCarryAt = p;
                    if (!win.barLifted) {
                        const off = win.barSide === "left" ? p.x - win.barWidth : win.barSide === "right" ? win.width - win.barWidth - p.x : win.barSide === "top" ? p.y - win.barWidth : win.height - win.barWidth - p.y;
                        if (off < reach)
                            return;
                        win.barTarget = win.barSide;
                        win.barLifted = true;
                        popouts.close(true);
                    }
                    win.barTarget = nearest(p);
                }
                onGrabChanged: (transition, point) => {
                    if (transition === PointerDevice.UngrabPassive)
                        released = true;
                }
                onActiveChanged: {
                    win.barHeld = active;
                    if (active)
                        released = false;
                    else
                        // once both this and the grab's end have been told
                        Qt.callLater(settle);
                }

                // The bar is let go, or taken from the hand: only a real
                // release near another edge moves it. Either way the
                // carried bar runs on into its place (that edge's, or back
                // on its own) before the bar stands there.
                function settle(): void {
                    if (active || !win.barLifted || barSnapping.running)
                        return;
                    win.barDropping = released && enabled && win.barInReach && win.barTarget !== win.barSide;
                    if (!win.barDropping)
                        win.barTarget = win.barSide;
                    barSnapping.restart();
                }
                function land(): void {
                    win.barLifted = false;
                    win.barSnap = 0;
                    if (!win.barDropping)
                        return;
                    win.barDropping = false;
                    // moved at once; the file's change follows and says the same
                    Config.bar.side = win.barTarget;
                    const why = ShellJson.put("bar.side", win.barTarget);
                    if (why)
                        Toasts.show("Bar side not saved", why, "error", "error", -1);
                }
            }
            SequentialAnimation {
                id: barSnapping

                NumberAnimation {
                    target: win
                    property: "barSnap"
                    from: 0
                    to: 1
                    duration: 360 * Tokens.anim.speed
                    easing.type: Easing.OutCubic
                }
                ScriptAction {
                    script: barPull.land()
                }
            }
        }

        Timer {
            id: barRest

            interval: 4000
            onTriggered: {
                if (popouts.isOpen || barTouch.touching)
                    restart();
                else
                    win.barTouched = false;
            }
        }
    }

    Popouts {
        id: popouts

        anchors.fill: parent
        barWidth: win.barWidth
        thickness: Math.max(win.thickness, Tokens.s(6))
        screen: win.screen
        barHovered: barHover.hovered
    }

    Dashboard {
        id: dash

        anchors.fill: parent
        // out of a top bar's pocket
        centreAt: win.barSide === "top" && win.pocketed ? win.pocketCentre : -1
        triggerLift: win.barSide === "top" ? win.topInset : 0
        triggerRoom: win.barSide === "top" && win.pocketed ? win.pocketFloor : -1
        stripless: win.barSide === "top" && !win.pocketed
        quiet: win.barLifted
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge
        thickness: win.thickness
        available: Config.dashboard.enabled && !win.fullscreen
        onIsOpenChanged: if (isOpen || win.focused)
            ShellState.dashboardOpen = isOpen
        held: planner.isOpen
    }

    Launcher {
        id: launcher

        edgeAwake: bottomSense.awake

        anchors.fill: parent
        // out of a bottom bar's pocket
        centreAt: win.barSide === "bottom" && win.pocketed ? win.pocketCentre : -1
        slotDrop: win.barSide === "bottom" ? win.bottomInset : 0
        slotRoom: win.barSide === "bottom" && win.pocketed ? win.pocketFloor : -1
        slotless: win.barSide === "bottom" && !win.pocketed
        quiet: win.barLifted
        onIsOpenChanged: if (isOpen || win.focused)
            ShellState.launcherOpen = isOpen
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge
        thickness: win.thickness
    }

    // The control panel and the apparatus rack live in hot corners away
    // from the bar: the control panel in the top corner across from a side
    // bar (top right under a bottom bar, bottom right under a top one), the
    // rack in the bottom corner on the same side (top left under a bottom
    // bar, bottom left under a top one).
    Controls {
        id: controls

        anchors.fill: parent
        fromTop: win.barSide !== "top"
        atRight: win.barSide !== "right"
        anchors.leftMargin: win.leftEdge - win.thickness
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
    }

    Apparatus {
        id: apps

        anchors.fill: parent
        fromTop: win.barSide === "bottom"
        atRight: win.barSide === "left"
        anchors.leftMargin: win.leftEdge - win.thickness
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
    }

    EmojiPicker {
        id: emoji

        anchors.fill: parent
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge
        thickness: win.thickness
    }

    Log {
        id: log

        anchors.fill: parent
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: log.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        edgeAwake: toolEdgeSense.awake
    }

    Calculator {
        id: calc

        anchors.fill: parent
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: calc.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        // below the gauges' drawer, clear of its plate and hover strip
        // (out of the service bay, level with its key there). Under a bottom
        // bar too: the top frame's left corner is the apparatus rack's
        // (`atTop` would put the slot there)
        handleY: FrameTools.bay ? bay.centreOf("calc") : osd.centreY + Math.max(Tokens.s(160) / 2, osd.bodyHeight / 2 + osd.gusset) + Tokens.s(24)
        edgeAwake: toolEdgeSense.awake
        slotX: win.leftEdge + Tokens.border.rounding + Tokens.s(40)
    }

    // the timer and stopwatch: their slot under the calculator's
    Chronometer {
        id: chrono

        anchors.fill: parent
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: chrono.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        handleY: FrameTools.bay ? bay.centreOf("timer") : calc.handle.y + calc.handle.height + Tokens.s(10)
        edgeAwake: toolEdgeSense.awake
        atTop: calc.atTop
        slotX: calc.handle.x + calc.handle.width + Tokens.s(14)
    }

    // the assistant (Claude): its slot in the right frame between the event
    // log's and the gauges
    AssistantPlate {
        id: assistant

        anchors.fill: parent
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: assistant.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        // half way between the log's slot and the gauges' strip
        edgeAwake: toolEdgeSense.awake
        handleY: {
            if (FrameTools.bay)
                return bay.centreOf("assistant");
            const top = log.handle.y + log.handle.height;
            const bottom = osd.centreY - Tokens.s(80);
            return Math.max(top + Tokens.s(10), (top + bottom) / 2 - assistant.handle.height / 2);
        }
    }

    // the level gauges: after the log, the calculator and the timer, so
    // their plate comes out over those
    Osd {
        id: osd

        anchors.fill: parent
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: osd.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        follows: win.focused
        // the audio popout shows the volume itself, as does the service
        // bay's LEVELS key while its rail is out
        quiet: popouts.current === "audio" || bay.shown
    }

    // the service bay (border.tools "bay"): one rail of keys for the tools
    // above, in place of their slots; over their plates
    ServiceBay {
        id: bay

        anchors.fill: parent
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: bay.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        suppressed: win.fullscreen || !win.frameShown
        opened: ({
                log: log.isOpen,
                assistant: assistant.isOpen,
                levels: osd.isOpen,
                calc: calc.isOpen,
                timer: chrono.isOpen
            })
        onLevelsAway: osd.hide()
    }

    // The gauges, the event log, the calculator and the timer are laid out
    // for the right frame. Along a bar on the right they come out of the
    // left frame instead: each is shown mirrored (and flips what is read on
    // it back), and these stand where its parts then are, for the input
    // mask, the frame's openings and the touch strips.
    component Flipped: Item {
        required property Item of

        x: win.barRight ? parent.width - of.x - of.width : of.x
        y: of.y
        width: of.width
        height: of.height
        visible: of.visible
    }
    Item {
        anchors.fill: parent
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset

        Flipped {
            id: osdHitbox

            of: osd.hitbox
        }
        Flipped {
            id: osdTrigger

            of: osd.trigger
        }
        Flipped {
            id: logHitbox

            of: log.hitbox
        }
        Flipped {
            id: logHandle

            of: log.handle
        }
        Flipped {
            id: logTag

            of: log.tag
        }
        Flipped {
            id: calcHitbox

            of: calc.hitbox
        }
        Flipped {
            id: calcHandle

            of: calc.handle
        }
        Flipped {
            id: calcTag

            of: calc.tag
        }
        Flipped {
            id: chronoHitbox

            of: chrono.hitbox
        }
        Flipped {
            id: chronoHandle

            of: chrono.handle
        }
        Flipped {
            id: chronoTag

            of: chrono.tag
        }
        Flipped {
            id: assistHitbox

            of: assistant.hitbox
        }
        Flipped {
            id: assistHandle

            of: assistant.handle
        }
        Flipped {
            id: assistTag

            of: assistant.tag
        }
        Flipped {
            id: bayEdge

            of: bay.edge
        }
        Flipped {
            id: bayHitbox

            of: bay.hitbox
        }
        Flipped {
            id: bayFlagbox

            of: bay.flagbox
        }
        // a finger on the tool edge, a tap or a stroke either way, brings
        // the bay's rail out, held until a tap elsewhere (see the touch
        // zones below)
        TouchSwipe {
            id: bayZone

            x: win.barRight ? bayEdge.x : bayEdge.x + bayEdge.width - width
            y: bayEdge.y
            width: bayEdge.width > 0 ? win.touchDepth : 0
            height: bayEdge.height
            direction: "any"
            onTouchingChanged: bay.fingered = touching
            onSwiped: bay.show(true)
            onTapped: bay.show(true)
        }
        // the rail: a stroke on it back toward its edge puts it away
        TouchSwipe {
            x: bayHitbox.x
            y: bayHitbox.y
            width: bayHitbox.width
            height: bayHitbox.height
            visible: bayHitbox.visible && bay.shown
            direction: win.barRight ? "left" : "right"
            distance: Tokens.s(48)
            onSwiped: bay.hide()
        }
    }

    // over the drawers: it comes off the dashboard
    Planner {
        id: planner

        anchors.fill: parent
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge
        thickness: win.thickness
        available: Config.calendar.enabled && !win.fullscreen
        originItem: dash.calendarPanel
    }

    // floats over the drawers, under the toasts
    Toolbox {
        id: tools

        anchors.fill: parent
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge
    }

    ToastStack {
        id: toastStack

        anchors.fill: parent
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge
        thickness: win.thickness
        active: win.focused
        fullscreen: win.fullscreen
        avoid: popouts.hitbox
    }

    Popups {
        id: notifPopups

        anchors.fill: parent
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        // stepped back into the frame while the control panel is out over
        // their corner
        active: win.focused && !win.fullscreen && !(controls.isOpen && controls.fromTop && controls.atRight)
    }

    // A finger on a touchscreen. A finger hovers only while it's down, so
    // a hover strip brought a drawer out and put it away again at once:
    // each drawer has a touch zone at its place on the edge instead, and a
    // tap there or a stroke from it, any way, brings it out pinned, as if
    // opened by its shortcut; it stays until a tap elsewhere (the focus
    // grab above). The zones keep to the frame and the gap the windows
    // leave beside it (`touchDepth`), so they take no touch from a window.
    // Each only watches, over what it covers; what's under it still gets
    // the touch, but a slot there (the launcher's, the bay's keys) leaves
    // it to the zone (`fingered`), or the tap would also be its click and
    // put the drawer straight back. (Hyprland's gesture daemon leaves one
    // finger to the shell.) A stroke back to the edge off a plate puts the
    // dashboard and the launcher away.
    readonly property real touchDepth: thickness + Tokens.s(10)

    // the dashboard: on the top edge above it, or the top bar's pocket
    TouchSwipe {
        id: dashZone

        readonly property bool on: dash.available && !(win.barSide === "top" && !win.pocketed)

        width: !on ? 0 : win.barSide === "top" ? win.pocketFloor : Math.max(Tokens.s(240), dash.bodyWidth * 0.5)
        height: !on ? 0 : win.barSide === "top" ? win.topEdge : win.touchDepth
        x: dash.x + dash.centreX - width / 2
        direction: "any"
        onSwiped: openDash()
        onTapped: openDash()

        function openDash(): void {
            popouts.close();
            launcher.close();
            dash.open(-1, true);
        }
    }
    TouchSwipe {
        x: dash.x + dash.hitbox.x
        y: dash.y + dash.hitbox.y
        width: dash.hitbox.width
        height: dash.hitbox.height
        visible: dash.hitbox.visible
        direction: "up"
        distance: Tokens.s(60)
        onSwiped: dash.close(true)
    }

    // the launcher: on the bottom edge under it, or the bottom bar's
    // pocket (its slot there steps aside), back down from the plate, once
    // its list is at the top
    TouchSwipe {
        id: launcherZone

        readonly property bool on: Config.launcher.enabled && win.frameShown && !win.fullscreen && !(win.barSide === "bottom" && !win.pocketed)

        width: !on ? 0 : win.barSide === "bottom" ? win.pocketFloor : Math.max(Tokens.s(240), launcher.bodyWidth * 0.6)
        height: !on ? 0 : win.barSide === "bottom" ? win.bottomEdge : win.touchDepth
        x: launcher.x + launcher.centreX - width / 2
        y: win.height - height
        direction: "any"
        onTouchingChanged: launcher.fingered = touching
        onSwiped: openLauncher()
        onTapped: openLauncher()

        function openLauncher(): void {
            popouts.close();
            dash.close();
            emoji.close();
            tools.close();
            launcher.open();
        }
    }
    TouchSwipe {
        x: launcher.x + launcher.hitbox.x
        y: launcher.y + launcher.hitbox.y
        width: launcher.hitbox.width
        height: launcher.hitbox.height
        visible: launcher.hitbox.visible
        direction: "down"
        distance: Tokens.s(60)
        armed: launcher.listAtTop
        onSwiped: launcher.close(true)
    }

    // The control panel and the apparatus rack: their corner, a leg along
    // the top or bottom frame and a shorter one down the side (clear of
    // the slots and the bay's edge there). A stroke from it any way, or a
    // tap, brings the drawer out.
    component CornerZone: Item {
        id: zone

        property bool fromTop: false
        property bool atRight: true
        property bool on: true
        readonly property alias along: alongLeg
        readonly property alias side: sideLeg

        signal touched

        anchors.fill: parent

        TouchSwipe {
            id: alongLeg

            x: zone.atRight ? zone.width - width : 0
            y: zone.fromTop ? 0 : zone.height - height
            width: zone.on ? win.thickness + Tokens.s(110) : 0
            height: zone.on ? win.touchDepth : 0
            direction: "any"
            onSwiped: zone.touched()
            onTapped: zone.touched()
        }
        TouchSwipe {
            id: sideLeg

            x: zone.atRight ? zone.width - width : 0
            y: zone.fromTop ? alongLeg.height : zone.height - alongLeg.height - height
            width: zone.on ? win.touchDepth : 0
            height: zone.on ? Tokens.s(36) : 0
            direction: "any"
            onSwiped: zone.touched()
            onTapped: zone.touched()
        }
    }
    CornerZone {
        id: controlsZone

        fromTop: controls.fromTop
        atRight: controls.atRight
        on: Config.controls.enabled && win.frameShown && !win.fullscreen
        onTouched: {
            popouts.close();
            launcher.close();
            apps.close();
            controls.open(true);
        }
    }
    CornerZone {
        id: appsZone

        fromTop: apps.fromTop
        atRight: apps.atRight
        on: Config.apps.enabled && win.frameShown && !win.fullscreen
        onTouched: {
            popouts.close();
            launcher.close();
            controls.close();
            apps.open(true);
        }
    }

    // the control panel and the apparatus rack: a stroke on the plate
    // back toward the frame it came out of puts it away (armed only where
    // its rows can't scroll that way)
    TouchSwipe {
        x: controls.x + controls.hitbox.x
        y: controls.y + controls.hitbox.y
        width: controls.hitbox.width
        height: controls.hitbox.height
        visible: controls.hitbox.visible && controls.isOpen
        direction: controls.fromTop ? "up" : "down"
        distance: Tokens.s(60)
        armed: controls.canStow
        onSwiped: controls.close()
    }
    TouchSwipe {
        x: apps.x + apps.hitbox.x
        y: apps.y + apps.hitbox.y
        width: apps.hitbox.width
        height: apps.hitbox.height
        visible: apps.hitbox.visible && apps.isOpen
        direction: apps.fromTop ? "up" : "down"
        distance: Tokens.s(60)
        armed: apps.canStow
        onSwiped: apps.close()
    }

    // the event log, the calculator and the timer: in from their slots in
    // the right frame, back out to the right off their plates
    TouchSwipe {
        x: win.barRight ? logHandle.x : log.handle.x - width + log.handle.width
        y: win.topInset + log.handle.y
        width: Math.max(log.handle.width, Tokens.s(12))
        height: log.handle.height
        visible: log.handle.width > 0
        direction: win.barRight ? "right" : "left"
        onSwiped: if (!log.isOpen)
            ShellState.logRequested(false)
    }
    TouchSwipe {
        x: logHitbox.x
        y: win.topInset + log.hitbox.y
        width: log.hitbox.width
        height: log.hitbox.height
        visible: log.hitbox.visible
        direction: win.barRight ? "left" : "right"
        distance: Tokens.s(60)
        onSwiped: log.close()
    }
    TouchSwipe {
        x: calc.atTop ? calc.handle.x : win.barRight ? calcHandle.x : calc.handle.x - width + calc.handle.width
        y: win.topInset + calc.handle.y
        width: calc.atTop ? calc.handle.width : Math.max(calc.handle.width, Tokens.s(12))
        height: calc.atTop ? Math.max(calc.handle.height, Tokens.s(12)) : calc.handle.height
        visible: calc.handle.width > 0
        direction: calc.atTop ? "down" : win.barRight ? "right" : "left"
        onSwiped: if (!calc.isOpen)
            ShellState.calcRequested(false)
    }
    TouchSwipe {
        x: calcHitbox.x
        y: win.topInset + calc.hitbox.y
        width: calc.hitbox.width
        height: calc.hitbox.height
        visible: calc.hitbox.visible
        direction: calc.atTop ? "up" : win.barRight ? "left" : "right"
        distance: Tokens.s(60)
        onSwiped: calc.close(true)
    }
    TouchSwipe {
        x: chrono.atTop ? chrono.handle.x : win.barRight ? chronoHandle.x : chrono.handle.x - width + chrono.handle.width
        y: win.topInset + chrono.handle.y
        width: chrono.atTop ? chrono.handle.width : Math.max(chrono.handle.width, Tokens.s(12))
        height: chrono.atTop ? Math.max(chrono.handle.height, Tokens.s(12)) : chrono.handle.height
        visible: chrono.handle.width > 0
        direction: chrono.atTop ? "down" : win.barRight ? "right" : "left"
        onSwiped: if (!chrono.isOpen)
            ShellState.chronoRequested(false, "")
    }
    TouchSwipe {
        x: chronoHitbox.x
        y: win.topInset + chrono.hitbox.y
        width: chrono.hitbox.width
        height: chrono.hitbox.height
        visible: chrono.hitbox.visible
        direction: chrono.atTop ? "up" : win.barRight ? "left" : "right"
        distance: Tokens.s(60)
        onSwiped: chrono.close(true)
    }
    TouchSwipe {
        x: win.barRight ? assistHandle.x : assistant.handle.x - width + assistant.handle.width
        y: win.topInset + assistant.handle.y
        width: Math.max(assistant.handle.width, Tokens.s(12))
        height: assistant.handle.height
        visible: assistant.handle.width > 0
        direction: win.barRight ? "right" : "left"
        onSwiped: if (!assistant.isOpen)
            ShellState.assistantRequested(false, Assistant.wanted)
    }

    // While the bar is carried nothing it passes over opens: this lies
    // over everything and takes the hover from it all (Qt gives the hover
    // to the topmost item under the pointer and its parents only), so the
    // hover strips, slots and corners all let go.
    Item {
        anchors.fill: parent
        visible: win.barLifted

        HoverHandler {}
    }

    // Where the bar can stand, while it is lifted: a strip on each edge
    // as thick as the bar would be there, the nearest lit, and lit up
    // once the pointer is in it, where letting go drops the bar there.
    Item {
        id: barLanding

        anchors.fill: parent
        visible: opacity > 0
        opacity: win.barLifted ? 1 : 0

        Behavior on opacity {
            Anim {
                duration: Tokens.anim.fast
            }
        }

        Repeater {
            model: ["left", "right", "top", "bottom"]

            Rectangle {
                id: strip

                required property string modelData
                readonly property bool flat: modelData === "top" || modelData === "bottom"
                readonly property bool lit: win.barTarget === modelData
                readonly property bool home: win.barSide === modelData
                readonly property real across: Tokens.s(Math.max(40, flat ? Config.bar.height : Config.bar.width))

                x: modelData === "right" ? barLanding.width - width : 0
                y: modelData === "bottom" ? barLanding.height - height : 0
                width: flat ? barLanding.width : across
                height: flat ? across : barLanding.height
                z: lit ? 1 : 0
                // brighter once letting go there would drop it
                color: Qt.alpha(Colours.tertiary, !lit ? 0 : win.barInReach ? 0.3 : 0.1)
                border.width: Math.max(1, Tokens.s(lit ? 2 : 1))
                border.color: Qt.alpha(Colours.tertiary, lit ? 1 : 0.5)

                Behavior on color {
                    CAnim {}
                }

                Txt {
                    anchors.centerIn: parent
                    rotation: strip.flat ? 0 : strip.modelData === "left" ? -90 : 90
                    label: true
                    visible: strip.lit
                    color: Colours.tertiary
                    font.pixelSize: Tokens.font.body
                    text: strip.home ? "BAR STAYS " + strip.modelData : "BAR TO " + strip.modelData
                }
            }
        }
    }

    // The bar carried by the pointer: a copy of it, drawn as it will stand
    // on the edge it would drop on, the one lit. Taken off its edge it
    // shrinks as it comes away, and goes with the pointer; turned towards
    // another edge it swings round to lie as it would there (its first
    // entry first); brought up to that edge it grows back to its full
    // length and settles into its place there, so it is placed already
    // when it is let go in the lit strip. (Made as the bar is pressed,
    // little by little, to be there when it lifts; nothing on it takes the
    // pointer.)
    Loader {
        id: barGhost

        anchors.fill: parent
        active: win.barHeld || win.barLifted
        asynchronous: true
        visible: win.barLifted && status === Loader.Ready

        sourceComponent: Item {
            id: carry

            readonly property point at: win.barCarryAt
            readonly property string side: win.barTarget
            readonly property bool flat: side === "top" || side === "bottom"
            readonly property real across: Tokens.bar.widthOf(flat)
            // its place on that edge
            readonly property rect dock: side === "left" ? Qt.rect(0, 0, across, height) : side === "right" ? Qt.rect(width - across, 0, across, height) : side === "top" ? Qt.rect(0, 0, width, across) : Qt.rect(0, height - across, width, across)
            // how far the pointer is out past where the bar would reach
            readonly property real off: (side === "left" ? at.x : side === "right" ? width - at.x : side === "top" ? at.y : height - at.y) - across
            // 0 well away from the edge .. 1 at it, eased; let go, it runs
            // on to 1 (barSnap)
            readonly property real near: {
                const t = Math.max(0, Math.min(1, 1 - off / Tokens.s(280)));
                const eased = t * t * (3 - 2 * t);
                return eased + (1 - eased) * win.barSnap;
            }
            readonly property real least: 0.3

            anchors.fill: parent

            // swung round, from lying the other way, when it turns to an
            // edge across from the last
            onFlatChanged: {
                swing.stop();
                plate.rotation = flat ? 90 : -90;
                swing.start();
            }

            NumberAnimation {
                id: swing

                target: plate
                property: "rotation"
                to: 0
                duration: 420 * Tokens.anim.speed
                easing.type: Easing.OutBack
            }

            Item {
                id: plate

                width: carry.dock.width
                height: carry.dock.height
                // centred on the pointer, drawn into its place as it nears
                x: carry.at.x + (carry.dock.x + carry.dock.width / 2 - carry.at.x) * carry.near - width / 2
                y: carry.at.y + (carry.dock.y + carry.dock.height / 2 - carry.at.y) * carry.near - height / 2
                scale: carry.least + (1 - carry.least) * carry.near
                layer.enabled: true
                layer.smooth: true
                layer.mipmap: true

                Rectangle {
                    anchors.fill: parent
                    color: Colours.frame
                    border.width: Math.max(1, Tokens.s(1.5) / plate.scale)
                    border.color: Colours.alpha(Colours.tertiary, 0.85)
                }

                Bar {
                    anchors.fill: parent
                    enabled: false
                    horizontal: carry.flat
                    side: carry.side
                    screen: win.screen
                    monitor: win.monitor
                    popouts: popouts
                }
            }
        }
    }

    Shortcut {
        enabled: popouts.pinned
        sequence: "Escape"
        onActivated: popouts.close()
    }
}
