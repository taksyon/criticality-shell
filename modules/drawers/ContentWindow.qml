pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.config
import qs.services
import qs.components
import qs.modules.bar
import qs.modules.calculator
import qs.modules.chrono
import qs.modules.popouts
import qs.modules.dashboard
import qs.modules.osd
import qs.modules.planner
import qs.modules.launcher
import qs.modules.controls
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
    readonly property bool barOpen: barEnabled && (persistent || barHover.hovered || popouts.isOpen)
    property real barReveal: barOpen ? 1 : 0
    // (fullscreen scales the whole of it, so the bar slides out rather than
    // folding into the frame first)
    readonly property real barWidth: frameReveal * (Tokens.border.thickness + (Tokens.bar.width - Tokens.border.thickness) * barReveal)

    // The space reserved for the frame and bar stays put through fullscreen.
    // A fullscreen window ignores it anyway, and Hyprland doesn't re-tile
    // the windows already there when it comes back: dropping it for
    // fullscreen left them stretched behind the bar afterwards, until the
    // workspace was switched.
    readonly property int exclusiveLeft: barEnabled && persistent ? Tokens.bar.width : Tokens.border.thickness
    readonly property int exclusiveOther: Tokens.border.thickness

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
    readonly property bool wantsKeyboard: (popouts.pinned && !popouts.locked) || dash.wantsKeyboard || launcher.wantsKeyboard || controls.pinned || emoji.isOpen || log.isOpen || tools.isOpen || calc.wantsKeyboard || chrono.wantsKeyboard || planner.wantsKeyboard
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
            item: osd.hitbox
        }
        Region {
            item: osd.trigger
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
            item: emoji.hitbox
        }
        Region {
            item: log.hitbox
        }
        Region {
            item: log.handle
        }
        Region {
            item: calc.hitbox
        }
        Region {
            item: calc.handle
        }
        Region {
            item: chrono.hitbox
        }
        Region {
            item: chrono.handle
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
            emoji.close();
            log.close();
            tools.close();
            calc.close(true);
            chrono.close(true);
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
        active: win.wantsKeyboard
        windows: [win, Osk.window, ShellState.cheatsheetWindow].filter(w => w)
        onCleared: {
            popouts.close();
            dash.close();
            // (after the dashboard, so it goes back into the frame with it
            // and not into a panel that is leaving)
            planner.close();
            launcher.close();
            controls.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close();
            chrono.close();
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
            if (toggle)
                controls.toggle();
            else
                controls.open(true);
        }

        function onControlsCloseRequested(): void {
            controls.close();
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
            calc.close();
            chrono.close();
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
            if (!(popouts.pinned || (dash.isOpen && (dash.pinned || dash.locked)) || launcher.isOpen || controls.pinned || emoji.isOpen || log.isOpen || tools.isOpen || calc.isOpen || chrono.isOpen))
                return;
            popouts.close(true);
            dash.close(true);
            launcher.close(true);
            controls.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close(true);
            chrono.close(true);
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
            if (toggle)
                chrono.toggle(mode);
            else
                chrono.open(mode);
        }

        function onChronoCloseRequested(): void {
            chrono.close(true);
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
    }

    Frame {
        anchors.fill: parent
        visible: win.frameShown
        leftEdge: win.barWidth
        thickness: win.thickness
        openings: [popouts.hitbox, dash.hitbox, osd.hitbox, launcher.hitbox, controls.hitbox, emoji.hitbox, log.hitbox, calc.hitbox, chrono.hitbox, log.tag, calc.tag, chrono.tag]
    }

    // under the drawers: they come out over it
    SpecialSign {
        id: specialSign

        anchors.fill: parent
        monitor: win.monitor
        leftEdge: win.barWidth
        thickness: win.thickness
        suppressed: win.fullscreen || !Hypr.available
    }

    Item {
        id: barArea

        width: win.barWidth
        height: parent.height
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

            x: win.barWidth - width
            width: Tokens.bar.width
            height: parent.height
            screen: win.screen
            monitor: win.monitor
            popouts: popouts
            opacity: win.barReveal
            // hidden once off the screen: its core would go on redrawing
            // the window under a fullscreen game
            visible: win.barReveal > 0 && win.frameShown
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
        leftEdge: win.barWidth
        thickness: win.thickness
        available: Config.dashboard.enabled && !win.fullscreen
        held: planner.isOpen
    }

    Osd {
        id: osd

        anchors.fill: parent
        thickness: win.thickness
        follows: win.focused
        // the audio popout shows the volume itself; the log covers it
        quiet: popouts.current === "audio" || log.isOpen
    }

    Launcher {
        id: launcher

        anchors.fill: parent
        leftEdge: win.barWidth
        thickness: win.thickness
    }

    Controls {
        id: controls

        anchors.fill: parent
        thickness: win.thickness
    }

    EmojiPicker {
        id: emoji

        anchors.fill: parent
        leftEdge: win.barWidth
        thickness: win.thickness
    }

    Log {
        id: log

        anchors.fill: parent
        thickness: win.thickness
    }

    Calculator {
        id: calc

        anchors.fill: parent
        thickness: win.thickness
        // below the gauges' drawer, clear of its plate and hover strip
        handleY: osd.centreY + Math.max(Tokens.s(160) / 2, osd.bodyHeight / 2 + osd.gusset) + Tokens.s(24)
    }

    // the timer and stopwatch: their slot under the calculator's
    Chronometer {
        id: chrono

        anchors.fill: parent
        thickness: win.thickness
        handleY: calc.handle.y + calc.handle.height + Tokens.s(10)
    }

    // over the drawers: it comes off the dashboard
    Planner {
        id: planner

        anchors.fill: parent
        leftEdge: win.barWidth
        thickness: win.thickness
        available: Config.calendar.enabled && !win.fullscreen
        originItem: dash.calendarPanel
    }

    // floats over the drawers, under the toasts
    Toolbox {
        id: tools

        anchors.fill: parent
        leftEdge: win.barWidth
    }

    ToastStack {
        id: toastStack

        anchors.fill: parent
        leftEdge: win.barWidth
        thickness: win.thickness
        active: win.focused
        fullscreen: win.fullscreen
        avoid: popouts.hitbox
    }

    Popups {
        id: notifPopups

        anchors.fill: parent
        thickness: win.thickness
        active: win.focused && !win.fullscreen
    }

    Shortcut {
        enabled: popouts.pinned
        sequence: "Escape"
        onActivated: popouts.close()
    }
}
