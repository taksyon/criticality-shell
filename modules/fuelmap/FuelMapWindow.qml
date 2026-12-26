// modules/fuelmap/FuelMapWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components
import Criticality

// FUEL MAP: the workspaces zoomed out to a line of cards on the screen it
// was opened on, as the bar's fuel cells are a line of them. Each card is
// the screen's work area in small (the bar stays where it is, dimmed): the
// one you were on draws back into its card among the others, its windows
// at their places, each program in a colour of its own (the same on every
// card, and kept from one opening to the next). Over each card its number
// plate, ON LINE on the one you were on; under it a row for each window,
// the last used first.
//
// The four-finger swipe up draws it out of the screen as the fingers go
// up (and back into it as they come down), and the same fingers run along
// the line (services/FuelMap): the card they are on grows and the one they
// leave shrinks back, the line catching a little on each card as it
// passes. Past half way up, letting go zooms into that card, which goes to
// that workspace; brought back down under half way, into the one you were
// on, as if nothing had happened. A line under the cards says which.
// Opened by hand: the arrows, the wheel, a drag along the line on the
// touchscreen pick, Enter, a click or a tap goes, Escape, a click off the
// cards or a stroke down on the touchscreen zooms back into the workspace
// you were on. The fingers on the touchpad steer an open one too, without
// closing it.
PanelWindow {
    id: root

    // the screen and the workspace it opened from, kept as it opened
    screen: Quickshell.screens.find(s => s.name === FuelMap.screenName) ?? Quickshell.screens[0]
    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property int home: FuelMap.home

    // The work area: the screen less the edges kept clear of windows (the
    // bar, the frame), as it opened. The cards are the work area in small,
    // so the card zooms into exactly where the windows are.
    property var res: [0, 0, 0, 0]
    readonly property real workW: Math.max(1, width - res[0] - res[2])
    readonly property real workH: Math.max(1, height - res[1] - res[3])
    readonly property real cardW: Math.round(Math.max(Tokens.s(300), workW * 0.26))
    readonly property real cardH: Math.round(cardW * workH / workW)
    readonly property real pitch: cardW + Tokens.s(44)

    // the workspaces on the line: 1 up to the last there is, and at least
    // as many as the bar shows at a time
    readonly property int count: {
        let most = Math.max(1, Config.bar.workspaces.shown, home);
        for (const ws of Hyprland.workspaces.values)
            if (ws.id > 0)
                most = Math.max(most, ws.id);
        return most;
    }

    // every window, by workspace id: {cls, name, short, title, x, y, w, h,
    // floating, focus, full, icon, addr} with the place as shares of its
    // screen's work area
    property var windows: ({})
    property bool loaded: false
    property string lastRead: ""
    // the toplevels by address, for the windows' pictures
    readonly property var tops: {
        const by = {};
        for (const t of Hyprland.toplevels.values) {
            by["0x" + t.address] = t;
            by[t.address] = t;
        }
        return by;
    }

    // where along the line it is, in cards from the first (0 is
    // workspace 1); the fingers run it freely, it settles on a card to go
    property real at: 0
    // the card it opened on (the one it goes back into)
    property int start: 0
    // where the fingers' drift counts from: the card it opened on, or the
    // one picked by hand when they took hold of an open map
    property real base: 0
    readonly property int picked: Math.max(0, Math.min(count - 1, Math.round(at)))
    // the card under the pointer (marked; the line stays where it is)
    property int hovered: -1

    // opened by the fingers: the zoom is theirs until they let go
    property bool fingered: false
    // the line is in hand (the fingers on the touchpad, or a finger
    // dragging it on the touchscreen) rather than settled on a card
    property bool steering: false
    property bool dragging: false
    // where the line is drawn, in cards: in hand it catches a little on
    // each card as it passes it (and runs freely between); settled, it
    // glides onto the card picked
    property real view: 0
    // brought down towards the screen, the line leans back onto the card
    // you are on: under half way (where letting go stays) it is on that
    // card, and it runs out to the card picked over the next stretch up
    readonly property real lean: steering && fingered ? smooth((zoom - 0.48) / 0.17) : 1
    readonly property real drawn: leaving ? pos : start + (view - start) * lean
    // the card letting go now goes into
    readonly property int aimed: leaving ? target : steering && fingered ? (FuelMap.going ? picked : start) : picked

    // the line at that card: 0 the screen itself, 1 zoomed out to the line
    property real zoom: 0
    // every window on the card you were on has its picture in
    property bool homeSeen: false
    // when it came, for the log (how long the pictures take)
    readonly property real cameAt: Date.now()
    // the fingers' height, which the zoom follows a frame behind
    property real fingerZoom: 0
    // on the way out: the line glides to `target` (`pos`) as it zooms in
    property bool leaving: false
    property real pos: 0
    property int target: 0
    property bool byFingers: false
    // the workspace picked is on another screen: this fades out instead
    // of zooming into a card the screen won't show
    property real fade: 1
    // the pointer or a finger has been used: the keys' legend goes
    property bool pointed: false
    // a digit past the last card: the count lights a moment
    property bool refused: false
    // the picked card has held still a moment: its picture goes live
    property bool restful: true
    property bool placed: false

    function smooth(t: real): real {
        t = Math.max(0, Math.min(1, t));
        return t * t * (3 - 2 * t);
    }
    // the number plates come in half way out, the rest of the legends
    // near the end: never drawn large over the zooming screen
    readonly property real tagIn: smooth((zoom - 0.3) / 0.4)
    readonly property real chrome: smooth((zoom - 0.6) / 0.4)

    // the line's scale: the screen at 0, cards at 1; half geometric, so
    // the neighbours come in early without the start rushing
    readonly property real full: workW / cardW
    readonly property real scaleNow: 0.5 * (full + (1 - full) * zoom) + 0.5 * Math.pow(full, 1 - zoom)

    // the cards stand a little above the middle, so the plates and the
    // header over them and the rows and the legend under them sit centred
    readonly property real plateH: plateProbe.implicitHeight + Tokens.s(4)
    readonly property real rowH: rowFont.height + Tokens.s(5)
    readonly property real listH: rowH * 5 + Tokens.s(10)
    readonly property real above: Tokens.s(6) + plateH + Tokens.s(14) + header.height + Tokens.s(6)
    readonly property real below: listH + Tokens.s(20) + footer.height
    readonly property real lift: Math.max(0, (below - above) / 2)
    // the middle of the line on the screen
    readonly property real midX: res[0] + workW / 2
    readonly property real midY: res[1] + workH / 2 - lift * zoom

    function pick(i: int): void {
        if (!leaving)
            at = Math.max(0, Math.min(count - 1, i));
    }

    // the line drawn where `at` says: caught on each card in hand, glided
    // onto the card picked otherwise
    function aimView(): void {
        if (leaving)
            return;
        if (steering) {
            glideView.stop();
            view = dragging ? at : at - 0.8 * Math.sin(2 * Math.PI * at) / (2 * Math.PI);
        } else if (Math.abs(view - picked) > 0.0001 && !(glideView.running && glideView.to === picked)) {
            glideView.from = view;
            glideView.to = picked;
            glideView.restart();
        }
    }
    onAtChanged: aimView()
    onSteeringChanged: aimView()

    NumberAnimation {
        id: glideView

        target: root
        property: "view"
        duration: 180 * Tokens.anim.speed
        easing.type: Easing.OutCubic
    }

    // Away: the line glides onto the card (from where it is drawn) as it
    // zooms into it, then the map goes. Every way out comes through here.
    function go(i: int, fingers: bool): void {
        if (leaving)
            return;
        zoomOut.stop();
        glideView.stop();
        const to = Math.max(0, Math.min(count - 1, Math.round(i)));
        const from = drawn;
        pos = from;
        target = to;
        byFingers = fingers;
        leaving = true;
        Sounds.stop(Sounds.pick("map-out", "panel-out"));
        // (the workspace it switches to says nothing over it)
        Sounds.leadMove(Sounds.pick("map-in", "panel-in"));
        steering = false;
        dragging = false;
        at = to;
        const ws = Hypr.workspaceById(to + 1);
        const elsewhere = !!ws?.monitor && !!monitor && ws.monitor !== monitor;
        const dur = (140 + 200 * zoom) * Tokens.anim.speed;
        glide.from = from;
        glide.to = to;
        glide.duration = Math.abs(to - from) < 0.01 ? 0 : Math.min(200 * Tokens.anim.speed, dur);
        shrink.from = zoom;
        shrink.to = elsewhere ? zoom : 0;
        shrink.duration = dur;
        fadeAway.to = elsewhere ? 0 : 1;
        fadeAway.duration = dur;
        exit.restart();
        if (to + 1 !== home)
            Hypr.focusWorkspace(to + 1, Config.fuelmap.instantSwitch && !elsewhere);
    }
    function back(fingers: bool): void {
        go(start, fingers);
    }

    ParallelAnimation {
        id: exit

        NumberAnimation {
            id: glide

            target: root
            property: "pos"
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: shrink

            target: root
            property: "zoom"
            easing.type: Easing.BezierSpline
            // let go by the fingers it carries on as they left it,
            // without a start of its own; by hand, a gentle slide in
            easing.bezierCurve: root.byFingers ? [0.25, 0.5, 0.3, 1, 1, 1] : Tokens.anim.slide
        }
        NumberAnimation {
            id: fadeAway

            target: root
            property: "fade"
            easing.type: Easing.OutCubic
        }
        onFinished: FuelMap.finish()
    }

    // opened by hand: out of the screen and into the line
    NumberAnimation {
        id: zoomOut

        target: root
        property: "zoom"
        to: 1
        duration: 300 * Tokens.anim.speed
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Tokens.anim.popoutCurve
    }

    // the fingers' height, eased into, so a sparse reading doesn't jump
    // and the smallest twitch of the fingers doesn't shake it; slower on
    // the spring out to the top when it holds there
    FrameAnimation {
        running: root.fingered && root.steering && !root.leaving
        onTriggered: root.zoom += (root.fingerZoom - root.zoom) * (1 - Math.exp(-frameTime / (FuelMap.locked ? 0.07 : 0.03)))
    }

    // the picked card's picture goes live once it has held still a moment
    Timer {
        id: rest

        interval: 150
        onTriggered: root.restful = true
    }
    onPickedChanged: {
        // (not the card it opens on: the map has its own way out)
        if (!leaving && placed)
            Sounds.play("tick");
        restful = false;
        rest.restart();
    }

    Timer {
        id: refusal

        interval: 150
        onTriggered: root.refused = false
    }

    Component.onCompleted: {
        // the shell's own edges at once (the screens' as Hyprland has
        // them follow a moment later: `screens`)
        const z = Reserved.zones[screen?.name ?? ""];
        const r = monitor?.lastIpcObject?.reserved;
        res = Array.isArray(z) && z.length === 4 ? z.slice() : Array.isArray(r) && r.length === 4 ? r.slice() : [0, 0, 0, 0];
        start = Math.max(0, home - 1);
        base = start;
        fingered = FuelMap.steered;
        steering = FuelMap.steered;
        at = start + (FuelMap.steered || FuelMap.landing ? FuelMap.drift : 0);
        view = at;
        if (fingered) {
            fingerZoom = FuelMap.rise;
            zoom = FuelMap.rise;
        } else if (!FuelMap.landing) {
            zoomOut.start();
        }
        placed = true;
        aimView();
        // a swipe let go before this was here: straight into the card
        if (FuelMap.landing)
            go(FuelMap.going ? picked : start, true);
    }

    // the fingers run along the line, from where they took hold of it
    function steerTo(drift: real): void {
        const hi = count - 1;
        let t = base + drift;
        // run past either end, the line gives a little and no more: the
        // way back starts at once
        if (t > hi + 0.5) {
            base -= t - hi - 0.5;
            t = hi + 0.5;
        } else if (t < -0.5) {
            base += -0.5 - t;
            t = -0.5;
        }
        const over = t > hi ? t - hi : t < 0 ? t : 0;
        if (!leaving)
            at = over ? (over > 0 ? hi : 0) + 0.25 * over / (1 + Math.abs(over)) : t;
    }

    Connections {
        target: FuelMap

        function onSteeredChanged(): void {
            if (FuelMap.steered && !root.leaving) {
                // the fingers take hold of a map opened by hand: they
                // run on from the card picked
                if (!root.fingered)
                    root.base = root.picked;
                root.steering = true;
            }
        }
        function onDriftChanged(): void {
            if (FuelMap.steered)
                root.steerTo(FuelMap.drift);
        }
        function onRiseChanged(): void {
            if (FuelMap.steered && root.fingered && !root.leaving)
                root.fingerZoom = FuelMap.rise;
        }
        function onLanded(back: bool): void {
            root.steerTo(FuelMap.drift);
            if (!root.fingered) {
                // steering a map opened by hand: it stays open, settled
                // on the card the fingers left it at
                root.steering = false;
                root.at = root.picked;
                return;
            }
            if (back)
                root.back(true);
            else
                root.go(root.picked, true);
        }
        function onDismiss(): void {
            root.back(false);
        }
        function onReopen(): void {
            // asked out again while it zooms back in, before anything was
            // switched: it comes back out
            if (!root.leaving || root.target !== root.start)
                return;
            exit.stop();
            root.leaving = false;
            Sounds.stop(Sounds.pick("map-in", "panel-in"));
            // (however soon after: the way in hushes a stroke, not its own
            // turning back)
            if (Sounds.moving)
                Sounds.lead(Sounds.pick("map-out", "panel-out"));
            root.fade = 1;
            root.at = root.start;
            root.view = root.pos;
            root.aimView();
            zoomOut.from = root.zoom;
            zoomOut.start();
        }
    }

    // what is where: read at once, and again (a moment later) whenever a
    // window comes, goes or moves while the map is up
    function take(text: string): void {
        if (text === lastRead && loaded)
            return;
        lastRead = text;
        let list = [];
        try {
            list = JSON.parse(text);
        } catch (e) {
            Logger.warn("fuelmap", `can't read hyprctl clients: ${e}`);
        }
        const icons = {};
        const out = {};
        // in the order they stand, so the colours go out left to right
        list.sort((a, b) => (a.workspace?.id ?? 0) - (b.workspace?.id ?? 0) || (a.at?.[0] ?? 0) - (b.at?.[0] ?? 0));
        for (const c of list) {
            const id = c.workspace?.id ?? 0;
            if (id <= 0 || c.mapped === false || c.hidden || Hypr.standsIn(c.title))
                continue;
            const m = mons[c.monitor] ?? {
                x: 0,
                y: 0,
                w: width,
                h: height,
                r: res
            };
            const r = m.r;
            const ww = Math.max(1, m.w - r[0] - r[2]);
            const wh = Math.max(1, m.h - r[1] - r[3]);
            const cls = c.class || c.initialClass || "";
            if (icons[cls] === undefined)
                icons[cls] = Quickshell.iconPath(DesktopEntries.heuristicLookup(cls)?.icon ?? "", true);
            FuelMap.tone(cls);
            (out[id] = out[id] ?? []).push({
                cls: cls,
                name: nameOf(cls, c.title || ""),
                short: (cls.split(".").pop() || "WINDOW").toUpperCase(),
                title: c.title || "",
                x: ((c.at?.[0] ?? 0) - m.x - r[0]) / ww,
                y: ((c.at?.[1] ?? 0) - (m?.y ?? 0) - r[1]) / wh,
                w: (c.size?.[0] ?? 0) / ww,
                h: (c.size?.[1] ?? 0) / wh,
                floating: !!c.floating,
                focus: c.focusHistoryID ?? 99,
                full: c.fullscreen ?? 0,
                icon: icons[cls],
                addr: c.address ?? ""
            });
        }
        windows = out;
        loaded = true;
    }

    // The screens, as Hyprland has them: where each is, its size the
    // windows' way (turned, the other way round) and the edges kept clear
    // there, which the windows' places are shares of. Read first, then
    // the windows.
    property var mons: ({})
    function takeScreens(text: string): void {
        let list = [];
        try {
            list = JSON.parse(text);
        } catch (e) {
            Logger.warn("fuelmap", `can't read hyprctl monitors: ${e}`);
        }
        const by = {};
        for (const o of list) {
            const turned = (o.transform ?? 0) % 2 === 1;
            const sw = (o.width ?? 0) / (o.scale || 1);
            const sh = (o.height ?? 0) / (o.scale || 1);
            const r = Array.isArray(o.reserved) && o.reserved.length === 4 ? o.reserved.slice() : [0, 0, 0, 0];
            by[o.id] = {
                x: o.x ?? 0,
                y: o.y ?? 0,
                w: turned ? sh : sw,
                h: turned ? sw : sh,
                r: r
            };
            if (o.name === screen?.name && r.join() !== res.join())
                res = r;
        }
        mons = by;
    }
    Process {
        running: true
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: root.takeScreens(text)
        }
        onExited: reading.running = true
    }

    Process {
        id: reading

        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: root.take(text)
        }
        onExited: code => {
            if (code !== 0 && !root.loaded)
                root.take("[]");
        }
    }
    Timer {
        id: reread

        interval: 80
        onTriggered: if (!reading.running)
            reading.running = true
    }
    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            if (["openwindow", "closewindow", "movewindowv2", "changefloatingmode", "fullscreen"].includes(event.name))
                reread.restart();
        }
    }

    // the programs' colours: each its own, kept from one opening to the
    // next (none of the alarm colours, nor the coolant's)
    readonly property list<color> tones: [Colours.blue, Colours.mauve, Colours.green, Colours.sapphire, Colours.lavender, Colours.rosewater]
    function toneOf(cls: string): color {
        const i = FuelMap.toneMemo[cls];
        return tones[(i === undefined ? 0 : i) % tones.length];
    }
    function nameOf(cls: string, title: string): string {
        if (cls === "org.quickshell" && title)
            return title.toUpperCase();
        const entry = DesktopEntries.heuristicLookup(cls);
        return (entry?.name || cls.split(".").pop() || "WINDOW").toUpperCase();
    }
    // a window's title without the program's name on its end
    // ("Qt 6 QML Types — Mozilla Firefox": "Qt 6 QML Types")
    function bareTitle(title: string, name: string): string {
        // (a title is the program's to write, and the search below goes
        // back over a long run of spaces again and again: a title of that
        // length is no page's name, and is shown as it is)
        if (title.length > 300)
            return title;
        const first = name.toLowerCase().split(" ")[0];
        const t = title.replace(/\s+[—–-]\s+[^—–-]+$/, m => first && m.toLowerCase().includes(first) ? "" : m);
        return t || title;
    }
    function two(n: int): string {
        return String(n).padStart(2, "0");
    }

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "criticality-fuelmap"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    // (measures, never drawn)
    Txt {
        id: plateProbe

        visible: false
        text: "00"
        label: true
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }
    FontMetrics {
        id: rowFont

        font.family: Tokens.font.sans
        font.pixelSize: Tokens.font.small
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.background
        opacity: 0.9 * root.zoom * root.fade
    }

    // The work area behind the cards: the wallpaper alone, solid from the
    // first step of the zoom (before it, nothing has moved and the real
    // screen is what it shows) to the last frame, so the cards are laid
    // out on a bare desktop and no window shows round the card it zooms
    // into. Lightly dimmed as it zooms out. Gone with the map, at once;
    // faded only with the map itself (a workspace on another screen).
    Item {
        x: root.res[0]
        y: root.res[1]
        width: root.workW
        height: root.workH
        clip: true
        visible: root.homeSeen || root.zoom > 0.02
        opacity: root.fade

        Rectangle {
            x: -root.res[0]
            y: -root.res[1]
            width: root.width
            height: root.height
            color: Wallpapers.solid && Wallpapers.colour !== "scheme" ? Wallpapers.colour : Colours.background

            Image {
                anchors.fill: parent
                visible: FuelMap.wallpaperSource !== ""
                source: FuelMap.wallpaperSource
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                sourceSize.width: root.screen.width
                sourceSize.height: root.screen.height
                // (held decoded by the wallpaper's own window on this screen:
                // there at once, or the hold missed. The screen's size, not
                // the window's: the window is 100 x 100 until it is laid
                // out, and a picture asked for at that size is decoded anew.)
                Component.onCompleted: if (source != "")
                    Logger.info("fuelmap", (status === Image.Ready ? "the wallpaper there at once" : "the wallpaper decoding"))
            }
        }
        Rectangle {
            anchors.fill: parent
            color: Colours.background
            opacity: 0.35 * root.zoom
        }
    }

    // a click off the cards goes back; the wheel (or two fingers on the
    // touchpad, either way) steps along the line a notch at a time
    MouseArea {
        anchors.fill: parent

        property real owed: 0
        property real owedX: 0

        onPressed: root.pointed = true
        onClicked: root.back(false)
        onWheel: wheel => {
            if (Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y)) {
                if (wheel.phase === Qt.ScrollBegin || wheel.phase === Qt.ScrollEnd) {
                    owedX = 0;
                    return;
                }
                owedX += wheel.phase === Qt.NoScrollPhase ? wheel.angleDelta.x : wheel.angleDelta.x * Scroll.gain(false) / 4;
                const nx = Math.trunc(owedX / 120);
                owedX -= nx * 120;
                if (nx)
                    root.pick(root.picked - nx);
                return;
            }
            const n = Scroll.notches(this, wheel, false);
            if (n)
                root.pick(root.picked - n);
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape)
                root.back(false);
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                root.go(root.picked, false);
            else if (event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_Tab)
                root.pick(root.picked + 1);
            else if (event.key === Qt.Key_Left || event.key === Qt.Key_H || event.key === Qt.Key_Backtab)
                root.pick(root.picked - 1);
            else if (event.key === Qt.Key_Home)
                root.pick(0);
            else if (event.key === Qt.Key_End)
                root.pick(root.count - 1);
            else if ((event.key >= Qt.Key_1 && event.key <= Qt.Key_9) || event.key === Qt.Key_0) {
                // 0 is the tenth, where there is one; past the last card,
                // nothing but the count lit a moment
                const i = event.key === Qt.Key_0 ? 9 : event.key - Qt.Key_1;
                if (i < root.count) {
                    root.go(i, false);
                } else {
                    root.refused = true;
                    Sounds.play("lockout", 0.5);
                    refusal.restart();
                }
            } else {
                return;
            }
            event.accepted = true;
        }
    }

    // the work area: the line is drawn in it, and cut off at its edges
    Item {
        id: well

        x: root.res[0]
        y: root.res[1]
        width: root.workW
        height: root.workH
        clip: true
        opacity: root.fade

        // the line of cards: the one at `drawn` in the middle, and the
        // whole of it drawn up round there until that card is the screen
        Item {
            id: line

            width: well.width
            height: well.height
            transform: [
                Scale {
                    origin.x: well.width / 2
                    origin.y: well.height / 2
                    xScale: root.scaleNow
                    yScale: root.scaleNow
                },
                Translate {
                    y: -root.lift * root.zoom
                }
            ]

            Repeater {
                model: root.count

                Item {
                    id: slot

                    required property int index
                    readonly property int ws: index + 1
                    readonly property var wins: root.windows[ws] ?? []
                    readonly property bool chosen: index === root.aimed
                    readonly property bool current: ws === root.home
                    readonly property bool marked: index === root.hovered && !chosen
                    readonly property HyprlandWorkspace space: Hypr.workspaceById(ws)
                    readonly property bool urgent: Hypr.callsFrom(space)
                    // on another screen: its screen's name on the plate
                    readonly property string elsewhere: space?.monitor && root.monitor && space.monitor !== root.monitor ? space.monitor.name : ""
                    // one of its windows fills the screen: that one alone
                    readonly property var fullOne: {
                        for (const w of wins)
                            if (w.full > 0)
                                return w;
                        return null;
                    }
                    // the window used last there
                    readonly property real latest: {
                        let f = 99;
                        for (const w of wins)
                            f = Math.min(f, w.focus);
                        return f;
                    }
                    // each window a row, the last used first
                    readonly property var rows: wins.slice().sort((a, b) => a.focus - b.focus)

                    // the card picked stands a little larger than the
                    // rest, and the rest a little smaller, out on the line
                    property real grow: chosen ? 1 : 0
                    Behavior on grow {
                        NumberAnimation {
                            duration: 180 * Tokens.anim.speed
                            easing.type: Easing.OutCubic
                        }
                    }
                    readonly property real k: 1 + (0.08 * grow - 0.05 * (1 - grow)) * root.zoom

                    // drawn once it has been on the screen, and kept
                    property bool seen: false
                    onVisibleChanged: if (visible)
                        seen = true

                    // urgent: the plate flashes, as the bar's cell does
                    property bool flash: true
                    Timer {
                        running: slot.urgent && !slot.chosen
                        repeat: true
                        interval: 520
                        onTriggered: slot.flash = !slot.flash
                        onRunningChanged: slot.flash = true
                    }

                    width: root.cardW * k
                    height: root.cardH * k
                    x: well.width / 2 + (index - root.drawn) * root.pitch - width / 2
                    y: well.height / 2 - height / 2
                    z: grow
                    // off the work area, nothing to draw
                    visible: Math.abs(index - root.drawn) * root.pitch * root.scaleNow - width * root.scaleNow / 2 < well.width / 2

                    // the card: the work area in small, the windows at
                    // their places
                    Rectangle {
                        id: face

                        // the card you were on, every window's picture in
                        readonly property bool still: slot.current && Array.from({
                            length: winRows.count
                        }, (_, i) => winRows.itemAt(i)).every(w => !!w?.hasShot)
                        onStillChanged: if (still && !root.homeSeen) {
                            root.homeSeen = true;
                            Logger.info("fuelmap", `the windows' pictures in after ${Date.now() - root.cameAt} ms`);
                        }

                        anchors.fill: parent
                        // out of the screen and back into it. The card you
                        // were on is solid from the first step out (the
                        // wallpaper and its windows' own pictures, a tinted
                        // box for one whose picture isn't in yet), as the
                        // wallpaper behind is. The card it zooms into on the
                        // way out stays solid all the way to the screen,
                        // where the workspace is the same picture: faded as
                        // it came, it showed the real windows through it at
                        // another size, a smear.
                        opacity: still || (slot.current && root.zoom > 0.02) || (root.leaving && slot.index === root.target) ? 1 : Math.min(1, root.zoom * 2)
                        color: slot.wins.length === 0 ? "transparent" : Colours.surface0
                        clip: true

                        // the wallpaper under the windows, laid as the screen
                        // lays it, so a card is its workspace as it looks
                        // (and a see-through window shows the wallpaper, not
                        // the windows behind it). A plain colour for the live
                        // core; decoded once at the screen's size and shared
                        // by every card (services/FuelMap holds it ready).
                        Loader {
                            active: slot.current || slot.wins.length > 0 || (root.leaving && slot.index === root.target)
                            x: -root.res[0] * face.width / root.workW
                            y: -root.res[1] * face.height / root.workH
                            width: face.width * root.width / root.workW
                            height: face.height * root.height / root.workH

                            sourceComponent: Rectangle {
                                color: Wallpapers.solid && Wallpapers.colour !== "scheme" ? Wallpapers.colour : Colours.background

                                Image {
                                    anchors.fill: parent
                                    visible: FuelMap.wallpaperSource !== ""
                                    source: FuelMap.wallpaperSource
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                    sourceSize.width: root.screen.width
                                    sourceSize.height: root.screen.height
                                }
                            }
                        }
                        Repeater {
                            id: winRows

                            model: slot.fullOne ? [slot.fullOne] : slot.wins

                            Item {
                                id: win

                                required property var modelData
                                readonly property color tone: root.toneOf(modelData.cls)
                                readonly property bool last: modelData.focus === slot.latest
                                readonly property var toplevel: root.tops[modelData.addr] ?? null
                                readonly property bool hasShot: shotLoader.item?.hasContent ?? false
                                readonly property bool alarm: Hypr.calls(toplevel)

                                x: modelData.x * face.width
                                y: modelData.y * face.height
                                width: Math.max(2, modelData.w * face.width)
                                height: Math.max(2, modelData.h * face.height)
                                z: modelData.floating ? 10 - Math.min(9, modelData.focus) : 0

                                Rectangle {
                                    anchors.fill: parent
                                    visible: !win.hasShot
                                    color: Qt.tint(Colours.surface0, Colours.alpha(win.tone, 0.12))
                                }

                                // the window itself: live on the card you
                                // were on, and on the card picked once it
                                // holds still; a still on the rest
                                Loader {
                                    id: shotLoader

                                    anchors.fill: parent
                                    active: slot.seen || slot.current
                                    // A window's picture is drawn without
                                    // blending: a see-through one (a terminal)
                                    // put its own see-through pixels in the
                                    // map, a hole to the real screen behind.
                                    // Drawn into a layer of its own first, it
                                    // is laid over the wallpaper as it should be.
                                    layer.enabled: win.hasShot

                                    sourceComponent: ScreencopyView {
                                        captureSource: win.toplevel?.wayland ?? null
                                        live: slot.current || (slot.chosen && root.restful)
                                        paintCursor: false
                                        constraintSize: Qt.size(win.width, win.height)
                                    }
                                }

                                // no picture: its icon and name in the middle
                                Column {
                                    anchors.centerIn: parent
                                    visible: !win.hasShot && win.height > Tokens.s(24)
                                    opacity: root.chrome
                                    spacing: Tokens.s(3)

                                    IconImage {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        visible: win.modelData.icon.length > 0 && win.height > Tokens.s(56)
                                        implicitSize: Math.min(Tokens.s(28), win.height * 0.4)
                                        source: win.modelData.icon
                                        asynchronous: false
                                    }
                                    Txt {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: Math.min(implicitWidth, win.width - Tokens.s(8))
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        text: nameFit.advanceWidth > win.width - Tokens.s(8) ? win.modelData.short : win.modelData.name
                                        label: true
                                        color: win.tone
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                }

                                // a picture: its icon at the corner, its
                                // name on a strip at the foot
                                Rectangle {
                                    x: Tokens.s(3)
                                    y: Tokens.s(3)
                                    width: Tokens.s(20)
                                    height: Tokens.s(20)
                                    visible: win.hasShot && win.modelData.icon.length > 0 && win.height > Tokens.s(40)
                                    opacity: root.chrome
                                    color: Colours.alpha(Colours.crust, 0.85)

                                    IconImage {
                                        anchors.centerIn: parent
                                        implicitSize: Tokens.s(14)
                                        source: win.modelData.icon
                                        asynchronous: false
                                    }
                                }
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: strip.implicitHeight + Tokens.s(4)
                                    visible: win.hasShot && win.height > Tokens.s(16)
                                    opacity: root.chrome
                                    color: Colours.alpha(Colours.crust, 0.85)

                                    Txt {
                                        id: strip

                                        anchors.centerIn: parent
                                        width: parent.width - Tokens.s(8)
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        text: nameFit.advanceWidth > win.width - Tokens.s(8) ? win.modelData.short : win.modelData.name
                                        label: true
                                        color: win.tone
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                }
                                TextMetrics {
                                    id: nameFit

                                    text: win.modelData.name
                                    font.family: Tokens.font.mono
                                    font.pixelSize: Tokens.font.tiny
                                    font.weight: Font.Medium
                                    font.letterSpacing: Tokens.font.tracking
                                    font.capitalization: Font.AllUppercase
                                }

                                // its outline in its colour, the one used
                                // last brighter (an alarm's in the hazard
                                // colour); a floating one stood off the
                                // windows under it
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: -1
                                    visible: win.modelData.floating
                                    opacity: root.tagIn
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Colours.crust
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    opacity: root.tagIn
                                    color: "transparent"
                                    border.width: 1
                                    border.color: win.alarm ? Colours.hazard : Colours.alpha(win.tone, win.last ? 0.9 : 0.45)
                                }
                                // filling the screen
                                Txt {
                                    x: Tokens.s(6)
                                    y: Tokens.s(4)
                                    visible: win.modelData.full > 0
                                    opacity: root.chrome
                                    text: "FULL"
                                    label: true
                                    color: Colours.label
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                        }

                        Txt {
                            anchors.centerIn: parent
                            visible: root.loaded && slot.wins.length === 0
                            opacity: root.chrome
                            text: "NO LOAD"
                            label: true
                            color: Colours.label
                            font.pixelSize: Tokens.font.tiny
                            font.letterSpacing: Tokens.font.trackingWide
                        }
                    }

                    // its edge: hollow when empty, red where you are aiming
                    // (a bar along its top), faintly red under the pointer
                    Rectangle {
                        anchors.fill: parent
                        opacity: root.tagIn
                        color: "transparent"
                        border.width: 1
                        border.color: slot.marked ? Colours.alpha(Colours.accent, 0.35) : slot.wins.length === 0 ? Colours.alpha(Colours.edgeStrong, 0.7) : Colours.edgeStrong
                    }
                    Rectangle {
                        anchors.fill: parent
                        opacity: root.tagIn * slot.grow
                        color: "transparent"
                        border.width: 1
                        border.color: Colours.alpha(Colours.accent, 0.6)
                    }
                    Rectangle {
                        x: 1
                        y: 1
                        width: parent.width - 2
                        height: 2
                        opacity: root.tagIn * slot.grow
                        color: Colours.accent
                    }

                    // a click or a tap anywhere on the card, its plate or
                    // its rows goes there; the pointer moving over one
                    // marks it (a card coming under a still pointer doesn't)
                    MouseArea {
                        x: (parent.width - root.pitch) / 2
                        y: -(root.plateH + Tokens.s(6)) / root.scaleNow
                        width: root.pitch
                        height: parent.height + (root.plateH + Tokens.s(6) + Tokens.s(10) + rows.height) / root.scaleNow
                        enabled: !root.leaving
                        cursorShape: Qt.PointingHandCursor
                        hoverEnabled: true

                        property point last: Qt.point(-1, -1)

                        onPositionChanged: m => {
                            const p = mapToItem(null, m.x, m.y);
                            if (last.x >= 0 && (Math.abs(p.x - last.x) >= 1 || Math.abs(p.y - last.y) >= 1) && root.zoom > 0.98 && !root.leaving)
                                root.hovered = slot.index;
                            last = p;
                        }
                        onExited: {
                            if (root.hovered === slot.index)
                                root.hovered = -1;
                            last = Qt.point(-1, -1);
                        }
                        onPressed: root.pointed = true
                        onClicked: root.go(slot.index, false)
                    }

                    // the plate over its top corner, in the screen's own
                    // pixels whatever the zoom
                    Item {
                        transform: Scale {
                            xScale: 1 / root.scaleNow
                            yScale: 1 / root.scaleNow
                        }

                        Row {
                            y: -height - Tokens.s(6)
                            spacing: Tokens.s(6)
                            opacity: root.tagIn * (slot.wins.length === 0 ? 0.7 : 1)

                            Rectangle {
                                readonly property bool lit: slot.urgent && !slot.chosen && slot.flash

                                width: plateText.implicitWidth + Tokens.s(12)
                                height: root.plateH
                                color: Colours.frame
                                border.width: 1
                                border.color: lit ? Colours.hazard : slot.chosen ? Colours.alpha(Colours.accent, 0.8) : Colours.edgeStrong

                                Row {
                                    id: plateText

                                    anchors.centerIn: parent
                                    spacing: Tokens.s(6)

                                    Txt {
                                        text: root.two(slot.ws)
                                        label: true
                                        color: parent.parent.lit ? Colours.hazard : slot.chosen ? Colours.bright : Colours.text
                                        font.pixelSize: Tokens.font.small
                                        font.weight: Font.Bold
                                        font.letterSpacing: Tokens.font.trackingWide
                                    }
                                    Txt {
                                        visible: (slot.space?.name ?? "") !== "" && slot.space.name !== String(slot.ws)
                                        text: slot.space?.name ?? ""
                                        label: true
                                        color: Colours.label
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                    Txt {
                                        visible: slot.elsewhere !== ""
                                        text: slot.elsewhere
                                        label: true
                                        color: Colours.overlay1
                                        font.pixelSize: Tokens.font.tiny
                                    }
                                }
                            }
                            // where you were: never changes with the pick
                            Rectangle {
                                visible: slot.current
                                anchors.verticalCenter: parent.verticalCenter
                                width: online.implicitWidth + Tokens.s(12)
                                height: online.implicitHeight + Tokens.s(4)
                                color: Colours.alpha(Colours.coolant, 0.14)
                                border.width: 1
                                border.color: Colours.coolant

                                Txt {
                                    id: online

                                    anchors.centerIn: parent
                                    text: "ON LINE"
                                    label: true
                                    color: Colours.coolant
                                    font.pixelSize: Tokens.font.tiny
                                }
                            }
                        }
                    }

                    // what is there, under the card: each window a row, the
                    // last used first, the program's name on its first
                    Item {
                        y: parent.height
                        transform: Scale {
                            xScale: 1 / root.scaleNow
                            yScale: 1 / root.scaleNow
                        }

                        Column {
                            id: rows

                            readonly property int cap: 4

                            y: Tokens.s(10)
                            width: slot.width * root.scaleNow
                            opacity: root.chrome
                            spacing: 0

                            Repeater {
                                model: slot.rows.slice(0, rows.cap)

                                Item {
                                    id: row

                                    required property var modelData
                                    required property int index
                                    readonly property color tone: root.toneOf(modelData.cls)
                                    // the program's first row here names it
                                    readonly property bool first: slot.rows.findIndex(w => w.cls === modelData.cls) === index
                                    readonly property bool alarm: Hypr.calls(root.tops[modelData.addr])

                                    width: rows.width
                                    height: root.rowH

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Tokens.s(3)
                                        height: root.rowH - Tokens.s(6)
                                        color: row.tone
                                        opacity: row.first ? 1 : 0.5
                                    }
                                    Rectangle {
                                        visible: row.alarm
                                        x: Tokens.s(7)
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Tokens.s(5)
                                        height: Tokens.s(5)
                                        radius: width / 2
                                        color: Colours.hazard
                                    }
                                    Txt {
                                        id: progName

                                        x: Tokens.s(row.alarm ? 16 : 10)
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: row.first
                                        width: Math.min(implicitWidth, row.width * 0.5)
                                        elide: Text.ElideRight
                                        text: row.modelData.name
                                        color: row.tone
                                        font.pixelSize: Tokens.font.small
                                        font.weight: Font.Bold
                                        font.letterSpacing: Tokens.font.tracking
                                    }
                                    Text {
                                        readonly property real from: row.first ? progName.x + progName.width + Tokens.s(8) : Tokens.s(row.alarm ? 28 : 22)

                                        x: from
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(0, row.width - from)
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                        text: root.bareTitle(row.modelData.title, row.modelData.name)
                                        visible: text.toUpperCase() !== row.modelData.name || !row.first
                                        color: slot.chosen ? Colours.text : Colours.label
                                        font.family: Tokens.font.sans
                                        font.pixelSize: Tokens.font.small
                                    }
                                }
                            }
                            Txt {
                                visible: slot.rows.length > rows.cap
                                height: root.rowH
                                text: "+ " + (slot.rows.length - rows.cap) + " MORE"
                                label: true
                                color: Colours.engraving
                                font.pixelSize: Tokens.font.tiny
                            }
                        }
                    }
                }
            }
        }

        // a finger on the touchscreen drags the line along, and a stroke
        // down puts it away (taps go through to the cards)
        Item {
            anchors.fill: parent
            enabled: !root.leaving

            DragHandler {
                id: touchDrag

                property real from: 0

                target: null
                acceptedDevices: PointerDevice.TouchScreen
                yAxis.enabled: false
                onActiveChanged: {
                    if (active) {
                        root.pointed = true;
                        from = root.at;
                        root.dragging = true;
                        root.steering = true;
                    } else if (root.dragging) {
                        const step = root.pitch * root.scaleNow;
                        root.dragging = false;
                        root.steering = false;
                        root.pick(Math.round(root.at - centroid.velocity.x * 0.15 / step));
                        root.aimView();
                    }
                }
                onTranslationChanged: {
                    if (!active)
                        return;
                    const hi = root.count - 1;
                    const t = from - translation.x / (root.pitch * root.scaleNow);
                    const over = t > hi ? t - hi : t < 0 ? t : 0;
                    root.at = over ? (over > 0 ? hi : 0) + 0.25 * over / (1 + Math.abs(over)) : t;
                }
            }
            TouchSwipe {
                anchors.fill: parent
                direction: "down"
                distance: Tokens.s(80)
                onSwiped: root.back(false)
            }
        }

        // the line fades out at either side of the work area, where a
        // small cell stands for each workspace beyond it
        Repeater {
            model: ["left", "right"]

            Item {
                id: side

                required property string modelData
                readonly property bool onLeft: modelData === "left"
                // the cards gone off this side
                readonly property var gone: {
                    const reach = (well.width / 2 - Tokens.s(60)) / (root.pitch * root.scaleNow);
                    const out = [];
                    for (let i = 0; i < root.count; i++)
                        if (onLeft ? i < root.drawn - reach : i > root.drawn + reach)
                            out.push(i);
                    return out;
                }

                x: onLeft ? 0 : well.width - width
                width: Tokens.s(120)
                height: well.height
                opacity: root.zoom

                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop {
                            position: 0
                            color: Colours.alpha(Colours.background, side.onLeft ? 1 : 0)
                        }
                        GradientStop {
                            position: side.onLeft ? 0.35 : 0.65
                            color: Colours.alpha(Colours.background, 0.9)
                        }
                        GradientStop {
                            position: 1
                            color: Colours.alpha(Colours.background, side.onLeft ? 0 : 1)
                        }
                    }
                }

                // the cells on a small plate of their own, over whatever
                // card lies under the fade
                Rectangle {
                    anchors.fill: cells
                    anchors.margins: -Tokens.s(6)
                    visible: cells.visible
                    opacity: root.chrome
                    color: Colours.frame
                    border.width: 1
                    border.color: Colours.edgeStrong
                }
                Column {
                    id: cells

                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: -root.lift * root.zoom
                    x: side.onLeft ? Tokens.s(16) : parent.width - width - Tokens.s(16)
                    spacing: Tokens.s(4)
                    opacity: root.chrome
                    visible: side.gone.length > 0

                    Txt {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: side.onLeft ? "◂ " + root.two(side.gone.length) : root.two(side.gone.length) + " ▸"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Repeater {
                        model: side.gone

                        Rectangle {
                            id: cell

                            required property int modelData
                            readonly property HyprlandWorkspace space: Hypr.workspaceById(modelData + 1)
                            readonly property bool urgent: Hypr.callsFrom(space)
                            readonly property bool occupied: (root.windows[modelData + 1] ?? []).length > 0

                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Tokens.s(8)
                            height: Tokens.s(8)
                            color: urgent ? Colours.hazard : occupied ? Colours.alpha(Colours.coolant, 0.6) : "transparent"
                            border.width: urgent || occupied ? 0 : 1
                            border.color: Colours.surface2

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -Tokens.s(3)
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.pick(cell.modelData)
                            }
                        }
                    }
                }
            }
        }
    }

    // FUEL MAP ............................ 03 / 07
    Item {
        id: header

        readonly property real span: root.cardW * 1.08 + root.pitch

        x: root.midX - span / 2
        y: root.midY - (root.cardH * 1.08 / 2) * root.scaleNow - Tokens.s(6) - root.plateH - Tokens.s(14) - height
        width: span
        height: title.implicitHeight + Tokens.s(6)
        opacity: root.chrome * root.fade

        Rectangle {
            anchors.verticalCenter: title.verticalCenter
            width: 3
            height: title.implicitHeight
            color: Colours.accent
        }
        Row {
            id: title

            x: Tokens.s(12)
            spacing: Tokens.s(10)

            Txt {
                visible: root.fingered && root.steering && root.aimed !== root.start
                anchors.baseline: name.baseline
                text: "FROM " + root.two(root.start + 1) + "  ·"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                id: name

                text: "FUEL MAP"
                label: true
                color: Colours.text
                font.pixelSize: Tokens.font.body
                font.letterSpacing: Tokens.font.trackingWide
            }
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: title.verticalCenter
            spacing: 0

            Txt {
                id: aimCount

                text: root.two(root.aimed + 1)
                label: true
                color: root.refused ? Colours.accent : Colours.text
                font.pixelSize: Tokens.font.body
                font.letterSpacing: Tokens.font.tracking
            }
            Txt {
                anchors.baseline: aimCount.baseline
                text: " / " + root.two(root.count)
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.edge
        }
    }

    // what letting go does, or the keys
    Row {
        id: footer

        readonly property bool fingers: root.fingered && root.steering

        anchors.horizontalCenter: header.horizontalCenter
        y: root.midY + (root.cardH * 1.08 / 2) * root.scaleNow + root.listH + Tokens.s(20)
        spacing: Tokens.s(6)
        opacity: root.chrome * root.fade * (fingers || !root.pointed ? 1 : 0)

        Txt {
            visible: footer.fingers
            text: root.aimed === root.start ? "RELEASE  ·  STAY ON" : "RELEASE  ·  GO TO"
            label: true
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            visible: footer.fingers
            text: root.two(root.aimed + 1)
            label: true
            color: root.aimed === root.start ? Colours.coolant : Colours.accent
            font.pixelSize: Tokens.font.tiny
            font.weight: Font.Bold
        }
        Txt {
            visible: footer.fingers && root.aimed !== root.start && !FuelMap.locked
            text: "    LOWER  ·  CANCEL"
            label: true
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            visible: !footer.fingers
            text: "←→ PICK    1–9 GO    ↵ GO    ESC STAY"
            label: true
            font.pixelSize: Tokens.font.tiny
        }
    }
}
