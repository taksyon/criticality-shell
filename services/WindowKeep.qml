// services/WindowKeep.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland

// What the shell keeps of one app's window while the window itself comes
// and goes: it brings it to you, gives it the keyboard as it comes up if
// its app says so, and knows the size you gave it. Windows (services)
// makes one for each app with a title.
Scope {
    id: root

    required property ShellApp modelData
    readonly property ShellApp app: modelData
    // Windows itself (it is still being made when its keepers are, so
    // they are handed it and never name it)
    property QtObject hub: null
    readonly property bool up: app.isOpen
    // the window as Hyprland lists it: null off Hyprland, and until it is up
    readonly property HyprlandToplevel toplevel: up ? Hypr.shellToplevel(app.title) : null

    // ---- it follows you ----
    property HyprlandToplevel summoned: null
    // "bring", "focus" or "take" (the keyboard, if it has not got it)
    property string errand: ""

    // Open the window, or follow you with it: open on another workspace
    // (another monitor's too) it moves to the one in front of you
    // (Hypr.hereWorkspace) and takes the keyboard; open on this one it
    // takes the keyboard, or with `toggle` (its key, ipc toggle) closes.
    // So its key brings it from elsewhere and only a second press puts it
    // away. Off Hyprland it opens and closes as ever.
    function summon(toggle: bool): void {
        const t = up ? Hypr.shellToplevel(app.title) : null;
        const plan = Hypr.summonPlan(up, toggle, app.follows ? t?.workspace ?? null : null, Hypr.hereWorkspace());
        if (plan === "open")
            app.raise();
        else if (plan === "close")
            app.close();
        else if (t) {
            summoned = t;
            errand = plan;
            later.restart();
        }
    }
    // A moment later, as the switcher's: a panel it was asked from (the
    // launcher, the control panel) may still hold the keyboard, and would
    // hand it back to the window it came from as it closes.
    Timer {
        id: later

        interval: 60
        onTriggered: {
            const t = root.summoned;
            root.summoned = null;
            if (!t || !root.up)
                return;
            // (taken only by the window that is still the shell's own,
            // now that Hyprland may have said whose it is)
            if (root.errand === "take" && (t.activated || root.toplevel !== t))
                return;
            if (root.errand === "bring")
                Hypr.bringWindow(t, Hypr.hereWorkspace());
            else
                Hypr.focusWindow(t.address);
        }
    }

    // ---- the keyboard as it comes up ----
    // just opened, and not yet listed by Hyprland
    property bool fresh: false

    // ---- its size ----
    // the size it opens at (0: the window's own choice). Never changed
    // under an open window.
    property real openW: 0
    property real openH: 0
    // The size it came up at: [w, h]. For a moment after it is first
    // seen that is whatever size it has: the compositor may put it up at
    // another size than it asked for (a tile, a rule of yours, a scale
    // that rounds), and that is not a size you gave it.
    property var came: null
    // where it is: {x, y, w, h, ws, wsId, floating, pinned, fw, fh}.
    // w and h are the window's own to say; the rest only Hyprland knows.
    property var place: null

    // the window's own size, as it changes (the frame says)
    function sized(w: real, h: real): void {
        if (!up || !app.keepsSize || w < 1 || h < 1)
            return;
        if (!came)
            settling.restart();
        if (!came || settling.running)
            came = [Math.round(w), Math.round(h)];
        place = Object.assign({}, place ?? {}, {
            w: Math.round(w),
            h: Math.round(h)
        });
        hub.ask();
    }
    Timer {
        id: settling

        interval: 500
    }
    // where Hyprland has it
    function placeNow(): void {
        const o = toplevel?.lastIpcObject;
        if (!app.keepsSize || !o?.at || !o?.size)
            return;
        const n = [o.at[0], o.at[1], o.size[0], o.size[1]].map(Number);
        if (!n.every(Number.isFinite))
            return;
        const p = {
            x: n[0],
            y: n[1],
            w: n[2],
            h: n[3],
            ws: String(o.workspace?.name ?? ""),
            wsId: Number(o.workspace?.id ?? 0),
            floating: o.floating === true,
            pinned: o.pinned === true
        };
        if (p.floating) {
            p.fw = p.w;
            p.fh = p.h;
        }
        place = Object.assign({}, place ?? {}, p);
    }
    onUpChanged: {
        fresh = up;
        if (up)
            return;
        const s = hub.floatSize(place);
        // only a size you gave it: one left as it came up stays the
        // window's own choice, so settings.size still sizes it
        if (app.keepsSize && s && came && (Math.abs(s[0] - came[0]) > 1 || Math.abs(s[1] - came[1]) > 1)) {
            openW = s[0];
            openH = s[1];
            hub.saveSizes();
        }
        place = null;
        came = null;
        settling.stop();
        summoned = null;
    }
    onToplevelChanged: {
        if (!toplevel)
            return;
        placeNow();
        if (app.keepsSize)
            hub.ask();
        if (!fresh)
            return;
        // Once, a moment after Hyprland first lists it: opened from a
        // plate (the grapher, from the calculator) the compositor leaves
        // the focus where it was.
        fresh = false;
        if (app.grabs && !summoned) {
            summoned = toplevel;
            errand = "take";
            later.restart();
        }
    }
    Connections {
        target: root.toplevel
        enabled: root.app.keepsSize

        function onLastIpcObjectChanged(): void {
            root.placeNow();
        }
        // let go of: it may have been resized meanwhile
        function onActivatedChanged(): void {
            if (!root.toplevel.activated)
                root.hub.ask();
        }
        function onWorkspaceChanged(): void {
            root.hub.ask();
        }
    }
}
