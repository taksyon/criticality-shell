// services/WindowKeep.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// What the shell keeps of one app's window while the window itself comes
// and goes: it brings it to you, gives it the keyboard as it comes up if
// its app says so, knows the size you gave it and, for an app that says
// `comesBack`, where it is, so that the shell coming back after a restart
// puts it up again there. Windows (services) makes one for each app with
// a title.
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
    // its size and its place are followed: for the size you gave it, or
    // for its coming back
    readonly property bool tracks: app.keepsSize || app.comesBack

    // ---- it follows you ----
    property HyprlandToplevel summoned: null
    // "bring", "focus" or "take" (the keyboard, if it has not got it)
    property string errand: ""
    // and floated if it is tiled (summon's `over`)
    property bool lifting: false
    // asked for `over` while it was shut: floated and put in front once
    // Hyprland lists it
    property bool lifts: false

    // Open the window, or follow you with it: open on another workspace
    // (another monitor's too) it moves to the one in front of you
    // (Hypr.hereWorkspace) and comes to the front with the keyboard; open
    // on this one it comes to the front with the keyboard, or with
    // `toggle` (its key, ipc toggle) closes. So its key brings it from
    // elsewhere and only a second press puts it away. In front means on
    // top of the other floating windows: a tiled window stays under them
    // (Hyprland draws the tiles first), unless `over` floats it, for a
    // window that must come over one (the shift log over the darkroom
    // that hands it a shot). Shut, it opens, and Hyprland gives a new
    // window the keyboard by itself; with `over` it is floated and put in
    // front as soon as Hyprland lists it, since a new window of the
    // shell's comes up a tile (windows.tile) and so under the floating
    // ones. Off Hyprland it opens and closes as ever.
    function summon(toggle: bool, over = false): void {
        const t = up ? Hypr.shellToplevel(app.title) : null;
        const plan = Hypr.summonPlan(up, toggle, app.follows ? t?.workspace ?? null : null, Hypr.hereWorkspace());
        if (plan === "open") {
            app.raise();
            lifts = over && up;
        } else if (plan === "close")
            app.close();
        else if (t) {
            summoned = t;
            errand = plan;
            lifting = over;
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
                Hypr.bringWindow(t, Hypr.hereWorkspace(), root.lifting);
            else if (root.errand === "focus")
                Hypr.frontWindow(t, root.lifting);
            else
                Hypr.focusWindow(t.address);
        }
    }

    // ---- the keyboard as it comes up ----
    // just opened, and not yet listed by Hyprland
    property bool fresh: false

    // the window while it is made (components/AppWindow says): how the
    // rig reaches what a window of its own shows
    property var window: null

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
    // the size it opens at was that of a window the shell before this
    // one left open, and is not yet in the file of sizes
    property bool given: false
    // Where it is: {x, y, w, h, ws, wsId, floating, pinned, fw, fh}.
    // w and h are the window's own to say; the rest only Hyprland knows,
    // and says when asked: asked when the window comes up, is let go of,
    // or changes size, workspace, floating or pin. fw, fh: its size when
    // it last floated, which is not the one it has among the tiles.
    property var place: null

    // the window's own size, as it changes (the frame says)
    function sized(w: real, h: real): void {
        if (!up || !tracks || w < 1 || h < 1)
            return;
        if (!came)
            settling.restart();
        if (!came || settling.running)
            came = [Math.round(w), Math.round(h)];
        place = Object.assign({}, place ?? {}, {
            w: Math.round(w),
            h: Math.round(h)
        });
        keep();
        hub.ask();
        if (app.keepsSize)
            hub.note();
    }
    Timer {
        id: settling

        interval: 500
    }
    // where Hyprland has it
    function placeNow(): void {
        const o = toplevel?.lastIpcObject;
        if (!tracks || !o?.at || !o?.size)
            return;
        const n = [o.at[0], o.at[1], o.size[0], o.size[1]].map(Number);
        if (!n.every(Number.isFinite))
            return;
        const p = {
            x: n[0],
            y: n[1],
            ws: String(o.workspace?.name ?? ""),
            wsId: Number(o.workspace?.id ?? 0),
            floating: o.floating === true,
            pinned: o.pinned === true
        };
        // (fullscreen or maximised it has the screen's size, which is
        // not its own: the size it had before stays)
        if (!(Number(o.fullscreen) > 0)) {
            p.w = n[2];
            p.h = n[3];
            if (p.floating) {
                p.fw = p.w;
                p.fh = p.h;
            }
        }
        place = Object.assign({}, place ?? {}, p);
        keep();
        if (app.keepsSize)
            hub.note();
    }
    // The size to keep for it, were it shut now: [w, h], or null. Only
    // a size you gave it (or one it came back with): one left as it came
    // up stays the window's own choice, so settings.size still sizes it.
    // Where Hyprland has said how the window stands, the size is the one
    // it last floated at by Hyprland's word: the window's own latest may
    // be that of a tile it was put among a moment ago.
    function yours(): var {
        const s = hub.floatSize(place?.floating === undefined ? place : Object.assign({}, place, {
            floating: false
        }));
        const other = s && came && (Math.abs(s[0] - came[0]) > 1 || Math.abs(s[1] - came[1]) > 1);
        return app.keepsSize && s && (given || other) ? s : null;
    }
    onUpChanged: {
        fresh = up;
        if (up) {
            keep();
            return;
        }
        const s = yours();
        if (s) {
            openW = s[0];
            openH = s[1];
            hub.saveSizes();
        }
        given = false;
        place = null;
        was = null;
        ruleOff();
        came = null;
        settling.stop();
        summoned = null;
        lifts = false;
        keep();
    }
    // Hyprland lists the window: back to its place, if the shell before
    // this one left one, and then asked where it is
    onToplevelChanged: {
        if (!toplevel)
            return;
        if (was) {
            putBack();
            return;
        }
        placeNow();
        if (tracks)
            hub.ask();
        if (!fresh)
            return;
        // Once, a moment after Hyprland first lists it: opened from a
        // plate (the grapher, from the calculator) the compositor leaves
        // the focus where it was.
        fresh = false;
        // (opened to come over the floating windows: the same as for one
        // that was open, the keyboard with it)
        if (lifts) {
            lifts = false;
            summoned = toplevel;
            errand = "focus";
            lifting = true;
            later.restart();
            return;
        }
        if (app.grabs && !summoned) {
            summoned = toplevel;
            errand = "take";
            lifting = false;
            later.restart();
        }
    }
    Connections {
        target: root.toplevel
        enabled: root.tracks

        // (not while it is yet to go back: where it came up is not its place)
        function onLastIpcObjectChanged(): void {
            if (root.was)
                root.putBack();
            else
                root.placeNow();
        }
        // let go of: it may have been moved or resized meanwhile
        function onActivatedChanged(): void {
            if (!root.toplevel.activated)
                root.hub.ask();
        }
        function onWorkspaceChanged(): void {
            root.hub.ask();
        }
    }

    // ---- back after a restart (an app that says `comesBack`) ----
    // Its place is kept in a file in $XDG_RUNTIME_DIR as it changes:
    // {open, x, y, w, h, ws, wsId, floating, pinned, fw, fh} and what its
    // app carries with it, or {} while it is shut.
    // what the shell before this one left, yet to be put back: the window
    // takes its size from it as it opens, and is sent to its place once
    // Hyprland lists it
    property var was: null
    // the file has been read (resume): from then on it is written
    property bool ready: false
    // what the file was last given (Hyprland is asked more often than its
    // answer changes)
    property string keptText: ""

    // its file is there: a shell has run in this login session (read by
    // Windows.begin, before resume)
    function kept(): bool {
        return app.comesBack && file.text() !== "";
    }
    function keep(): void {
        if (!ready || !app.comesBack || ShellApps.leaving)
            return;
        // (its app turned off with the window open: the file stays as it
        // is, so a shell that starts with the app on again puts it back)
        if (!app.on && app.holder && app.flag && app.holder[app.flag] === true)
            return;
        const text = JSON.stringify(up ? Object.assign({}, place ?? {}, {
            open: true
        }, app.carries ? app.carries() : {}) : {});
        if (text === keptText)
            return;
        keptText = text;
        file.setText(text);
    }
    // once, as the shell starts (Windows.begin): the window left open is
    // open again. On Hyprland a rule is made first (Hypr.comeBackRule),
    // so that it maps where it was; it is put up once Hyprland has the
    // rule, or a moment later at most.
    function resume(): void {
        let j = null;
        if (app.comesBack) {
            try {
                const o = JSON.parse(file.text());
                j = o && o.open === true ? o : null;
            } catch (err) {}
        }
        if (!(j && app.on)) {
            // (a rule left on by a shell that went before its window
            // was listed)
            if (app.comesBack && Hypr.available)
                Quickshell.execDetached(["hyprctl", "eval", Hypr.comeBackOff(app.key)]);
            ready = true;
            keep();
            return;
        }
        // (an app whose size is for the login session only, left open by
        // a shell of a session before, takes its place and not its size:
        // it opens at its own first size)
        if (app.sessionSize && hub.newSession)
            j = Object.assign({}, j, {
                w: 0,
                h: 0,
                fw: 0,
                fh: 0
            });
        place = j;
        was = j;
        // (one left among the tiles opens at the size it floats at,
        // where that is known, and is tiled from there)
        const size = hub.floatSize(j) ?? (j.w > 0 && j.h > 0 ? [Number(j.w), Number(j.h)] : null);
        if (size && app.keepsSize) {
            given = Math.abs(openW - size[0]) > 1 || Math.abs(openH - size[1]) > 1;
            openW = size[0];
            openH = size[1];
        }
        // (not gated on a Lua config, which Quickshell learns only a
        // moment from now: with the classic one the eval fails at once)
        if (Hypr.available) {
            ruleSent = true;
            ruling.exec(["hyprctl", "eval", Hypr.comeBackRule(app.key, app.title, j)]);
            ruleLate.restart();
        } else
            comeUp();
    }
    // The window left open put up again, once. What its app carries with
    // it is given back only now: until the window is up, a plate put back
    // meanwhile would take the tab for the shut window's.
    function comeUp(): void {
        ruleLate.stop();
        if (ready)
            return;
        if (was && !up) {
            if (app.resumes)
                app.resumes(was);
            app.raise();
        }
        ready = true;
        keep();
    }
    // the rule of Hypr.comeBackRule has been made (or may have been) and
    // is not yet turned off
    property bool ruleSent: false

    function ruleOff(): void {
        if (!ruleSent)
            return;
        ruleSent = false;
        // (its eval still on its way: the rule is turned off once that is
        // done, as an off sent now could get there first and find none)
        if (!ruling.running)
            Quickshell.execDetached(["hyprctl", "eval", Hypr.comeBackOff(app.key)]);
    }
    Process {
        id: ruling

        onExited: {
            // (turned off while it was on its way)
            if (!root.ruleSent)
                Quickshell.execDetached(["hyprctl", "eval", Hypr.comeBackOff(root.app.key)]);
            root.comeUp();
        }
    }
    Timer {
        id: ruleLate

        interval: 1000
        onTriggered: root.comeUp()
    }
    // Back where the shell before this one left it. Only once Hyprland
    // has said whose the window is (a new one is known by its title alone
    // till then, which another program's could share): asked, and this
    // comes round again with the answer.
    function putBack(): void {
        const t = toplevel;
        const w = was;
        if (!t || !w)
            return;
        if (t.lastIpcObject?.pid !== Quickshell.processId) {
            Hyprland.refreshToplevels();
            return;
        }
        was = null;
        ruleOff();
        // (a place no longer on a screen is not gone back to: the window
        // stays where it came up, on the workspace it was on)
        const there = Hypr.onScreen(w) ? w : Object.assign({}, w, {
            x: NaN,
            y: NaN
        });
        // (mapped where it was, by the rule, nothing is sent: only what
        // the rule did not do, where it did not take)
        const req = Hypr.restoreRequest(t.address, there, String(t.workspace?.name ?? ""), Hyprland.usingLua, t.lastIpcObject);
        // (nothing to do: it is where it is, and Hyprland has just said so)
        if (req === "")
            placeNow();
        else if (Hyprland.usingLua)
            Hypr.dispatch(req);
        else
            Quickshell.execDetached(["hyprctl", "--batch", req]);
        hub.ask();
    }
    FileView {
        id: file

        path: root.app.comesBack ? (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/" + (root.app.keptAs || "criticality-window-" + root.app.key) : ""
        blockLoading: true
        printErrors: false
    }
}
