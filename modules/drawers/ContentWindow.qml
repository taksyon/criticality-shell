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
import qs.modules.editor
import qs.modules.bay
import qs.modules.calculator
import qs.modules.checklist
import qs.modules.chrono
import qs.modules.popouts
import qs.modules.dashboard
import qs.modules.osd
import qs.modules.launcher
import qs.modules.controls
import qs.modules.apps
import qs.modules.emoji
import qs.modules.handover
import qs.modules.notifications
import qs.modules.toasts
import qs.modules.tools

// One full-screen, click-through layer per screen. It draws the frame, the
// bar, the popouts, the dashboard, the level gauges, the launcher, the
// control panel, the emoji picker, the notification log, the tool rack and
// the notification popups; the input mask covers only the bar, whatever is out,
// and the strips of frame (top, right, bottom right) that bring the
// dashboard, the gauges and the control panel out.
//
// The panels (the plates above, from the bar's popouts to the tool rack)
// lie over each other in the order they were actuated, the last on top
// (services/Stacking): each takes its z from there, between the frame
// and bar under them all (z -2) and what stays over them all at z 0,
// declared after them: the service bay's rail, the toasts, the
// notification popups, the touch zones and the carried bar. A panel's own
// trays and tags are its children, so they go with it.
PanelWindow {
    id: win

    property bool barEnabled: true

    // (the windows left open at a restart wait for the bar)
    onBackingWindowVisibleChanged: if (backingWindowVisible)
        Windows.framed = true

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
    readonly property bool barOpen: barEnabled && (persistent || popouts.isOpen || barTouched || (drawerOut ? barKept || (barPointed && drawerStays) : barPointed))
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
        return off <= Tokens.bar.widthOn(screenName, flat) + barSnapReach;
    }
    readonly property real barSnapReach: Tokens.s(200)
    // let go: the carried bar runs on into its place (0 .. 1), then the
    // bar stands there
    property real barSnap: 0
    property bool barDropping: false
    property real barReveal: barOpen ? 1 : 0
    // it is on its way out of the frame, or back in
    readonly property bool barMoving: barStroke.running

    // A tucked bar and the drawer on its edge (the dashboard at the top, the
    // launcher at the bottom) are both brought out by the pointer on that
    // edge, so they take turns. The drawer's own stretch of the bare frame
    // brings the drawer alone, out of the frame (`drawerFree`) at the place
    // it has out of the bar (`drawerAt`); the rest brings the bar. While the bar moves
    // the strip in its pocket is off, and a drawer that came out of the bar
    // keeps the bar out with it (`barKept`), as the pointer going onto the
    // plate leaves the bar. A drawer out of the bare frame keeps its place
    // whatever the bar does: one the pointer brought holds the bar in until
    // it has gone, and under one that stays (`drawerStays`) the bar comes
    // out with the plate lying over it.
    readonly property Item edgeDrawer: barSide === "top" ? dash : barSide === "bottom" ? launcher : null
    readonly property bool drawerStays: !!edgeDrawer && (edgeDrawer.pinned || edgeDrawer.locked)
    property bool drawerOut: false
    property bool drawerFree: false
    property bool barKept: false
    // no bar on its edge now, only the frame
    readonly property bool barAway: barReveal === 0 && !barOpen
    // the drawer goes by the frame, not by the bar or its pocket
    readonly property bool drawerBare: drawerOut ? drawerFree : barAway
    // its strip and slot wait
    readonly property bool drawerWaits: barLifted || (barMoving && !drawerOut)

    // (all told at once, so the bar is never asked about a drawer that is
    // out and not yet known to be free of it)
    function markDrawer(): void {
        const out = !!edgeDrawer && (edgeDrawer.isOpen || edgeDrawer.reveal > 0);
        if (out === drawerOut)
            return;
        if (out) {
            drawerFree = barReveal < 0.99;
            barKept = !drawerFree;
        }
        drawerOut = out;
    }
    onEdgeDrawerChanged: {
        drawerOut = false;
        markDrawer();
    }
    // the bar called out or sent away by its key while the drawer is out:
    // the drawer goes along with it, as it stands on it
    onPersistentChanged: {
        barKept = persistent;
        if (persistent)
            drawerFree = false;
    }
    onBarAwayChanged: if (barAway && drawerOut)
        drawerFree = true

    // The pointer is on the bar, or on the drawer's strip in its pocket,
    // which lies over the bar and takes the hover from it. Told once both
    // have heard of a move from the one to the other, or the bar would
    // start back in between.
    property bool barPointed: false
    readonly property bool barPointedNow: barHover.hovered || (barReveal > 0 && ((barSide === "top" && dash.triggerHovered) || (barSide === "bottom" && launcher.slotHovered)))
    onBarPointedNowChanged: Qt.callLater(win.markPointed)
    function markPointed(): void {
        barPointed = barPointedNow;
    }
    // (fullscreen scales the whole of it, so the bar slides out rather than
    // folding into the frame first)
    readonly property real barWidth: frameReveal * (Tokens.border.thickness + (barAcross - Tokens.border.thickness) * barReveal)
    // The bar stands on one edge of the screen (bar.side): left, right,
    // top or bottom; `barWidth` is how far it reaches in from that edge.
    // The drawers are laid out in an area cut short by the insets, so those
    // hanging from the bar's edge (the gauges, log, calculator, timer and
    // checklist on the right; the dashboard at the top; the launcher, apparatus rack and
    // control panel at the bottom) come out from under it as they would
    // from the frame; on the other edges nothing moves. Those on the left
    // take `leftEdge`.
    // This screen's own where bar.screens gives it one (`side`, `width`,
    // `height`), else everyone's: everything in this window that goes by
    // the bar's edge or size reads these, never Config.bar or Tokens.bar.
    readonly property string screenName: screen?.name ?? ""
    readonly property string barSide: Tokens.bar.sideOn(screenName)
    // the bar's thickness across its edge, all the way out
    readonly property int barAcross: Tokens.bar.widthOn(screenName, barHorizontal)
    readonly property bool barRight: barSide === "right"
    readonly property bool barHorizontal: barSide === "top" || barSide === "bottom"
    readonly property real leftEdge: barSide === "left" ? barWidth : thickness
    readonly property real rightEdge: barSide === "right" ? barWidth : thickness
    readonly property real topEdge: barSide === "top" ? barWidth : thickness
    readonly property real bottomEdge: barSide === "bottom" ? barWidth : thickness
    readonly property real rightInset: rightEdge - thickness
    readonly property real topInset: topEdge - thickness
    readonly property real bottomInset: bottomEdge - thickness

    // The bar has a pocket where its spacer lies, between the workspaces
    // (the window's name, up a narrow bar) and the tray: its edge angles
    // back towards the frame there and
    // out again (Frame), in two steps with a ledge between. Along the top
    // or bottom it reaches the frame, and the drawer on that edge comes
    // out of it, the dashboard under a top bar and the launcher over a
    // bottom one: its hover strip and slot in the frame at the pocket's
    // floor. As the plate comes out the pocket closes over, so it comes
    // out of a straight edge. Up a side it is only a channel, as deep
    // whatever the bar's width (so a wide bar isn't split in two), with a
    // vent grille across its floor (in the bar beside it on a wide bar,
    // where the active window's legend stands in the channel, if it is
    // drawn there). Along the
    // top or bottom the legend hangs in the pocket like a tab on the
    // drawer, fading as the pocket closes over (Bar). No pocket where the
    // spacer leaves too little room between the slants for a drawer,
    // along the top or bottom; up a side a short spacer makes a shallower
    // cut.
    readonly property real pocketReach: barHorizontal ? barWidth - thickness : Math.min(barWidth - thickness, Tokens.s(32))
    // the ledge between each side's two slants
    readonly property real pocketStep: Tokens.s(10)
    // Up a side the slants stand at 45°. Along the top or bottom they stand
    // at 45° on a bar of the usual height (bar.height 44), steepening as
    // it is made taller, to square to the edge at 120, so the deeper pocket
    // still leaves the drawer room. `pocketRun`: along the edge per pixel
    // deep.
    readonly property real pocketAngle: barHorizontal ? 45 + 45 * Math.max(0, Math.min(1, (Tokens.bar.sizeOn(screenName, true) - 44) / (120 - 44))) : 45
    readonly property real pocketRun: pocketAngle >= 90 ? 0 : 1 / Math.tan(pocketAngle * Math.PI / 180)
    readonly property real pocketFloor: bar.pocketTo - bar.pocketFrom - 2 * (pocketReach * pocketRun + pocketStep)
    readonly property bool pocketed: barEnabled && BarLayout.entries(win.screen?.name ?? "").includes("spacer") && (barHorizontal ? pocketFloor >= Tokens.s(160) : bar.pocketTo - bar.pocketFrom >= Tokens.s(64))
    readonly property real pocketCentre: (bar.pocketFrom + bar.pocketTo) / 2
    // Where the drawer on the bar's edge comes out, along it: the middle of
    // the pocket, with the bar tucked away too, or it would come out in one
    // place through the bar and in another through the bare frame. -1 (its
    // own place, the middle of the screen) where the bar, out, has none.
    readonly property real drawerAt: {
        if (!barHorizontal || !barEnabled || !BarLayout.entries(win.screen?.name ?? "").includes("spacer"))
            return -1;
        const cut = 2 * ((barAcross - Tokens.border.thickness) * pocketRun + pocketStep);
        return bar.gapTo - bar.gapFrom - cut >= Tokens.s(160) ? (bar.gapFrom + bar.gapTo) / 2 : -1;
    }
    // A panel of the bar hangs from the bar's edge at its full width.
    // Where that is across the pocket's mouth (the window's panel under
    // its legend, the bar's menu; up a side, a lamp's panel beside a
    // slant) it would hang over a gap, so the pocket closes over while
    // such a panel is out, as it does for the drawers, and the panel joins
    // a straight edge. Along the top or bottom a lamp's panel keeps clear
    // of the mouth (Popouts' `beside`). One too wide for the room there
    // reaches over the mouth's end: that end draws in to the plate
    // (`mouthFrom`, `mouthTo`: what the frame cuts) and the rest of the
    // pocket stays as it is, as long as the window's legend and a drawer's
    // floor still fit; else it closes over too (`panelShuts`).
    // `panelOver` eases the change when an open panel moves along
    // the bar onto the mouth or off it. The window's legend stays where
    // it stands meanwhile, on the bar now and not in a cut (it is what
    // its own panel hangs from, and what puts it away): only a drawer
    // coming out fades it (`drawerShut`, which is what the bar is told).
    readonly property bool panelOnPocket: pocketed && popouts.alongTo > bar.pocketFrom && popouts.alongFrom < bar.pocketTo
    readonly property bool panelShuts: {
        if (!panelOnPocket)
            return false;
        const head = popouts.alongFrom <= bar.pocketFrom;
        if (!barHorizontal || head === popouts.alongTo >= bar.pocketTo)
            return true;
        const slant = pocketReach * pocketRun + pocketStep;
        const from = (head ? popouts.alongTo : bar.pocketFrom) + slant;
        const to = (head ? bar.pocketTo : popouts.alongFrom) - slant;
        const half = bar.legendLength / 2 + Tokens.s(12);
        return to - from < Tokens.s(160) || from > pocketCentre - half || to < pocketCentre + half;
    }
    // (by where the plate is now, so the end goes along with one gliding,
    // and as the pocket shuts: well before the plate is out)
    readonly property real mouthFrom: !barHorizontal || !pocketed || popouts.nowFrom > bar.pocketFrom || popouts.nowTo >= bar.pocketTo ? bar.pocketFrom : bar.pocketFrom + Math.max(0, popouts.nowTo - bar.pocketFrom) * Math.min(1, 2.5 * popouts.reveal)
    readonly property real mouthTo: !barHorizontal || !pocketed || popouts.nowTo < bar.pocketTo || popouts.nowFrom <= bar.pocketFrom ? bar.pocketTo : bar.pocketTo - Math.max(0, bar.pocketTo - popouts.nowFrom) * Math.min(1, 2.5 * popouts.reveal)
    property real panelOver: panelShuts ? 1 : 0
    readonly property real drawerShut: Math.min(1, 2.5 * Math.max(0, barSide === "top" ? dash.reveal : barSide === "bottom" ? launcher.reveal : 0))
    readonly property real pocketShut: Math.max(drawerShut, Math.min(1, panelOver * 2.5 * popouts.reveal))

    // (eased only while a plate that is out glides along the bar, as the
    // plate's own place is: one coming out from shut is where it is at
    // once, and so is this)
    Behavior on panelOver {
        enabled: popouts.reveal > 0.99
        Anim {
            duration: Tokens.anim.normal
        }
    }

    // The space reserved for the frame and bar stays put through fullscreen.
    // A fullscreen window ignores it anyway, and Hyprland doesn't re-tile
    // the windows already there when it comes back: dropping it for
    // fullscreen left them stretched behind the bar afterwards, until the
    // workspace was switched.
    readonly property int exclusiveBar: barEnabled && persistent ? barAcross : Tokens.border.thickness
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
    // down; the keyboard and the focus grab are kept through it.) Which
    // plates want it: their entries' `wantsKeys` (services/ShellPlates.qml).
    readonly property bool wantsKeyboard: anyPlate("wantsKeys") || (barTouch.touching && barTouch.wasPinned)
    WlrLayershell.keyboardFocus: wantsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // the pointer is on the bar or a plate (Hypr.pressedAway)
    HoverHandler {
        onHoveredChanged: Hypr.overFrame(win.monitor?.name ?? "", hovered)
    }

    // where a text field's menu is while one is up (FieldMenu sets it)
    property rect menuBox: Qt.rect(0, 0, 0, 0)
    Item {
        id: menuHitbox

        x: win.menuBox.x
        y: win.menuBox.y
        width: win.menuBox.width
        height: win.menuBox.height
    }

    mask: Region {
        item: barArea

        Region {
            item: menuHitbox
        }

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
            item: checklistHitbox
        }
        Region {
            item: checklistHandle
        }
        Region {
            item: handover.hitbox
        }
        Region {
            item: assistHitbox
        }
        Region {
            item: benchHit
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
            item: bayEditbox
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
        Anim {
            id: barStroke

            duration: Tokens.anim.spatial
        }
    }
    onBarOpenChanged: Qt.callLater(win.soundBar)

    // The bar coming out of the frame, or going back into it, for the
    // pointer or a key. Not for a panel that takes it along (the panel has
    // its own stroke), nor with the whole frame (below), nor while the bar
    // is in the hand; a pointer that only brushes the edge turns it round
    // half way, which is silent as a drawer's short stroke is.
    function soundBar(): void {
        if (barLifted || frameReveal < 1 || (barOpen ? popouts.isOpen || barReveal > 0.5 : popouts.reveal > 0 || barReveal < 0.5))
            return;
        const out = Sounds.pick("bar-out", "slide"), back = Sounds.pick("bar-in", "slide");
        Sounds.stop(barOpen ? back : out);
        Sounds.leadMove(barOpen ? out : back);
    }

    // The bar in the hand hums along, and falls silent however it is let
    // go: the button, a window going fullscreen under it, the session
    // locking, this screen going. Taken off the bar with a panel out, the
    // panel goes without a sound of its own.
    readonly property bool barInHand: barLifted && barHeld && barSnap === 0 && !fullscreen && !ShellState.sessionLocked
    onBarInHandChanged: {
        if (barInHand) {
            Sounds.carry("bar-carry", 0.35);
            Sounds.hush("bar-carry");
        } else {
            Sounds.stop("bar-carry");
        }
    }
    Component.onDestruction: if (barInHand)
        Sounds.stop("bar-carry")
    // nothing stays open over a fullscreen window (each plate as its
    // entry's `fullscreenAway` says; the dashboard goes by its `available`)
    // (and the frame folding away, or back, speaks for them all; not
    // where a workspace's detent just did: a special one put over it)
    onFullscreenChanged: {
        if (Date.now() - Sounds.detentAt > 300) {
            const away = Sounds.pick("frame-in", "panel-in"), back = Sounds.pick("frame-out", "panel-out");
            Sounds.stop(fullscreen ? back : away);
            Sounds.leadMove(fullscreen ? away : back);
        }
        if (fullscreen)
            everyPlate("fullscreenAway");
    }

    Behavior on frameReveal {
        NumberAnimation {
            duration: 600 * Tokens.anim.speed
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Tokens.anim.curve
        }
    }

    // a click anywhere else closes a pinned popout (session, tray menu), the
    // launcher, or raises a pinned dashboard (not a locked one); so does a
    // wheel there (wheelAway below)
    // (the on-screen keyboard is let through: it types into the launcher or
    // the emoji picker. So is the cheatsheet, which lies over all this: a
    // click beside it puts only the card away, the next one the rest)
    // (and through the rest of a wheel stroke that put them away: see
    // WheelAway)
    // (not while the assistant's window shuts for its plate: on Hyprland
    // that would end the grab at once, Assistant.dock)
    readonly property bool grabbing: (wantsKeyboard && !Assistant.docking) || bay.held || wheelAway.swallowing
    HyprlandFocusGrab {
        active: win.grabbing
        // (and the pick mode's panes: a press on its card is no click away)
        windows: [win, Osk.window, ShellState.cheatsheetWindow, ...PickMode.panes].filter(w => w)
        // (each plate as its entry's `clickedAway` says: the bench lets
        // go of the keyboard)
        onCleared: win.everyPlate("clickedAway")
    }

    // keep awake (the control panel): an idle daemon that honours
    // inhibitors (hypridle does) holds off while it's on
    IdleInhibitor {
        window: win
        enabled: KeepAwake.active
    }

    // The slots of the calculator, the timer and the checklist stand in a
    // run under the gauges (down the tool edge, or along the top frame
    // under a bottom bar), in the order the tools are asked for
    // (border.toolsOrder), one left out of the frame closing the run up.
    // The drawer whose slot comes before a tool's, or null for the first.
    function slotBefore(tool: string): Item {
        const drawers = {
            calc: calc,
            timer: chrono,
            checklist: checklist
        };
        const run = FrameTools.shown.filter(k => drawers[k] !== undefined);
        const at = run.indexOf(tool);
        return at > 0 ? drawers[run[at - 1]] : null;
    }
    // below the gauges' drawer, clear of its plate and hover strip, or
    // under the slot before
    function slotY(tool: string): real {
        const before = slotBefore(tool);
        return before ? before.handle.y + before.handle.height + Tokens.s(10) : osd.centreY + Math.max(Tokens.s(160) / 2, osd.bodyHeight / 2 + osd.gusset) + Tokens.s(24);
    }
    function slotX(tool: string): real {
        const before = slotBefore(tool);
        return before ? before.handle.x + before.handle.width + Tokens.s(14) : win.leftEdge + Tokens.border.rounding + Tokens.s(40);
    }

    // The frame's plates by their key in services/ShellPlates.qml: the
    // same keys, in its order (tools/rig/checks/check_plates.py holds the
    // two together). The one place here that names every plate.
    readonly property var plateItems: ({
            popouts: popouts,
            dashboard: dash,
            launcher: launcher,
            controls: controls,
            apps: apps,
            emoji: emoji,
            log: log,
            tools: tools,
            calc: calc,
            chrono: chrono,
            checklist: checklist,
            handover: handover,
            bench: bench,
            assistant: assistant,
            bay: bay,
            levels: osd
        })

    // The panels that stack (Stacking), by name, each with its plate
    // (`hitbox`) and `isOpen`: the registry's that stack.
    readonly property var panels: {
        const m = {};
        for (const p of ShellPlates.stacked)
            m[p.key] = plateItems[p.key];
        return m;
    }

    // what a panel puts out past its plate (its entry's `trays`): the
    // dashboard's terminal and fuel channels' trays, a bar panel's tray
    // menus. Part of it for a press (Raise) and for what lies over what
    // (`covered`).
    readonly property var trays: {
        const m = {};
        for (const p of ShellPlates.all.filter(p => p.trays))
            m[p.key] = p.trays(plateItems[p.key]);
        return m;
    }

    // a panel's z: from -1 (never actuated) up to just under 0
    function layer(name: string): real {
        return -1 + Stacking.level(name) / 100;
    }

    // Every plate as its entry in services/ShellPlates.qml says for that
    // time ("dismiss", "clickedAway", "fullscreenAway"), in the registry's
    // order; a plate whose entry says nothing for it is left alone.
    function everyPlate(how: string): void {
        for (const p of ShellPlates.all.filter(p => p[how]))
            p[how](plateItems[p.key]);
    }

    // some plate's entry says so of it ("wantsKeys", "dismissable")
    function anyPlate(what: string): bool {
        return ShellPlates.all.some(p => !!p[what] && !!p[what](plateItems[p.key]));
    }

    // where a box is on the screen, or null while it has nothing out
    function boxRect(box: Item): var {
        if (!box?.visible || box.width <= 0 || box.height <= 0)
            return null;
        return box.mapToItem(null, 0, 0, box.width, box.height);
    }

    // where a panel's plate and trays are on the screen; none while it's away
    function plateRects(name: string): var {
        const p = panels[name];
        if (!p?.isOpen)
            return [];
        return [p.hitbox].concat(trays[name] ?? []).map(b => boxRect(b)).filter(r => r !== null);
    }

    // the panel is out and some panel over it lies across its plate or trays
    function covered(name: string): bool {
        const p = panels[name];
        const mine = plateRects(name);
        for (const k in panels) {
            const q = panels[k];
            if (q === p || q.z <= p.z)
                continue;
            for (const s of plateRects(k))
                for (const r of mine)
                    if (s.x < r.x + r.width && r.x < s.x + s.width && s.y < r.y + r.height && r.y < s.y + s.height)
                        return true;
        }
        return false;
    }

    // Something this window draws over the plate `name` lies across `r`, a
    // rect on the screen: a plate over it in the stack (out or on its way
    // in), one of its own trays, or what lies over every plate (the service
    // bay's rail, the toasts, the notification popups, the bar while it is
    // carried). A small window laid over this one (components/
    // AmbientWindow.qml) would hide what lies there, so what such a window
    // shows over a plate (the dashboard's core) goes back into this window
    // while this holds. For a binding: it reads each box's size and where
    // it and the items it lies in are, so the binding looks again as any
    // of them moves, grows or goes (mapToItem alone follows nothing).
    function coveredAt(name: string, r: rect): bool {
        if (barLanding.visible || barGhost.visible || barDropping)
            return true;
        const mine = plateItems[name];
        const boxes = (trays[name] ?? []).slice();
        // The toasts and the popups card by card, as each is drawn: a card
        // going away slides on out (the toasts' down, by their `lift`) after
        // the list has let go of it, and its box has shrunk at once.
        for (const list of [toastStack.hitbox, notifPopups.hitbox]) {
            const cards = list.contentItem.children;
            for (let i = 0; i < cards.length; i++) {
                const card = cards[i];
                card.lift;
                if (card.opacity > 0)
                    boxes.push(card);
            }
        }
        for (const k in plateItems) {
            const q = plateItems[k];
            // (a tie in z is drawn in the order they are declared: counted
            // as over, which only costs the core its window a while)
            if (q && q !== mine && q.z >= mine.z)
                boxes.push(q.hitbox, ...(trays[k] ?? []));
        }
        for (const b of boxes) {
            if (!b?.visible || b.width <= 0 || b.height <= 0)
                continue;
            for (let i = b; i; i = i.parent) {
                i.x;
                i.y;
            }
            const s = b.mapToItem(null, 0, 0, b.width, b.height);
            if (s.x < r.x + r.width && r.x < s.x + s.width && s.y < r.y + r.height && r.y < s.y + s.height)
                return true;
        }
        return false;
    }

    // A panel's own shortcut, slot, bay key or IPC, while it is out: asked
    // to open, it comes up on top; toggled while another lies over it, it
    // comes up on top rather than going away (toggled again, it goes).
    // Says whether the toggle was spent on that. (Asked before the request
    // puts other panels away, which would uncover it.)
    function surface(name: string, toggle: bool): bool {
        if (!panels[name]?.isOpen || (toggle && !covered(name)))
            return false;
        Stacking.raise(name);
        return toggle;
    }

    // The calendar's window takes over from the month it was opened from
    // (the dashboard's, the bar clock's panel), which would lie over it:
    // they go, but for a locked one. The window comes up in front of you,
    // so only on the focused screen.
    Connections {
        target: Agenda

        function onWindowOpenChanged(): void {
            if (!Agenda.windowOpen || !win.focused)
                return;
            if (popouts.current === "clock")
                popouts.close();
            dash.close();
        }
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

        function onShowRequested(name: string): void {
            if (!win.focused || (popouts.current === name && (popouts.pinned || popouts.locked)))
                return;
            dash.close();
            launcher.close();
            popouts.openPinned(name, bar.anchorFor(name));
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
            const up = win.surface("dashboard", toggle);
            popouts.close();
            launcher.close();
            if (toggle && !up)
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
            const up = dash.termOpen && win.surface("dashboard", toggle);
            popouts.close();
            launcher.close();
            if (toggle && !up)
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
            const up = win.surface("launcher", toggle);
            popouts.close();
            dash.close();
            emoji.close();
            handover.close(true);
            tools.close();
            if (toggle && !up)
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
            const up = win.surface("controls", toggle);
            popouts.close();
            launcher.close();
            apps.close();
            if (toggle && !up)
                controls.toggle();
            else
                controls.open(true);
        }

        function onControlsCloseRequested(): void {
            controls.close();
        }

        function onAppsRequested(toggle: bool): void {
            if (!win.focused || win.fullscreen) {
                apps.close(true);
                return;
            }
            const up = win.surface("apps", toggle);
            popouts.close();
            launcher.close();
            controls.close();
            emoji.close();
            tools.close();
            if (toggle && !up)
                apps.toggle();
            else
                apps.open(true);
        }

        function onAppsCloseRequested(): void {
            apps.close(true);
        }

        function onEmojiRequested(toggle: bool, mode: string): void {
            if (!win.focused || win.fullscreen) {
                emoji.close();
                return;
            }
            const up = win.surface("emoji", toggle);
            popouts.close();
            launcher.close();
            handover.close(true);
            tools.close();
            if (toggle && !up)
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
            const up = win.surface("log", toggle);
            popouts.close();
            controls.close();
            apps.close();
            calc.close();
            chrono.close();
            checklist.close();
            assistant.close();
            if (toggle && !up)
                log.toggle();
            else
                log.open();
        }

        function onLogCloseRequested(): void {
            log.close();
        }

        // The close-window key (`panels dismiss`): a locked plate is left
        // out and doesn't count, so with only locked ones out the key goes
        // on to close the window; the soft closes below only take the
        // keyboard from a locked one.
        // (What counts is each entry's `dismissable` in
        // services/ShellPlates.qml, and the closes are their `dismiss`.)
        function onDismissRequested(): void {
            if (!win.focused)
                return;
            if (!win.anyPlate("dismissable"))
                return;
            win.everyPlate("dismiss");
            ShellState.dismissed++;
        }

        function onCalcRequested(toggle: bool): void {
            if (!win.focused || win.fullscreen) {
                calc.close(true);
                return;
            }
            const up = win.surface("calc", toggle);
            popouts.close();
            launcher.close();
            emoji.close();
            log.close();
            tools.close();
            chrono.close(true);
            checklist.close();
            assistant.close();
            if (toggle && !up)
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
            const up = win.surface("chrono", toggle);
            popouts.close();
            launcher.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close(true);
            checklist.close();
            assistant.close();
            if (toggle && !up)
                chrono.turn(mode);
            else
                chrono.show(mode);
        }

        function onChronoCloseRequested(): void {
            chrono.close(true);
        }

        // (the other tools' plates go as it comes, but one that is locked
        // only gives up the keyboard, and a locked checklist stays out as
        // they come: it is read beside what is being tried)
        function onChecklistRequested(toggle: bool): void {
            if (!win.focused || win.fullscreen) {
                checklist.close(true);
                return;
            }
            const up = win.surface("checklist", toggle);
            popouts.close();
            launcher.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close();
            chrono.close();
            assistant.close();
            if (toggle && !up)
                checklist.toggle();
            else
                checklist.open();
        }

        function onChecklistCloseRequested(): void {
            checklist.close(true);
        }

        // (it comes up where the launcher and the glyph register do)
        function onHandoverRequested(toggle: bool): void {
            if (!win.focused || win.fullscreen) {
                handover.close(true);
                return;
            }
            const up = win.surface("handover", toggle);
            popouts.close();
            launcher.close();
            emoji.close();
            tools.close();
            if (toggle && !up)
                handover.toggle();
            else if (!handover.isOpen)
                handover.open(Handover.quiet);
        }

        function onHandoverCloseRequested(): void {
            handover.close(true);
        }

        function onAssistantRequested(toggle: bool, tab: string): void {
            if (!win.focused || win.fullscreen) {
                assistant.close(true);
                return;
            }
            const up = win.surface("assistant", toggle);
            popouts.close();
            launcher.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close();
            chrono.close();
            checklist.close();
            if (toggle && !up)
                assistant.toggle(tab);
            else
                assistant.open(tab);
        }

        function onAssistantCloseRequested(): void {
            assistant.close(true);
        }

        // the editor's bench out of the assistant plate (brought out with
        // it, on the tab it was on), or back in
        function onEditorBenchRequested(toggle: bool, path: string): void {
            if (!win.focused || win.fullscreen)
                return;
            if (toggle && assistant.isOpen && assistant.benchOut) {
                assistant.benchOut = false;
                return;
            }
            popouts.close();
            launcher.close();
            emoji.close();
            log.close();
            tools.close();
            calc.close();
            chrono.close();
            checklist.close();
            if (!assistant.isOpen)
                assistant.open("");
            if (!assistant.isOpen)
                return;
            assistant.benchOut = true;
            // already out, with the window holding the editor: the path is
            // for the bench, so the bench takes it
            if (path && bench.out && !bench.seat.holds)
                bench.seat.take();
            bench.engage();
            if (path)
                Procedures.open(path, -1, 0);
        }

        function onToolsRequested(toggle: bool, page: string): void {
            if (!win.focused || win.fullscreen) {
                tools.close();
                return;
            }
            const up = win.surface("tools", toggle);
            popouts.close();
            dash.close();
            launcher.close();
            emoji.close();
            controls.close();
            apps.close();
            if (toggle && !up)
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
            else if (how === "edit")
                bay.edit();
            else
                bay.show(true);
        }
    }

    // A wheel beside every plate while the grab is held is a click away
    // too (Hyprland sends the frame the wheel wherever the pointer is
    // then). Under everything, so a plate that takes the wheel keeps it;
    // live only while the frame holds the grab, since only then can a
    // wheel come from outside the input mask. (Quickshell's own `active`
    // says whether the compositor has granted it, which a rig on sway
    // never does.)
    WheelAway {
        id: wheelAway

        objectName: "wheelAway"
        anchors.fill: parent
        z: -3
        enabled: win.grabbing
        mask: win.mask
        keyboardWanted: win.wantsKeyboard
        onAway: win.everyPlate("clickedAway")
    }

    // (the frame, its edge strips, the special sign and the bar: under the
    // panels, z -2; see the top)
    Frame {
        anchors.fill: parent
        z: -2
        visible: win.frameShown
        leftEdge: win.leftEdge
        rightEdge: win.rightEdge
        topEdge: win.topEdge
        bottomEdge: win.bottomEdge
        thickness: win.thickness
        pocket: win.pocketed ? win.barSide : ""
        pocketFrom: win.mouthFrom
        pocketTo: win.mouthTo
        pocketDepth: win.pocketReach * (1 - win.pocketShut)
        pocketDepthAtRest: win.pocketReach
        pocketFloorMin: bar.pocketFloorMin
        pocketRun: win.pocketRun
        pocketStep: win.pocketStep
        pocketLip: Tokens.s(6)
        pocketGrille: !win.barHorizontal
        pocketGrilleBeside: bar.legendStands
        openings: [popouts.hitbox, dash.hitbox, osdHitbox, launcher.hitbox, controls.hitbox, apps.hitbox, emoji.hitbox, logHitbox, calcHitbox, chronoHitbox, checklistHitbox, handover.hitbox, assistHitbox, logTag, calcTag, chronoTag, checklistTag, assistTag, bayHitbox, bayFlagbox]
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

        z: -2
        live: FrameTools.mode === "dark" && win.frameShown && !win.fullscreen && win.thickness > 2
        also: log.handle.hovered || assistant.handle.hovered || osd.triggerHovered || calc.handle.hovered || chrono.handle.hovered || checklist.handle.hovered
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

        z: -2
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
        z: -2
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

        z: -2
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
            width: win.barHorizontal ? parent.width : win.barAcross
            height: win.barHorizontal ? win.barAcross : parent.height
            across: win.barAcross
            horizontal: win.barHorizontal
            side: win.barSide
            screen: win.screen
            monitor: win.monitor
            popouts: popouts
            // the pocket the frame cuts, for the window's legend in it
            pocketed: win.pocketed
            pocketShut: win.drawerShut
            pocketRun: win.pocketRun
            pocketStep: win.pocketStep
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
                    // (a finger where the drawer comes out of the bare
                    // frame is the drawer's: its zone lies over this one)
                    if (!(win.barAway && (dashZone.touching || launcherZone.touching)))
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
                    // it runs home and seats (unseen under a fullscreen
                    // window)
                    if (!win.fullscreen)
                        Sounds.move("drop", 0.8);
                    barSnapping.restart();
                }
                function land(): void {
                    // (tucked away again, or out for the pointer on it, it
                    // has nothing to add to that)
                    Sounds.hush("drop");
                    win.barLifted = false;
                    win.barSnap = 0;
                    if (!win.barDropping)
                        return;
                    win.barDropping = false;
                    // a screen with a side of its own keeps the new one
                    // to itself (bar.screens)
                    if (BarLayout.ownPlace(win.screenName)) {
                        BarLayout.setPlace(win.screenName, "side", win.barTarget);
                        return;
                    }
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

    // A press anywhere on a panel's plate brings that panel up over the
    // others (Stacking), as a click does a window. One in each panel, over
    // everything on its plate, so it is shown the press first; it only
    // watches it (what's under it still gets the press, and the hover).
    // Over the plate (`hitbox`), or over one of its trays (`box`, one of
    // `trays`: the panel's own children, as the plate is).
    component Raise: Item {
        id: raise

        required property string name
        property Item box: parent ? parent.hitbox ?? null : null

        x: box?.x ?? 0
        y: box?.y ?? 0
        width: box?.width ?? 0
        height: box?.height ?? 0
        visible: box?.visible ?? false
        z: 1000

        PointHandler {
            acceptedButtons: Qt.AllButtons
            onActiveChanged: if (active)
                Stacking.raise(raise.name)
        }

        // A plate is solid: a press or a wheel on a bare part of it (its
        // rim, the room between two rows, a gusset) stops there, and does
        // not go on to the plate lying under it, which took it as its own
        // (a line of the checklist ticked through the audio panel). Under
        // everything on the plate, so each part of it still gets its own
        // first; over the same box as the watcher above. The hover it lets
        // through: the strips that wake the frame's edges lie under the
        // plates and go by it.
        MouseArea {
            objectName: "plateFloor"
            parent: raise.parent
            x: raise.x
            y: raise.y
            z: -1000
            width: raise.width
            height: raise.height
            visible: raise.visible
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }
    }

    // The window panel (the bar's active-window legend's, pinned or not)
    // put away: the drawer out of the bar's pocket is coming out where it
    // hangs.
    function dropWindowPanel(): void {
        if (popouts.current === "window")
            popouts.close(true);
    }

    Popouts {
        id: popouts

        anchors.fill: parent
        z: win.layer("popouts")
        barWidth: win.barWidth
        thickness: Math.max(win.thickness, Tokens.s(6))
        mouthFrom: win.barHorizontal && win.pocketed ? bar.pocketFrom : 0
        mouthTo: win.barHorizontal && win.pocketed ? bar.pocketTo : 0
        touched: win.barTouched
        screen: win.screen
        barHovered: barHover.hovered

        Raise {
            name: "popouts"
        }
        Raise {
            name: "popouts"
            box: popouts.overhangHitbox
        }
    }

    Dashboard {
        id: dash

        anchors.fill: parent
        z: win.layer("dashboard")
        // out of a top bar's pocket, or the bare frame of one tucked away
        // (see drawerBare)
        readonly property bool underBar: win.barSide === "top" && !win.drawerBare
        centreAt: win.barSide === "top" ? win.drawerAt : -1
        triggerLift: underBar ? win.topInset : 0
        triggerRoom: underBar && win.pocketed ? win.pocketFloor : -1
        stripless: underBar && !win.pocketed
        quiet: win.barSide === "top" ? win.drawerWaits : win.barLifted
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.barSide === "top" && !underBar ? 0 : win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge
        thickness: win.thickness
        available: Config.dashboard.enabled && !win.fullscreen
        // the window panel (the bar's active-window legend) goes as it
        // comes out: on a top bar it hangs where the dashboard comes down
        onTabChanged: if (isOpen || win.focused)
            ShellState.dashboardTab = tab
        onRevealChanged: win.markDrawer()
        onIsOpenChanged: {
            win.markDrawer();
            if (isOpen || win.focused)
                ShellState.dashboardOpen = isOpen;
            if (isOpen)
                win.dropWindowPanel();
        }

        Raise {
            name: "dashboard"
        }
        Raise {
            name: "dashboard"
            box: dash.trayHitbox
        }
        Raise {
            name: "dashboard"
            box: dash.channelsHitbox
        }
    }

    Launcher {
        id: launcher

        z: win.layer("launcher")
        edgeAwake: bottomSense.awake

        anchors.fill: parent
        // out of a bottom bar's pocket, or the bare frame of one tucked
        // away (see drawerBare)
        readonly property bool overBar: win.barSide === "bottom" && !win.drawerBare
        centreAt: win.barSide === "bottom" ? win.drawerAt : -1
        slotDrop: overBar ? win.bottomInset : 0
        slotRoom: overBar && win.pocketed ? win.pocketFloor : -1
        slotless: overBar && !win.pocketed
        quiet: win.barSide === "bottom" ? win.drawerWaits : win.barLifted
        surfaced: () => win.surface("launcher", true)
        // out of a bottom bar's pocket, it puts the window panel away as
        // the dashboard does out of a top one's
        onRevealChanged: win.markDrawer()
        onIsOpenChanged: {
            win.markDrawer();
            if (isOpen || win.focused)
                ShellState.launcherOpen = isOpen;
            if (isOpen && win.barSide === "bottom")
                win.dropWindowPanel();
        }
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.barSide === "bottom" && !overBar ? 0 : win.bottomInset
        leftEdge: win.leftEdge
        thickness: win.thickness

        Raise {
            name: "launcher"
        }
    }

    // The control panel and the apparatus rack live in hot corners away
    // from the bar: the control panel in the top corner across from a side
    // bar (top right under a bottom bar, bottom right under a top one), the
    // rack in the bottom corner on the same side (top left under a bottom
    // bar, bottom left under a top one).
    // the pointer on the service bay's edge or rail where that stretch of
    // frame lies beside a corner panel's plate (same side, overlapping):
    // the panel stays out under the rail
    function bayBeside(p: var): bool {
        if (!bay.hot || p.reveal <= 0 || p.atRight === win.barRight)
            return false;
        const top = p.y + p.hitbox.y;
        const stretch = bay.y + bay.bodyTop;
        return stretch < top + p.hitbox.height && stretch + bay.along > top;
    }

    Controls {
        id: controls

        anchors.fill: parent
        z: win.layer("controls")
        edgeHeld: win.bayBeside(controls)
        fromTop: win.barSide !== "top"
        atRight: win.barSide !== "right"
        anchors.leftMargin: win.leftEdge - win.thickness
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness

        Raise {
            name: "controls"
        }
    }

    Apparatus {
        id: apps

        anchors.fill: parent
        z: win.layer("apps")
        edgeHeld: win.bayBeside(apps)
        fromTop: win.barSide === "bottom"
        atRight: win.barSide === "left"
        anchors.leftMargin: win.leftEdge - win.thickness
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness

        Raise {
            name: "apps"
        }
    }

    EmojiPicker {
        id: emoji

        anchors.fill: parent
        z: win.layer("emoji")
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge
        thickness: win.thickness

        Raise {
            name: "emoji"
        }
    }

    Log {
        id: log

        anchors.fill: parent
        z: win.layer("log")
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

        Raise {
            name: "log"
        }
    }

    Calculator {
        id: calc

        anchors.fill: parent
        z: win.layer("calc")
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: calc.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        // its slot's place in the run under the gauges (out of the service
        // bay, level with its key there). Under a bottom bar too: the top
        // frame's left corner is the apparatus rack's (`atTop` would put
        // the slot there)
        handleY: FrameTools.bay ? bay.centreOf("calc") : win.slotY("calc")
        edgeAwake: toolEdgeSense.awake
        slotX: win.slotX("calc")

        Raise {
            name: "calc"
        }
    }

    // the timer and stopwatch: their slot in the same run (win.slotY)
    Chronometer {
        id: chrono

        anchors.fill: parent
        z: win.layer("chrono")
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: chrono.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        handleY: FrameTools.bay ? bay.centreOf("timer") : win.slotY("timer")
        edgeAwake: toolEdgeSense.awake
        atTop: calc.atTop
        slotX: win.slotX("timer")

        Raise {
            name: "chrono"
        }
    }

    // the checklist: its slot in the same run
    ChecklistPlate {
        id: checklist

        anchors.fill: parent
        z: win.layer("checklist")
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: checklist.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        thickness: win.thickness
        handleY: FrameTools.bay ? bay.centreOf("checklist") : win.slotY("checklist")
        edgeAwake: toolEdgeSense.awake
        atTop: calc.atTop
        slotX: win.slotX("checklist")

        Raise {
            name: "checklist"
        }
    }

    // the shift handover: up out of the bottom frame, in the middle
    HandoverPlate {
        id: handover

        anchors.fill: parent
        z: win.layer("handover")
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge
        thickness: win.thickness

        Raise {
            name: "handover"
        }
    }

    // the editor's bench, out from under the assistant's plate: laid out
    // and mirrored as the plate is, and declared just before it, so it
    // lies under the plate and over what came before (with the plate's
    // own z). It lies over the dashboard, the bar's panels, the control
    // panel, the rack, the launcher and the emoji picker, so it puts them
    // away as it comes out, and goes back in when one of them comes out
    // over it.
    EditorBench {
        id: bench

        anchors.fill: parent
        z: assistant.z
        anchors.rightMargin: win.barRight ? 0 : win.rightInset
        mirrored: win.barRight
        transform: Scale {
            origin.x: bench.width / 2
            xScale: win.barRight ? -1 : 1
        }
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        assistant: assistant
        farEdge: win.barRight ? win.rightEdge : win.leftEdge
        screenName: win.screen?.name ?? ""
        onOutChanged: if (out) {
            popouts.close(true);
            dash.close(true);
            controls.close();
            apps.close(true);
            launcher.close(true);
            emoji.close();
        }
    }
    Connections {
        target: assistant

        // the slot on the plate brought it out: the keys go with it
        function onBenchOutChanged(): void {
            if (assistant.benchOut)
                bench.engage();
        }
    }
    // one of the panels it lies over came out: back in it goes
    Connections {
        target: dash

        function onIsOpenChanged(): void {
            if (dash.isOpen)
                assistant.benchOut = false;
        }
    }
    Connections {
        target: popouts

        function onPinnedChanged(): void {
            if (popouts.pinned)
                assistant.benchOut = false;
        }
    }
    Connections {
        target: controls

        function onIsOpenChanged(): void {
            if (controls.isOpen)
                assistant.benchOut = false;
        }
    }
    Connections {
        target: apps

        function onIsOpenChanged(): void {
            if (apps.isOpen)
                assistant.benchOut = false;
        }
    }
    // (these two take the keyboard: under the bench they'd be typed into
    // unseen)
    Connections {
        target: launcher

        function onIsOpenChanged(): void {
            if (launcher.isOpen)
                assistant.benchOut = false;
        }
    }
    Connections {
        target: emoji

        function onIsOpenChanged(): void {
            if (emoji.isOpen)
                assistant.benchOut = false;
        }
    }

    // the assistant (Claude): its slot in the right frame between the event
    // log's and the gauges
    AssistantPlate {
        id: assistant

        screenName: win.screen?.name ?? ""
        anchors.fill: parent
        z: win.layer("assistant")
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

        Raise {
            name: "assistant"
        }
    }

    // the grips on the free edges of every plate its entry says can be
    // sized (`sizing`), each hung on its plate's item
    Instantiator {
        id: grips

        model: ShellPlates.all.filter(e => e.sizing)

        PlateGrips {
            required property ShellPlate modelData

            entry: modelData
            plate: win.plateItems[modelData.key]
        }
    }

    // what the plates that can be dragged along their edge of the frame
    // are taken hold of by (`placing`), each on its plate's hitbox
    Instantiator {
        id: movers

        model: ShellPlates.all.filter(e => e.placing)

        PlateMover {
            required property ShellPlate modelData

            entry: modelData
            plate: win.plateItems[modelData.key]
        }
    }

    // the level gauges: raised each time they come out or a level changes,
    // so they come out over the other plates (until one of those is
    // actuated after them)
    Osd {
        id: osd

        anchors.fill: parent
        z: win.layer("levels")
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

        Raise {
            name: "levels"
        }
    }

    // the service bay (border.tools "bay"): one rail of keys for the tools
    // above, in place of their slots; over their plates, and over every
    // panel (it is out only while the pointer or a click holds it)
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
                timer: chrono.isOpen,
                checklist: checklist.isOpen
            })
        // (the gauges' key, as every bay key: out but under another plate,
        // they come up; out and on top, they go)
        onLevelsAway: {
            if (win.surface("levels", true))
                osd.show();
            else
                osd.hide();
        }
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
            id: checklistHitbox

            of: checklist.hitbox
        }
        Flipped {
            id: checklistHandle

            of: checklist.handle
        }
        Flipped {
            id: checklistTag

            of: checklist.tag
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
            id: benchHit

            of: bench.hitbox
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
        Flipped {
            id: bayEditbox

            of: bay.editbox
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

    // floats up mid-screen, under the toasts
    Toolbox {
        id: tools

        anchors.fill: parent
        z: win.layer("tools")
        anchors.rightMargin: win.rightInset
        anchors.topMargin: win.topInset
        anchors.bottomMargin: win.bottomInset
        leftEdge: win.leftEdge

        Raise {
            name: "tools"
        }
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

    // A zone shown and heard by the touch test page (services/TouchTest),
    // inside the TouchSwipe it marks: its outline and its name while that
    // page is up, and what the zone made of each touch. Nothing of it is
    // drawn, and nothing listens, while the page is shut.
    component ZoneMark: Item {
        id: mark

        required property string name
        readonly property Item zone: parent

        objectName: "zoneMark-" + name
        anchors.fill: parent
        visible: TouchTest.watching && width > 0 && height > 0

        Rectangle {
            anchors.fill: parent
            color: Colours.alpha(Colours.cyan, mark.zone.touching ? 0.45 : 0.14)
            border.width: 1
            border.color: Colours.cyan
        }
        Txt {
            // along a zone down a side; at the near end of one lying
            // along an edge, clear of what a bar's pocket holds in its
            // middle
            readonly property bool upright: mark.height > mark.width * 1.5

            x: upright ? (mark.width - width) / 2 : Math.min(Tokens.s(8), (mark.width - width) / 2)
            y: (mark.height - height) / 2
            rotation: upright ? -90 : 0
            visible: Math.max(mark.width, mark.height) >= implicitWidth + Tokens.s(8)
            text: mark.name
            label: true
            color: Colours.bright
            font.pixelSize: Tokens.font.tiny
        }
        Connections {
            target: mark.zone
            enabled: TouchTest.watching

            function onSwiped(): void {
                TouchTest.zoneEvent(mark.name, "stroke");
            }
            function onTapped(): void {
                TouchTest.zoneEvent(mark.name, "tap");
            }
            function onTouchingChanged(): void {
                TouchTest.zoneHeld(mark.name, mark.zone.touching);
                // (lifted, and palm rejection had it for a grip or a hand)
                if (!mark.zone.touching && mark.zone.rejected)
                    TouchTest.zoneEvent(mark.name, "hand");
            }
        }
    }

    // the dashboard: on the top edge above it, or the top bar's pocket
    TouchSwipe {
        id: dashZone

        readonly property bool on: dash.available && !dash.stripless

        width: !on ? 0 : dash.underBar ? win.pocketFloor : Math.max(Tokens.s(240), dash.bodyWidth * 0.5)
        height: !on ? 0 : dash.underBar ? win.topEdge : win.touchDepth
        x: dash.x + dash.slotCentre - width / 2
        direction: "any"
        onSwiped: openDash()
        onTapped: openDash()

        function openDash(): void {
            popouts.close();
            launcher.close();
            dash.open(-1, true);
        }

        ZoneMark {
            name: "dashboard"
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

        readonly property bool on: Config.launcher.enabled && win.frameShown && !win.fullscreen && !launcher.slotless

        width: !on ? 0 : launcher.overBar ? win.pocketFloor : Math.max(Tokens.s(240), launcher.bodyWidth * 0.6)
        height: !on ? 0 : launcher.overBar ? win.bottomEdge : win.touchDepth
        x: launcher.x + launcher.slotCentre - width / 2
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

        ZoneMark {
            name: "launcher"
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
        // what the touch test page calls it
        property string name: ""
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

            ZoneMark {
                name: zone.name
            }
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

            ZoneMark {
                name: zone.name
            }
        }
    }
    CornerZone {
        id: controlsZone

        name: "controls"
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

        name: "rack"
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
        onSwiped: apps.close(true)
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

        ZoneMark {
            name: "log"
        }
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

        ZoneMark {
            name: "calculator"
        }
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

        ZoneMark {
            name: "timer"
        }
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
        x: checklist.atTop ? checklist.handle.x : win.barRight ? checklistHandle.x : checklist.handle.x - width + checklist.handle.width
        y: win.topInset + checklist.handle.y
        width: checklist.atTop ? checklist.handle.width : Math.max(checklist.handle.width, Tokens.s(12))
        height: checklist.atTop ? Math.max(checklist.handle.height, Tokens.s(12)) : checklist.handle.height
        visible: checklist.handle.width > 0
        direction: checklist.atTop ? "down" : win.barRight ? "right" : "left"
        onSwiped: if (!checklist.isOpen)
            ShellState.checklistRequested(false)

        ZoneMark {
            name: "checklist"
        }
    }
    TouchSwipe {
        x: checklistHitbox.x
        y: win.topInset + checklist.hitbox.y
        width: checklist.hitbox.width
        height: checklist.hitbox.height
        visible: checklist.hitbox.visible
        direction: checklist.atTop ? "up" : win.barRight ? "left" : "right"
        distance: Tokens.s(60)
        onSwiped: checklist.close(true)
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

        ZoneMark {
            name: "assistant"
        }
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
                readonly property real across: Tokens.bar.widthOn(win.screenName, flat)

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
            readonly property real across: Tokens.bar.widthOn(win.screenName, flat)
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
                // (not as it is made ready, nor on its way home)
                if (win.barInHand) {
                    const name = Sounds.pick("bar-swing", "servo");
                    Sounds.stop(name);
                    Sounds.move(name);
                }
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
                    across: carry.across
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
