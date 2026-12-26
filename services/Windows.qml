// services/Windows.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Criticality

// The keepers of the apps' windows (WindowKeep.qml), one for each app of
// services/ShellApps.qml whose window has a title, and what they share:
// one asking of Hyprland, the file of the sizes you gave
// ($XDG_STATE_HOME/criticality/windows.json: {"storage": [1200, 800]}),
// and the start, when the windows left open by the shell before this one
// are put up again (windows.comeBack).
// A service reads this only inside a function or a handler, never in a
// binding or Component.onCompleted: making it makes ShellApps, which
// reads most services.
Singleton {
    id: root

    Variants {
        id: keepers

        model: ShellApps.all.filter(a => a.title !== "")

        WindowKeep {
            hub: root
        }
    }
    function keeper(key: string): WindowKeep {
        return keepers.instances.find(k => k.app.key === key) ?? null;
    }
    // ask for an app's window: ShellApp.summon
    function summon(key: string, toggle: bool, over = false): void {
        ShellApps.find(key)?.summon(toggle, over);
    }

    // the size a window at `place` would float at: [w, h], or null (a
    // tiled one has the size it last floated at, if it did)
    function floatSize(place: var): var {
        const tiled = place?.floating === false;
        const w = Number(tiled ? place?.fw : place?.w);
        const h = Number(tiled ? place?.fh : place?.h);
        return w > 0 && h > 0 ? [w, h] : null;
    }
    // ask Hyprland where the windows are, a moment from now
    function ask(): void {
        whereLater.restart();
    }
    Timer {
        id: whereLater

        interval: 350
        onTriggered: root.look()
    }
    function look(): void {
        if (!keepers.instances.some(k => k.toplevel))
            return;
        Hyprland.refreshToplevels();
        readOrder();
    }
    // floated, tiled or pinned by hand; one fullscreen, or no more, which
    // hides the others; or another window has the keyboard, which a click
    // gives it and raises it with
    Connections {
        target: Hyprland
        enabled: keepers.instances.some(k => k.tracks && k.toplevel)

        function onRawEvent(event: HyprlandEvent): void {
            if (["changefloatingmode", "pin", "fullscreen", "activewindowv2"].includes(event.name))
                root.ask();
        }
    }

    // Hyprland says nothing of a window dragged about, so while one that
    // is to come back has the keyboard (which one being moved does) it is
    // asked now and then: a shell that goes with no warning has a place
    // that recent. (The places alone: a drag puts no window over another
    // that the keyboard coming to it had not.)
    Timer {
        interval: 4000
        repeat: true
        running: keepers.instances.some(k => k.returns && (k.toplevel?.activated ?? false))
        onTriggered: Hyprland.refreshToplevels()
    }

    // the most a side of a kept size can be
    readonly property int most: 16384
    property bool begun: false
    // a size was taken (seed) before the file of sizes was read
    property bool seeded: false
    // This shell is the first of the login session (known from begin()):
    // services/Login.qml tells a restart of the shell within a session
    // from a new one. With no session file there, a window's kept file in
    // $XDG_RUNTIME_DIR (WindowKeep.kept: written by every shell since
    // login, by builds before the session file too) says a shell has run
    // in this session already.
    property bool newSession: false
    // Once, from shell.qml: the sizes you gave, then the windows left open
    // (the file was read as this was made: services/StateFile.qml), but
    // for those of a session before: a new login starts with none. An
    // app whose size is for the session only (ShellApp.sessionSize) takes
    // none in a new session: its window opens at its own first size.
    function begin(): void {
        if (begun)
            return;
        take(sizeFile.value, false);
        newSession = !Login.restarted && (Login.before !== "" || !keepers.instances.some(k => k.kept()));
        begun = true;
        let dropped = false;
        for (const k of keepers.instances) {
            if (newSession && k.app.sessionSize && k.openW > 0) {
                k.openW = k.openH = 0;
                dropped = true;
            }
        }
        if (seeded || dropped)
            saveSizes();
        // (once the log is open: Logging, made first, puts that off to here.
        // It knows how the shell before this one ended.)
        Qt.callLater(bringBack);
    }

    // ---- the windows left open, put up again ---------------------------
    // One after another, with a breath between, the bar first: each holds
    // the shell up while it is made. On Hyprland one eval makes a rule for
    // each beforehand (Hypr.comeBackRule), so that it maps where it was;
    // they are put up once Hyprland has the rules, or a moment later at
    // most, and are then sent back once listed (WindowKeep.putBack).
    // Where a stand-in holds a window's place (a restart through
    // hypr/restart.sh, hypr/standins/), that sees it there instead, with
    // the keyboard and the order of the floating windows.
    property var queue: []
    // those that came back, till the last is in its place
    property var coming: []
    // Hyprland has the rules (or is not waited for)
    property bool ruled: false
    // the bar is on the screen (modules/drawers/ContentWindow.qml says, or
    // it is not waited for)
    property bool framed: false
    onFramedChanged: goOn()
    // the first of them has been put up
    property bool going: false
    // the window that had the keyboard before the first came: Hyprland
    // gives it to a new window the rule did not reach
    property string had: ""
    // stand-ins held the windows' places as the first came: they hand the
    // keyboard on
    property bool stoodIn: false

    function bringBack(): void {
        const back = newSession ? [] : keepers.instances.map(k => ({
                    keeper: k,
                    was: k.left()
                })).filter(c => c.was);
        // They have taken the shell down twice as they came: not a third
        // time. (Counted up before they come, and forgotten once the shell
        // has stood a while with them. One that was stopped, which its log
        // says, did not fall; with no log any end so soon is a fall.)
        const stopped = Logger.started && Logger.enabled && Logger.previousEnd !== "crashed";
        const falls = newSession || stopped ? 0 : Number(fallsFile.text()) || 0;
        const barred = back.length > 0 && falls >= mostFalls;
        if (barred) {
            const names = back.map(c => c.keeper.app.title).join(", ");
            Logger.error("windows", `the shell went down ${falls} times just after its windows came back: none is brought back this time (${names})`);
            Toasts.show("Windows left shut", `The shell went down ${falls} times just after its windows came back. Open them again by hand: ${names}.`, "warning", "warn", -1);
        }
        const now = barred ? [] : back;
        fell(now.length > 0 ? falls + 1 : 0);
        for (const k of keepers.instances)
            if (!now.some(c => c.keeper === k))
                k.passOver();
        queue = now.map(c => c.keeper);
        coming = queue.slice();
        for (const c of now)
            c.keeper.expect(c.was);
        // (not gated on a Lua config, which Quickshell learns only a
        // moment from now: with the classic one the eval fails at once.
        // The rules a shell that went before its windows were listed left
        // on are turned off first.)
        frameLate.restart();
        if (!Hypr.available) {
            ruled = true;
            goOn();
            return;
        }
        for (const c of now)
            c.keeper.ruleSent = true;
        // (with the rule for every window of the shell's first, which is on
        // its way too, and might get there after these and win. The window
        // of an app that is a process of its own can't say when it is drawn.)
        const rules = now.map(c => `do ${Hypr.comeBackRule(c.keeper.app.key, c.keeper.app.title, c.was, c.keeper.app.process === "")} end`);
        ruling.exec(["hyprctl", "eval", [`do ${Hypr.layoutLua} end`, Hypr.comeBackOff("")].concat(rules, Hypr.standInOnly(now.map(c => c.keeper.app.title))).join("; ")]);
        ruleLate.restart();
    }
    function goOn(): void {
        if (going || !ruled || !framed || queue.length === 0)
            return;
        going = true;
        had = Hyprland.activeToplevel?.address ?? "";
        stoodIn = Hyprland.toplevels.values.some(t => holds(t));
        // Those in front of you first; of a workspace the tiles, from the
        // left and the top as they are most often laid, then the floating
        // ones from the lowest up.
        const here = Hyprland.focusedWorkspace?.name ?? "";
        const rank = k => {
            const w = k.was ?? {};
            const i = kept.indexOf(k.app.key);
            return [w.pinned === true || w.ws === here ? 0 : 1, w.floating === false ? 0 : 1].concat(w.floating === false ? [Number(w.x) || 0, Number(w.y) || 0] : [i < 0 ? kept.length : i, 0]);
        };
        queue = queue.map(k => ({
                    keeper: k,
                    rank: rank(k)
                })).sort((a, b) => a.rank.reduce((d, n, i) => d || n - b.rank[i], 0)).map(c => c.keeper);
        next();
    }
    function next(): void {
        if (queue.length === 0)
            return;
        const k = queue[0];
        queue = queue.slice(1);
        k.comeUp();
        if (queue.length > 0) {
            breath.restart();
            return;
        }
        steady.restart();
        orderLate.restart();
    }
    Timer {
        id: breath

        interval: 30
        onTriggered: root.next()
    }
    Timer {
        id: frameLate

        interval: 3000
        onTriggered: root.framed = true
    }
    Timer {
        id: ruleLate

        interval: 1000
        onTriggered: {
            root.ruled = true;
            root.goOn();
        }
    }
    Process {
        id: ruling

        onExited: {
            root.ruled = true;
            // (turned off while they were on their way: an off sent then
            // could have got there first and found none)
            root.turnOff(root.offs.splice(0));
            root.goOn();
        }
    }
    // the rules to turn off once they are made
    readonly property var offs: []
    function ruleOff(key: string): void {
        if (ruling.running)
            offs.push(key);
        else
            turnOff([key]);
    }
    function turnOff(keys: var): void {
        if (keys.length > 0)
            Quickshell.execDetached(["hyprctl", "eval", keys.map(k => Hypr.comeBackOff(k)).join("; ")]);
    }
    // One is back in its place (its keeper says). It takes no keyboard it
    // had not got: where it took it all the same, that goes back to the
    // window that has it, one of these or another.
    function putBack(t: HyprlandToplevel, was: var): void {
        if (was.focus === true)
            had = t.address;
        else if (was.focus === false && t.activated && had !== "" && had !== t.address && !stoodIn)
            Hypr.focusWindow(had);
        if (coming.length > 0 && queue.length === 0 && !coming.some(k => k.was))
            orderSoon.restart();
    }

    // ---- a shell that goes down as they come back ------------------------
    readonly property int mostFalls: 2
    // how long the shell has to stand with the last of them up
    property int steadyMs: 15000
    // (written there and then: what comes next may be the end)
    function fell(times: int): void {
        const text = String(times);
        if (fallsFile.text() === text || (times === 0 && fallsFile.text() === ""))
            return;
        fallsFile.setText(text);
        fallsFile.waitForJob();
    }
    Timer {
        id: steady

        interval: root.steadyMs
        onTriggered: root.fell(0)
    }
    FileView {
        id: fallsFile

        path: root.runtime + "/criticality-windows-falls"
        blockLoading: true
        printErrors: false
    }
    // Stopped, not fallen: what each shows now is kept, before any window
    // goes (LastCall), and a size you gave a moment ago.
    Connections {
        target: ShellApps

        function onLeavingChanged(): void {
            if (!ShellApps.leaving || !root.begun)
                return;
            for (const k of keepers.instances)
                k.last();
            if (sizesLater.running)
                root.saveSizes();
            orderFile.waitForJob();
            root.fell(0);
        }
    }

    // ---- which floating window is over which -------------------------------
    // From the lowest up, an app's key for a window of the shell's and the
    // address for another's (which outlives the shell's restart). Kept in
    // $XDG_RUNTIME_DIR as Hyprland says it, asked with the rest (ask), and
    // only while a window that is to come back is up.
    readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    readonly property var kept: {
        try {
            const l = JSON.parse(orderFile.text());
            return Array.isArray(l) ? l.map(String) : [];
        } catch (e) {
            return [];
        }
    }
    FileView {
        id: orderFile

        path: root.runtime + "/criticality-windows-order"
        blockLoading: true
        printErrors: false
    }
    function readOrder(): void {
        if (Hypr.available && !asking.connected && keepers.instances.some(k => k.returns && k.toplevel)) {
            asking.said = "";
            asking.connected = true;
        }
    }
    Socket {
        id: asking

        property string said: ""
        path: Hyprland.requestSocketPath
        onConnectedChanged: {
            if (connected) {
                write("j/clients");
                flush();
            } else if (said !== "")
                root.ordered(said);
        }
        parser: SplitParser {
            splitMarker: ""
            // (let go of as soon as it is all there: Hyprland shuts it after
            // its answer, which would be logged as an error each time)
            onRead: data => {
                asking.said += data;
                if (!/\]\s*$/.test(data))
                    return;
                try {
                    JSON.parse(asking.said);
                    asking.connected = false;
                } catch (e) {
                    // more is to come
                }
            }
        }
    }
    // a stand-in for one of the windows that come back (not one of another
    // shell's, or for a window with no keeper, which is not waited for)
    function holds(w: var): bool {
        const title = Hypr.standsFor(w);
        return title !== "" && keepers.instances.some(k => k.app.title === title);
    }
    // Under a fullscreen or a maximised window Hyprland draws of the others
    // on its workspace only those it has as allowed over it: a floating one
    // that is opened, focused or brought to the top there. `c` is one it
    // hides (`all`: every client).
    function hides(all: var, c: var): bool {
        return c.allowedOverFullscreen === false && under(all, c);
    }
    function under(all: var, c: var): bool {
        return !c.pinned && !(Number(c.fullscreen) > 0) && all.some(o => Number(o.fullscreen) > 0 && o.workspace?.id === c.workspace?.id && !(o.grouped ?? []).includes(c.address));
    }
    function ordered(text: string): void {
        let now = [];
        const hidden = new Map();
        try {
            const all = JSON.parse(text);
            // Over a restart with stand-ins those keep the order, and one is
            // over its window until that has drawn itself: nothing is moved
            // under them, and nothing written down till they have gone.
            if (all.some(c => root.holds(c))) {
                if (restacks)
                    coming = [];
                restacks = false;
                ask();
                return;
            }
            const mine = c => keepers.instances.find(k => k.returns && "0x" + k.toplevel?.address === c.address) ?? null;
            for (const c of all) {
                const k = mine(c);
                if (k)
                    hidden.set(k, hides(all, c));
            }
            now = all.filter(c => c.mapped && c.floating).map(c => {
                const k = mine(c);
                return {
                    name: k?.app.key ?? String(c.address),
                    address: String(c.address),
                    // (one that was hidden and is only now being sent back)
                    hidden: hides(all, c) || (k?.place?.under === true && under(all, c))
                };
            });
        } catch (e) {
            return;
        }
        if (coming.length > 0) {
            if (restacks)
                restack(now);
            return;
        }
        hidden.forEach((is, k) => k.covered(is));
        const next = JSON.stringify(now.map(w => w.name));
        if (next !== orderText) {
            orderText = next;
            orderFile.setText(next);
        }
    }
    property string orderText: ""
    // All are back: stacked as they were among themselves and the other
    // programs' floating windows, from the first that is not where it was;
    // one floated since stays on top. (Hyprland puts a new window over all.)
    // Those a fullscreen window hides are stacked by themselves and only
    // ever sent to the bottom: to the top, one would be out in front of it.
    property bool restacks: false
    function restack(now: var): void {
        const steps = [];
        const settle = (those, mode) => {
            const names = those.map(w => w.name);
            const want = kept.filter(n => names.includes(n));
            const all = want.concat(names.filter(n => !want.includes(n)));
            const off = all.map((n, i) => n !== names[i]);
            const moved = mode === "top" ? all.slice(off.includes(true) ? off.indexOf(true) : all.length) : all.slice(0, off.lastIndexOf(true) + 1).reverse();
            for (const n of moved)
                steps.push([mode, "address:" + those.find(w => w.name === n).address]);
        };
        settle(now.filter(w => w.hidden), "bottom");
        settle(now.filter(w => !w.hidden), "top");
        restacks = false;
        coming = [];
        if (steps.length > 0) {
            if (Hyprland.usingLua)
                Hypr.dispatch(`function() ${steps.map(([mode, a]) => `hl.dispatch(hl.dsp.window.alter_zorder({ mode = "${mode}", window = ${Hypr.lua(a)} }))`).join("; ")} end`);
            else
                Quickshell.execDetached(["hyprctl", "--batch", steps.map(([mode, a]) => `dispatch alterzorder ${mode},${a}`).join("; ")]);
        }
        ask();
    }
    function settleOrder(): void {
        if (coming.length === 0)
            return;
        orderLate.stop();
        restacks = true;
        if (Hypr.available)
            readOrder();
        else
            coming = [];
    }
    Timer {
        id: orderSoon

        interval: 150
        onTriggered: root.settleOrder()
    }
    // (one that never came up is not waited for)
    Timer {
        id: orderLate

        interval: 5000
        onTriggered: root.settleOrder()
    }
    // The sizes the file gives: at the start, and when it is changed
    // elsewhere (`outside`), when a shut window whose size is gone from it
    // goes back to its own. An open window keeps the size it opens at
    // until it is shut.
    function take(sizes: var, outside: bool): void {
        for (const k of keepers.instances) {
            if (!k.app.keepsSize || (outside && k.up))
                continue;
            const s = sizes?.[k.app.key];
            const w = Array.isArray(s) ? Number(s[0]) : 0;
            const h = Array.isArray(s) ? Number(s[1]) : 0;
            // (a size no screen has was not given by you)
            if (w >= 1 && h >= 1 && w <= most && h <= most) {
                k.openW = Math.round(w);
                k.openH = Math.round(h);
            } else if (outside) {
                k.openW = k.openH = 0;
            }
        }
    }
    // The sizes as the file has them: for an open window the size it
    // would keep were it shut now (the size it opens at is not changed
    // under it).
    function sizesValue(): var {
        const out = {};
        for (const k of keepers.instances) {
            const s = (k.up ? k.yours() ?? k.own : null) ?? [k.openW, k.openH];
            if (s[0] > 0 && s[1] > 0)
                out[k.app.key] = s;
        }
        return out;
    }
    // a save asked for before the file was handed over (a seed at the start)
    property bool owed: false
    function saveSizes(): void {
        if (!begun)
            return;
        // (the same text as the file's writes nothing)
        owed = !sizeFile.save(sizesValue());
    }
    // An open window has another size: written down a moment later, so
    // that a shell that goes with the window still open (a restart, the
    // end of the session) has the size you gave it.
    function note(): void {
        sizesLater.restart();
    }
    Timer {
        id: sizesLater

        interval: 1000
        onTriggered: root.saveSizes()
    }
    // A size for an app with none kept: the assistant's, which was kept
    // with its conversations once (and is from a session before: not
    // taken in a new one by an app whose size is for the session).
    function seed(key: string, w: real, h: real): void {
        const k = keeper(key);
        if (!k || !k.app.keepsSize || k.up || k.openW > 0 || !(w > 0 && h > 0))
            return;
        if (k.app.sessionSize && newSession)
            return;
        k.openW = w;
        k.openH = h;
        seeded = true;
        saveSizes();
    }
    // back to the window's own size ("": every app). One that is open
    // keeps its size until it is shut.
    function forget(key: string): void {
        for (const k of keepers.instances)
            if ((key === "" || k.app.key === key) && !k.up)
                k.openW = k.openH = 0;
        saveSizes();
    }
    StateFile {
        id: sizeFile

        name: "windows.json"
        tag: "windows"
        onTaken: (value, outside) => {
            if (outside)
                root.take(value, true);
            else if (root.owed)
                root.saveSizes();
        }
    }
}
