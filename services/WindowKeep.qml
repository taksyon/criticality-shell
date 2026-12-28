// services/WindowKeep.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Criticality
import qs.config

// What the shell keeps of one app's window while the window itself comes
// and goes: it brings it to you, gives it the keyboard as it comes up if
// its app says so, knows the size you gave it, where it is and what it
// shows, so that the shell coming back after a restart puts it up again
// there, showing that. Windows (services) makes one for each app with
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
    readonly property bool tracks: app.keepsSize || returns
    // it comes back after a restart
    readonly property bool returns: app.comesBack && (app.alwaysBack || Config.windows.comeBack)

    // ---- it follows you ----
    property HyprlandToplevel summoned: null
    // "bring", "focus" or "take" (the keyboard, if it has not got it)
    property string errand: ""
    // and floated if it is tiled (summon's `over`)
    property bool lifting: false
    // asked for `over` while it was shut: floated and put in front once
    // Hyprland lists it
    property bool lifts: false
    // the workspace it is brought to (Hypr.targetWorkspace)
    property var going: null
    // Opened with a special workspace in front of you: { to, under }, the
    // special one and the name of the one under it, until Hyprland lists
    // the window. It maps a new window on the special one by itself while
    // that is in view; come up on the one under it (a click on the panel
    // it was opened from had put the special one away, or something else
    // took the focus there first), the window is brought over it.
    property var aimed: null

    function aim(): void {
        const to = Hypr.available && !was ? Hypr.targetWorkspace() : null;
        aimed = to && to.name.startsWith("special:") ? {
            to: to,
            under: String(to.monitor?.activeWorkspace?.name ?? "")
        } : null;
    }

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
        const plan = Hypr.summonPlan(up, toggle, app.follows ? t?.workspace ?? null : null, Hypr.targetWorkspace());
        if (plan === "open") {
            app.raise();
            lifts = over && up;
        } else if (plan === "close")
            app.close();
        else if (t) {
            summoned = t;
            going = Hypr.targetWorkspace();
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
                Hypr.bringWindow(t, root.going, root.lifting);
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
    // the size it opens at is one you gave it under the shell before this
    // one, which left it open, and is not yet in the file of sizes
    property bool given: false
    // the size kept for it ([0, 0]: none) while it is open at another, the
    // one it came back at, which you did not give it
    property var own: null
    // the size it floats at that it came back with, where that is not one
    // you gave it (it may have come back a tile, of another size)
    property var floatsAt: null
    // Where it is: {x, y, w, h, ws, wsId, floating, pinned, focus, fw, fh,
    // under}.
    // w and h are the window's own to say; the rest only Hyprland knows,
    // and says when asked: asked when the window comes up, is let go of,
    // or changes size, workspace, floating or pin. fw, fh: its size when
    // it last floated, which is not the one it has among the tiles; one
    // that never did has the size it asked for as it opened.
    // focus: it has the keyboard. under: another window, fullscreen or
    // maximised, hides it (Windows.hides).
    property var place: null

    // The window's own size, as it changes (the frame says). Not one it has
    // fullscreen or maximised, by Hyprland's word where it has given it.
    function sized(w: real, h: real): void {
        if (!up || !tracks || w < 1 || h < 1)
            return;
        const said = toplevel?.lastIpcObject;
        if (Number(said?.fullscreen) > 0) {
            hub.ask();
            return;
        }
        if (!came) {
            settling.restart();
            if (window && !place?.fw) {
                const asked = [Math.round(window.implicitWidth), Math.round(window.implicitHeight)];
                place = Object.assign({}, place ?? {}, {
                    fw: asked[0],
                    fh: asked[1]
                });
                if (!given)
                    floatsAt = asked;
            }
        }
        if (!came || settling.running || held)
            came = [Math.round(w), Math.round(h)];
        // (yet to change places with its stand-in, it is not where it goes)
        if (held)
            return;
        // (listed by Hyprland it is asked (placeNow): the window may have
        // been maximised that moment, which only Hyprland can tell it)
        if (!said?.size) {
            place = Object.assign({}, place ?? {}, {
                w: Math.round(w),
                h: Math.round(h)
            });
            // (a moment later: a resize is a step at a time)
            stirred();
        }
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
        if (!tracks || held || !o?.at || !o?.size)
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
            pinned: o.pinned === true,
            focus: toplevel.activated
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
    // whether another's fullscreen hides it (Windows, from the same asking)
    function covered(is: bool): void {
        if (!tracks || !place || (place.under === true) === is)
            return;
        place = Object.assign({}, place, {
            under: is
        });
        keep();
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
        const off = o => Math.abs(s[0] - o[0]) > 1 || Math.abs(s[1] - o[1]) > 1;
        const other = s && came && off(came) && !(floatsAt && !off(floatsAt));
        return app.keepsSize && s && (given || other) ? s : null;
    }
    onUpChanged: {
        fresh = up;
        if (up) {
            aim();
            keep();
            return;
        }
        aimed = null;
        const s = yours();
        if (s) {
            openW = s[0];
            openH = s[1];
            hub.saveSizes();
        } else if (own) {
            openW = own[0];
            openH = own[1];
        }
        own = null;
        floatsAt = null;
        given = false;
        arriving = false;
        place = null;
        was = null;
        owed = null;
        cameBack = false;
        met = false;
        unsaid = false;
        quiet.stop();
        drawnLate.stop();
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
        const a = aimed;
        aimed = null;
        if (a && a.under !== "" && toplevel.workspace?.name === a.under) {
            summoned = toplevel;
            going = a.to;
            errand = "bring";
            lifting = lifts;
            lifts = false;
            later.restart();
            return;
        }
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
            if (root.was || !root.place)
                return;
            root.place = Object.assign({}, root.place, {
                focus: root.toplevel.activated
            });
            root.keep();
        }
        function onWorkspaceChanged(): void {
            root.hub.ask();
        }
    }

    // ---- back after a restart (ShellApp.comesBack, windows.comeBack) ----
    // Its place is kept in a file in $XDG_RUNTIME_DIR as it changes:
    // {open, x, y, w, h, ws, wsId, floating, pinned, focus, fw, fh, under}, with
    // `given` where you gave it its size (yours), what its app carries with it and, as `pane`, what its window says it shows
    // (AppWindow.shows), or {} while it is shut. Windows.begin reads them
    // all as the shell starts, and puts the windows up one after another.
    // what the shell before this one left, yet to be put back: the window
    // takes its size from it as it opens, and is sent to its place once
    // Hyprland lists it
    property var was: null
    // what its pane showed, yet to be given back to it
    property var owed: null
    // it was put up again by this shell, and not opened by you (the
    // editor's session comes back then whatever editor.restore says)
    property bool cameBack: false
    // you have been to it since
    property bool met: false
    readonly property bool active: toplevel?.activated ?? false
    onActiveChanged: if (active)
        met = true
    // come back and not been to, it is not calling for you, whatever
    // Hyprland says (Hypr.hushed)
    readonly property string hushed: cameBack && !met ? toplevel?.address ?? "" : ""
    property string hushedLast: ""
    onHushedChanged: {
        if (hushedLast !== "")
            Hypr.hush(hushedLast, false);
        hushedLast = hushed;
        if (hushed !== "")
            Hypr.hush(hushed, true);
    }
    // the file has been read (comeUp, passOver): from then on it is written
    property bool ready: false
    // what the file was last given (Hyprland is asked more often than its
    // answer changes)
    property string keptText: ""

    // its file is there: a shell has run in this login session (read by
    // Windows.begin, before anything is written)
    function kept(): bool {
        return app.comesBack && file.text() !== "";
    }
    // its app turned off with the window open: the file stays as it is,
    // so a shell that starts with the app on again puts it back
    readonly property bool shelved: !app.on && !!app.holder && app.flag !== "" && app.holder[app.flag] === true
    function keep(): void {
        if (!ready || !returns || ShellApps.leaving || shelved)
            return;
        write(up ? now() : {});
    }
    function now(): var {
        const n = Object.assign({}, place ?? {}, {
            open: true
        }, carried(), shown());
        if (yours())
            n.given = true;
        return n;
    }
    function write(what: var): void {
        const text = JSON.stringify(what);
        if (text === keptText)
            return;
        keptText = text;
        file.setText(text);
    }
    // What it shows, by its app's word and by its pane's. A pane still to
    // be given what it showed shows that, for a shell that goes meanwhile.
    function carried(): var {
        try {
            return app.carries ? app.carries() : {};
        } catch (e) {
            Logger.warn("windows", `${app.key} can't say what it shows: ${e?.message ?? e}`);
            return {};
        }
    }
    function shown(): var {
        try {
            const pane = owed ?? (window?.shows ? window.shows.leaves() : null);
            return pane ? {
                pane: pane
            } : {};
        } catch (e) {
            Logger.warn("windows", `${app.key}'s window can't say what it shows: ${e?.message ?? e}`);
            return {};
        }
    }
    // Followed while it is up, and kept a moment after it changes (a page
    // scrolled, a tab turned): a shell killed has it that recent. In two,
    // so that a page scrolled does not write out a draft at each step.
    readonly property bool following: ready && returns && up && !shelved
    readonly property string carriedText: following ? JSON.stringify(carried()) : ""
    readonly property string shownText: following ? JSON.stringify(shown()) : ""
    onCarriedTextChanged: stirred()
    onShownTextChanged: stirred()
    function stirred(): void {
        if (following && !contentLater.running)
            contentLater.start();
    }
    Timer {
        id: contentLater

        interval: 300
        onTriggered: root.keep()
    }
    // turned on or off while it is open (windows.comeBack)
    onReturnsChanged: {
        if (!ready)
            return;
        if (returns) {
            keep();
            hub.ask();
        } else
            blank();
    }
    // no longer kept, or never: what an earlier shell left is not left for
    // the next one
    function blank(): void {
        contentLater.stop();
        if (kept())
            write({});
    }
    // the shell is going: what it shows now, and nothing after (Windows
    // calls it before any window goes)
    function last(): void {
        contentLater.stop();
        if (ready && returns && up && !shelved)
            write(now());
        file.waitForJob();
    }

    // what the shell before this one left open, or null
    function left(): var {
        if (!returns || !app.on)
            return null;
        try {
            const o = JSON.parse(file.text());
            return o && o.open === true ? o : null;
        } catch (e) {
            return null;
        }
    }
    // it is not put up again: it was shut, or is not to come back
    function passOver(): void {
        ready = true;
        if (returns)
            keep();
        else
            blank();
    }
    // It is to be put up again as `j` says, once its turn comes (comeUp).
    // On Hyprland a rule is made first (Windows, Hypr.comeBackRule), so
    // that it maps where it was.
    function expect(j: var): void {
        const p = {};
        for (const k of ["x", "y", "w", "h", "ws", "wsId", "floating", "pinned", "focus", "fw", "fh", "under"])
            if (k in j)
                p[k] = j[k];
        place = p;
        was = j;
        // (one left among the tiles opens at the size it floats at,
        // where that is known, and is tiled from there: Hyprland takes the
        // size it asks for as the one it floats at)
        floatsAt = j.given === true ? null : hub.floatSize(j);
        const size = hub.floatSize(j) ?? (j.w > 0 && j.h > 0 ? [Number(j.w), Number(j.h)] : null);
        if (size && app.keepsSize && (Math.abs(openW - size[0]) > 1 || Math.abs(openH - size[1]) > 1)) {
            given = j.given === true;
            own = given ? null : [openW, openH];
            openW = size[0];
            openH = size[1];
        }
    }
    // The window left open put up again, once. What its app carries with
    // it is given back only now: until the window is up, a plate put back
    // meanwhile would take the tab for the shut window's. (Opened by you
    // while it waited its turn, it is left as you opened it.)
    function comeUp(): void {
        if (ready)
            return;
        if (was && !up) {
            cameBack = true;
            arriving = true;
            unsaid = true;
            owed = was.pane && typeof was.pane === "object" ? was.pane : null;
            if (app.resumes) {
                try {
                    app.resumes(was);
                } catch (e) {
                    Logger.warn("windows", `${app.key} comes back without what it showed: ${e?.message ?? e}`);
                }
            }
            app.raise();
        }
        ready = true;
        keep();
    }
    // its pane is made: what it showed is given back to it, once the whole
    // of the window has settled
    onWindowChanged: if (window && owed)
        Qt.callLater(giveBack)
    function giveBack(): void {
        const c = owed;
        if (!c || !window)
            return;
        owed = null;
        try {
            window.shows?.takes(c);
        } catch (e) {
            Logger.warn("windows", `${app.key}'s window comes back without what it showed: ${e?.message ?? e}`);
        }
    }
    // the rule of Hypr.comeBackRule has been made (or may have been) and
    // is not yet turned off
    property bool ruleSent: false

    function ruleOff(): void {
        if (!ruleSent)
            return;
        ruleSent = false;
        hub.ruleOff(app.key);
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
        if (!Hypr.ours(t.lastIpcObject?.pid)) {
            Hyprland.refreshToplevels();
            return;
        }
        was = null;
        fresh = false;
        // (the rule goes once the window is settled: it also keeps the
        // keyboard from it, should it ask for it)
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
        hub.putBack(t, w);
        hub.ask();
        if (unsaid) {
            drawnLate.restart();
            quiet.pictures = 0;
            // (it may have drawn itself already, and have no more to draw)
            window?.redraw();
        }
    }

    // ---- behind its stand-in ----
    // Over a restart (hypr/restart.sh) a stand-in with the old window's
    // picture is in the window's place, and in front of it, unseen as it
    // is, until it has drawn itself (hypr/standins/). Hyprland is told
    // when that is: it is in its place, has what it showed, has drawn
    // itself at the size it has there and then nothing new for a moment;
    // or it has had long enough (some never stop, and one on a workspace
    // out of sight may never begin).
    // yet to be told
    property bool unsaid: false
    // up for the first time since the restart: a stand-in is looked for
    property bool arriving: false
    // one is there
    readonly property bool held: arriving && Hyprland.toplevels.values.some(t => Hypr.standsFor(t) === app.title)
    onHeldChanged: if (!held)
        Qt.callLater(released)
    function released(): void {
        if (held || !up || !arriving)
            return;
        // it has its place now, and the size it has there is no size you
        // gave it
        arriving = false;
        settling.restart();
        hub.ask();
        placeLater.restart();
    }
    // (Hyprland's answer may be the one it gave meanwhile, which was not
    // taken and is no change now: taken once this asking is answered. Not
    // before: a fullscreen one gets its place only as its stand-in goes.)
    Timer {
        id: placeLater

        interval: 1000
        onTriggered: root.placeNow()
    }
    // The window has drawn itself once more (components/AppWindow says).
    // Its first pictures may be of the size it opened at, stretched to the
    // place it has; and the one just shown may have been begun before the
    // size changed, so there have to be two at the right one: true, where
    // another is wanted.
    function drew(): bool {
        if (!unsaid || !drawnLate.running)
            return false;
        const s = toplevel?.lastIpcObject?.size;
        const right = !!window && !!s && Math.abs(window.width - s[0]) <= 1 && Math.abs(window.height - s[1]) <= 1;
        quiet.pictures = right ? quiet.pictures + 1 : 0;
        quiet.beats = 0;
        quiet.restart();
        return right && quiet.pictures < 2;
    }
    function settled(): void {
        quiet.stop();
        drawnLate.stop();
        if (!held)
            arriving = false;
        if (!unsaid)
            return;
        unsaid = false;
        ruleOff();
        if (toplevel)
            Hypr.standInSettled(toplevel.address);
    }
    // (two beats, not one: the next window being made holds the shell up,
    // and the first may come before what is waiting to be drawn)
    Timer {
        id: quiet

        property int beats: 0
        property int pictures: 0

        interval: 80
        repeat: true
        onTriggered: {
            beats = root.owed || pictures < 2 ? 0 : beats + 1;
            if (beats >= 2)
                root.settled();
        }
    }
    Timer {
        id: drawnLate

        interval: 4000
        onTriggered: root.settled()
    }
    FileView {
        id: file

        path: root.app.comesBack ? (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/" + (root.app.keptAs || "criticality-window-" + root.app.key) : ""
        blockLoading: true
        printErrors: false
    }
}
