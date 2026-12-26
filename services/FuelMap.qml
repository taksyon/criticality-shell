// services/FuelMap.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config

// The fuel map (modules/fuelmap): the workspaces zoomed out to a line of
// cards, as the bar's fuel cells are a line of them, to pick one from.
//
// The touchpad's four-finger swipe up brings it: Hyprland's gestures.lua
// writes the gesture's course to `path` as it goes, one line, "<id>
// <live|done> <x> <y>": the gesture's own id, whether the fingers are
// still down, and how far they have gone across and up since it began
// (touchpad units, right and down positive). The map follows the fingers
// out of the screen (`rise`, all the way out fuelmap.riseDistance up) and back
// in; across, they run along the line (fuelmap.swipeDistance a workspace;
// the way the fingers go: left towards the cards on the left). Letting go zooms
// into the workspace picked, or, with the fingers brought most of the way
// back down, into the one you were on, as if nothing had happened: past
// half way up it goes, under half it stays, and a quick flick decides
// what is close (`going`). Also
//
//   crit-shell ipc call fuelmap toggle | open | close
//
// opened by hand, it waits for a click, a tap, or the arrows and Enter;
// closed by hand, it zooms back into the workspace you were on.
Singleton {
    id: root

    readonly property bool enabled: Config.fuelmap.enabled
    property bool open: false
    // (the way back in sounds as it starts: FuelMapWindow.go)
    onOpenChanged: if (open)
        Sounds.move(Sounds.pick("map-out", "panel-out"))
    // held by the fingers: the gesture goes on
    property bool steered: false
    // how far the fingers have taken it along the line since it opened,
    // in workspaces (positive: on to the next)
    property real drift: 0
    // how far out of the screen the fingers have drawn it: 0 the screen
    // itself .. 1 the line (a swipe that says nothing of up: all the way)
    property real rise: 1
    readonly property real riseDistance: Math.max(30, Config.fuelmap.riseDistance)
    // three quarters of the way up it springs all the way out and stays
    // there (`locked`) for the rest of the gesture, whatever the fingers
    // do on their way along the line: letting go then goes to the card
    // picked. Short of that it follows the fingers up and back down.
    readonly property real lockAt: 0.75
    property bool locked: false
    // the gesture it is locked for
    property string gesture: ""
    // letting go now would go to the card picked (not back to where you
    // were): past half way up, or short of it on a quick flick up, and
    // not on a quick flick down short of the top
    property bool going: true

    // where it was opened from, kept as it opened: the workspace you were
    // on (`home`, the one it goes back to) and the screen it is drawn on
    property int home: 1
    property string screenName: ""

    // the fingers lifted: go to the workspace picked, or (`back`) stay on
    // the one you were on (`landing` until the map is put away, for a map
    // not up yet to see)
    signal landed(back: bool)
    property bool landing: false
    // closed by hand while it is up: the map zooms back in and then calls
    // finish(); opened again by hand while it does, it comes back out
    signal dismiss
    signal reopen

    // each program's colour, kept from one opening to the next: class ->
    // index into the map's tones, in the order they were first seen
    property var toneMemo: ({})
    property int toneNext: 0

    readonly property string path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/criticality-fuelmap"
    // what the file said last: it is read again on any change, and its
    // first reading is an old gesture's
    property string last: ""
    property bool primed: false
    // the fingers' last few heights, for how fast they went at the end:
    // {t: ms, y: units}
    property var samples: []
    // units a second up (or down) that make a flick
    readonly property real flick: 400

    function toggle(): void {
        if (open)
            close();
        else
            show();
    }

    function grab(): void {
        home = Hyprland.focusedWorkspace?.id ?? 1;
        screenName = Hyprland.focusedMonitor?.name ?? "";
    }

    function show(): void {
        if (!enabled)
            return;
        if (open) {
            // (back out: nothing is waited for any more, or it would go a
            // second after it was put away)
            fallback.stop();
            reopen();
            return;
        }
        grab();
        steered = false;
        landing = false;
        drift = 0;
        rise = 1;
        locked = false;
        going = true;
        open = true;
    }

    // put away: zoomed back into where you were, if it is up
    function close(): void {
        if (!open)
            return;
        dismiss();
        fallback.restart();
    }

    // the map has zoomed back in (or never answered): gone
    function finish(): void {
        fallback.stop();
        open = false;
        steered = false;
        landing = false;
        drift = 0;
    }

    Timer {
        id: fallback

        interval: 1000
        onTriggered: root.finish()
    }

    function tone(cls: string): int {
        if (root.toneMemo[cls] === undefined) {
            const memo = Object.assign({}, root.toneMemo);
            memo[cls] = root.toneNext++;
            root.toneMemo = memo;
        }
        return root.toneMemo[cls];
    }

    // how fast the fingers were going up and down at the end, in units a
    // second (down positive), over the last 40 ms or more
    function speed(): real {
        const s = samples;
        if (s.length < 2)
            return 0;
        const end = s[s.length - 1];
        for (let i = s.length - 2; i >= 0; i--)
            if (end.t - s[i].t >= 40 || i === 0)
                return end.t > s[i].t ? (end.y - s[i].y) * 1000 / (end.t - s[i].t) : 0;
        return 0;
    }

    function decide(): bool {
        const v = speed();
        if (v > flick && rise < 0.8)
            return false;
        return rise >= 0.5 || (rise > 0.25 && -v > flick);
    }

    // how far out the fingers have it: all the way, for good, once they
    // have been three quarters up
    function follow(id: string, y: real): void {
        if (id !== gesture) {
            gesture = id;
            locked = false;
        }
        if (locked || -y >= lockAt * riseDistance) {
            locked = true;
            rise = 1;
            return;
        }
        rise = Math.max(0, Math.min(1, -y / riseDistance));
    }

    function take(text: string): void {
        const line = text.trim();
        if (!line || line === last)
            return;
        last = line;
        if (!primed) {
            primed = true;
            return;
        }
        const m = line.match(/^(\S+)\s+(live|done)\s+(-?[\d.]+)(?:\s+(-?[\d.]+))?/);
        if (!m || !enabled)
            return;
        const across = Number(m[3]) / Math.max(20, Config.fuelmap.swipeDistance);
        const y = m[4] === undefined ? -riseDistance : Number(m[4]);
        follow(m[1], y);
        const now = Date.now();
        const s = samples.filter(p => now - p.t < 200);
        s.push({
            t: now,
            y: y
        });
        samples = s.slice(-4);
        if (m[2] === "live") {
            if (!open || !steered) {
                if (!open)
                    grab();
                landing = false;
                steered = true;
                open = true;
            }
            drift = across;
            going = decide();
            return;
        }
        // let go, most of the way out or back in; a swipe too quick to
        // have been read while it went opens and lands at once (and one
        // brought back down before it was ever read changes nothing)
        going = decide();
        const back = !going;
        samples = [];
        locked = false;
        drift = across;
        steered = false;
        if (!open && back)
            return;
        if (!open)
            grab();
        landing = true;
        open = true;
        landed(back);
    }

    FileView {
        path: root.path
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.take(text())
        onLoadFailed: root.primed = true
    }

    IpcHandler {
        target: "fuelmap"

        // the fuel map: the line of workspaces
        function toggle(): void {
            root.toggle();
        }
        function open(): void {
            root.show();
        }
        function close(): void {
            root.close();
        }
    }

    // The wallpaper as the map draws it behind the cards ("" for none: a
    // colour, the live core, the map off). The wallpaper's own window on
    // each screen holds it decoded at the size the map asks for
    // (modules/background/Wallpaper.qml): the same request in a window of
    // the same screen and scale, so the map's image comes out of the image
    // cache on its first frame instead of being decoded as it opens. Held
    // outside any window it missed: the size asked for is scaled by the
    // window's scale.
    readonly property string wallpaperSource: enabled && !Config.wallpaper.live && !Wallpapers.solid && Wallpapers.current !== "" ? "file://" + Wallpapers.current : ""
    // the screens whose window holds it: {screen name: source}
    property var held: ({})
    readonly property bool wallpaperHeld: wallpaperSource !== "" && Quickshell.screens.every(s => held[s.name] === wallpaperSource)

    function hold(screen: string, source: string): void {
        const h = Object.assign({}, held);
        h[screen] = source;
        held = h;
    }
}
