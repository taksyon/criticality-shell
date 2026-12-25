// modules/widgets/DecayTank.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Criticality
import qs.config
import qs.services
import qs.components

// DECAY TANK, a desk widget: the timer, as an hourglass in straight
// lines. Two tanks of glass joined by a neck, between two flanges of
// plate, and in them the shell's one timer (services/Chrono.qml), which
// the timer plate shows too.
//
// The upper tank holds the time left, in figures and as a level that
// falls; the lower one the time gone, as a level that rises, over three
// keys: a minute less (while it stands), start or pause, a minute more.
// The top flange says what the timer is set to; the bottom one carries
// the plate's preset keys (timer.presets, the first four: one sets the
// timer and starts it).
//
// One piece while the timer runs; two while it stands (set, paused or
// gone off), parted by a slot of desktop across the neck: the valve. The
// outline follows `running` alone, and what is drawn changes with it in
// the same frame, with no easing.
//
// The figures are white while it is set, teal while it runs, amber while
// it is paused and red once it has gone off: then the lower tank flashes
// red and the whole edge is red, until the bell is stopped.
//
// The checks of every widget's frame (tools/rig/checks/check_widgets.py)
// use this one as their example: they set `running` through the probe,
// and hold, tap and drag the widget by its two flanges (the first and the
// last 30 px of the design, down). So the top flange carries words only,
// and the bottom one keeps its middle bare, between two pairs of keys.
WidgetWindow {
    id: widget

    key: "tank"
    designWidth: 220
    designHeight: 380
    tone: Colours.displayBlue
    alarm: shown.phase === "ringing"
    pieces: running ? [
        {
            material: "glass",
            points: [[8, 0], [212, 0], [220, 8], [220, 30], [206, 30], [128, 172], [128, 208], [206, 350], [220, 350], [220, 372], [212, 380], [8, 380], [0, 372], [0, 350], [14, 350], [92, 208], [92, 172], [14, 30], [0, 30], [0, 8]]
        }
    ] : [
        {
            material: "glass",
            points: [[8, 0], [212, 0], [220, 8], [220, 30], [206, 30], [128, 172], [128, 184], [92, 184], [92, 172], [14, 30], [0, 30], [0, 8]]
        },
        {
            material: "glass",
            points: [[92, 196], [128, 196], [128, 208], [206, 350], [220, 350], [220, 372], [212, 380], [8, 380], [0, 372], [0, 350], [14, 350], [92, 208]]
        }
    ]

    // ---- the readings ----
    // The timer as services/Chrono.qml has it, each a property of its own
    // that follows the service. (Not readonly: the rig gives them figures
    // of its own.)
    // what is left, and what it was set to, in ms
    property real remaining: Chrono.remaining
    property real setMs: Chrono.setMs
    // the moment it goes off (epoch ms; 0 while it stands)
    property real endsAt: Chrono.endsAt
    // It runs: the valve is open. The outline follows this one alone (the
    // checks of the frame turn it themselves).
    property bool running: Chrono.running
    property bool paused: Chrono.paused
    // it has gone off and nobody has stopped it yet
    property bool ringing: Chrono.ringing
    // why every change is refused ("" when none is): chrono.json can't be
    // read
    property string refusal: Chrono.refusal
    // (until Chrono has read its file, what it says is not the timer)
    property bool loaded: Chrono.loaded
    // timer.enabled: without it the shell has no timer, and the tank is
    // dark
    property bool enabled: Config.timer.enabled
    // the timer plate's preset keys, in minutes
    property var presets: Config.timer.presets
    // the shell's clock counts to 24 (for the time of day the timer ends)
    property bool twentyFour: Time.twentyFour
    // every lamp lit: the annunciator's TEST key
    property bool lampTest: Alarms.lampTest

    // The timer in whole seconds, the one it is in counted whole as
    // Chrono.format counts it: the tank steps once a second, though
    // Chrono's clock ticks five times in one.
    readonly property bool known: loaded && remaining >= 0 && setMs > 0 && isFinite(remaining) && isFinite(setMs)
    // (real, not int: a reading too large wraps an int round to a
    // negative; and held under 1000 h, as many figures as the cone holds)
    readonly property real secondsLeft: known ? Math.min(Math.ceil(remaining / 1000), 3599999) : 0
    readonly property real secondsSet: known ? Math.min(Math.max(1, Math.ceil(setMs / 1000)), 3599999) : 0
    // "off" (the shell has no timer), "none" (no reading of it), "set",
    // "running", "paused" or "ringing"
    readonly property string phase: !enabled ? "off" : !known ? "none" : ringing ? "ringing" : running ? "running" : paused ? "paused" : "set"
    // the presets its keys can name: the plate's four, those that are
    // whole minutes, and short enough to be written on a chip (under
    // 1000, or whole hours)
    readonly property var chips: Array.from(presets ?? []).slice(0, 4).map(n => Math.round(Number(n))).filter(n => n > 0 && (n < 1000 || n % 60 === 0 && n / 60 < 1000))

    // ---- what is shown ----
    // The readings as last taken, and all that is drawn is drawn from
    // them. Unseen, none is taken, so nothing is drawn anew: the reading
    // of the moment the tank is seen again is.
    property var shown: ({
            phase: "none",
            left: 0,
            span: 0,
            ends: "",
            test: false,
            refusal: "",
            chips: []
        })
    readonly property var readings: [phase, secondsLeft, secondsSet, endsAt, twentyFour, lampTest, refusal, chips]

    // `fresh`: the reading changed before the eyes (it is not the first
    // one, nor the one of the moment the tank is seen again)
    function take(fresh: bool): void {
        const before = shown.phase;
        shown = {
            phase: phase,
            left: secondsLeft,
            span: secondsSet,
            ends: phase === "running" && endsAt > 0 ? clock(endsAt) : "",
            test: lampTest,
            refusal: refusal,
            chips: chips
        };
        // the valve opening: the figures tear, once
        if (fresh && phase === "running" && before !== "running")
            tear.restart();
    }
    onReadingsChanged: if (live)
        take(true)
    onLiveChanged: {
        // (a tear cut short has no frames left to tick unseen)
        if (live)
            take(false);
        else
            tear.clear();
    }
    // (once as it is made, so that it comes on with the timer on it, also
    // where it is not seen in its first moment: put out over a fullscreen
    // window)
    Component.onCompleted: {
        take(false);
        watch(watchful);
    }
    Component.onDestruction: watch(false)

    // Chrono's clock ticks only for those who look (Chrono.watchers): the
    // tank counts itself in while it is seen and the timer runs, and out
    // again unseen, standing, dark, or gone. This is the one place that
    // counts.
    readonly property bool watchful: live && running && enabled
    property bool watching: false
    function watch(wanted: bool): void {
        if (wanted === watching)
            return;
        watching = wanted;
        Chrono.watchers += wanted ? 1 : -1;
    }
    onWatchfulChanged: watch(watchful)

    // Gone off, the lower tank flashes: lit and dim by turns, stepped on
    // the shell's ambient tick (the annunciator's own phases tick only
    // while one of its windows is unacknowledged, which a timer is not).
    // Where that tick is stopped it stands lit.
    readonly property bool flashing: live && shown.phase === "ringing" && Pulse.running && Tokens.anim.speed > 0
    // (the tick is kept going while it flashes)
    pulsing: flashing
    property bool flash: true
    property real flashed: 0
    readonly property bool glare: flash || !flashing
    onFlashingChanged: {
        flash = true;
        flashed = Pulse.time;
    }
    Connections {
        target: Pulse
        enabled: widget.flashing

        function onTimeChanged(): void {
            if (Pulse.time - widget.flashed < 0.5)
                return;
            widget.flashed = Pulse.time;
            widget.flash = !widget.flash;
        }
    }

    // ---- what it says ----
    // The figures: minutes and seconds up to 99:59, and from there hours
    // and minutes round an h (1h40), which nobody takes for 1:40 on a
    // glass that counts seconds.
    readonly property string figures: {
        const s = shown;
        if (s.phase === "off")
            return "    ";
        if (s.test)
            return "88:88";
        if (s.phase === "none")
            return "--:--";
        if (s.left >= 6000)
            return Math.floor(s.left / 3600) + "h" + Time.pad(Math.floor(s.left % 3600 / 60));
        return Time.pad(Math.floor(s.left / 60)) + ":" + Time.pad(s.left % 60);
    }
    readonly property color ink: {
        switch (shown.phase) {
        case "set":
            return Colours.displayText;
        case "running":
            return Colours.displayCoolant;
        case "paused":
            return Colours.displayHazard;
        case "ringing":
            return Colours.displayAccent;
        }
        return Colours.displayLabel;
    }
    // what the timer is set to, as the plate writes it
    readonly property string setting: shown.span > 0 ? Chrono.format(shown.span * 1000, false) : "--:--"
    // the line under the figures: how the timer stands
    readonly property string caption: {
        const s = shown;
        switch (s.phase) {
        case "off":
            return "TIMER OFF";
        case "none":
            return "NO DATA";
        case "ringing":
            return "TIME UP";
        case "paused":
            return "PAUSED";
        case "running":
            return s.ends !== "" ? "ENDS " + s.ends : "RUNNING";
        }
        return s.left > 0 ? "READY" : "DONE";
    }
    // a moment (epoch ms) as the shell's clock says a time of day
    function clock(at: real): string {
        const t = new Date(at);
        const h = t.getHours();
        return (twentyFour ? Time.pad(h) : String(h % 12 || 12)) + ":" + Time.pad(t.getMinutes()) + (twentyFour ? "" : h < 12 ? " AM" : " PM");
    }

    // ---- the hand ----
    // there is a timer to work (not dark, and with a reading)
    readonly property bool usable: shown.phase !== "off" && shown.phase !== "none"
    // the key the pointer is on, by its objectName ("": none). A key
    // takes the hover itself, so the frame's `pointed` knows nothing of it.
    property string over: ""
    function point(name: string, on: bool): void {
        if (on)
            over = name;
        else if (over === name)
            over = "";
    }
    // What a point of the design is on: "figures" (a click opens the
    // timer plate), "upper" (the rest of the upper tank: the wheel sets
    // the timer there, a right click resets it), or "" for the rest.
    function zoneAt(piece: int, x: real, y: real): string {
        if (piece !== 0 || y < 30 || y > 184)
            return "";
        return Math.abs(x - 110) <= 60 && y >= 36 && y <= 80 ? "figures" : "upper";
    }
    readonly property string zone: pointed ? zoneAt(pointedPiece, pointer.x, pointer.y) : ""
    // What the hand would do where the pointer is, said on the line under
    // the figures ("": nothing).
    readonly property string hint: {
        const s = shown;
        if (s.phase === "off")
            return "";
        switch (over) {
        case "minus":
            return "1 MIN LESS";
        case "plus":
            return s.phase === "ringing" ? "SNOOZE 1 MIN" : "1 MIN MORE";
        case "toggle":
            return s.phase === "running" ? "PAUSE" : s.phase === "paused" ? "RESUME" : s.phase === "ringing" ? "STOP BELL" : "START";
        }
        if (over.startsWith("preset-")) {
            const n = s.chips[Number(over.slice(7))] ?? 0;
            return n > 0 ? "RUN " + n + " MIN" : "";
        }
        if (zone === "figures")
            return "OPEN TIMER";
        if (zone === "upper" && usable)
            return s.phase === "running" || s.phase === "ringing" ? "RIGHT: RESET" : "WHEEL ±1 MIN";
        return "";
    }

    // A minute more or less (`minutes` of them): of what is left while
    // the timer runs or is paused, of what it is set to while it stands
    // at that; on one that has gone off, more is a snooze. Never to
    // nothing, and the setting never to under a minute. Says whether
    // there was anything to ask of the timer.
    function nudge(minutes: int): bool {
        const ms = minutes * 60000;
        if (!usable || ms === 0)
            return false;
        if (Chrono.running || Chrono.ringing) {
            if (ms < 0)
                return false;
            Chrono.add(ms);
        } else if (Chrono.paused) {
            if (Chrono.remaining + ms <= 0)
                return false;
            Chrono.add(ms);
        } else {
            if (ms < 0 && Chrono.setMs + ms < 60000)
                return false;
            Chrono.set(Chrono.setMs + ms);
        }
        return true;
    }
    // a preset key: the timer set to it and started, as the plate's does
    function preset(minutes: int): void {
        if (!usable || minutes <= 0)
            return;
        Chrono.set(minutes * 60000);
        Chrono.start();
    }

    onTapped: (at, piece) => {
        if (shown.phase === "off")
            return;
        // (a click anywhere on it stops the bell)
        Chrono.quiet();
        if (zoneAt(piece, at.x, at.y) === "figures")
            ShellState.chronoRequested(false, "timer");
    }
    // (the frame's own hand takes the left and the middle button only)
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: (eventPoint, button) => {
            const p = eventPoint.position;
            if (widget.usable && widget.zoneAt(widget.pieceAt(p.x, p.y), p.x / widget.unit, p.y / widget.unitY) !== "")
                Chrono.reset();
        }
    }
    WheelHandler {
        id: wheel

        // (what Scroll.notches has left over between two events)
        property real owed: 0

        enabled: widget.live
        // any device: a touchpad's scroll too, and the rig's wheel
        acceptedDevices: PointerDevice.AllDevices
        onWheel: event => {
            const n = Scroll.notches(wheel, event, true);
            // (a timer that runs is not set under the hand)
            if (n === 0 || Chrono.running || widget.zoneAt(widget.pieceAt(event.x, event.y), event.x / widget.unit, event.y / widget.unitY) === "")
                return;
            // (a notch that turns nothing makes no sound)
            if (widget.nudge(n))
                Sounds.play("tick");
        }
    }

    // ---- the geometry ----
    // The design down its middle (x 110): the flanges are its first and
    // last 30 px, the neck is 36 px wide round y 190, and the tanks' walls
    // run from the neck's ends out to the flanges, 78 across in 142 down.
    // What the upper tank holds stands between `brim` (full) and `bed`,
    // what the lower one holds between `crest` (full) and `sill`, its
    // floor over the keys.
    readonly property real brim: 102
    readonly property real bed: 178
    readonly property real crest: 204
    readonly property real sill: 280
    // the edge's colour, as the body draws it, and that of what is etched
    // in the glass
    readonly property color line: alarm ? Colours.displayAccent : tone
    readonly property color etch: Colours.alpha(line, 0.42)
    // a point of the design in window px
    function dp(x: real, y: real): point {
        return Qt.point(x * unit, y * unitY);
    }
    // A flange's plate in window px, clockwise from its top left: `d` in
    // from the widget's edge, but not from its seam with the tank (y 30,
    // or 350 for the lower one).
    function flange(lower: bool, d: real): var {
        const seam = 30 + d / unitY;
        return Geom.inset([[8, 0], [212, 0], [220, 8], [220, seam], [0, seam], [0, 8]].map(p => dp(p[0], lower ? 380 - p[1] : p[1])), d);
    }
    // a diamond round the middle of the neck
    function diamond(r: real): var {
        return [dp(110, 190 - r), dp(110 + r, 190), dp(110, 190 + r), dp(110 - r, 190)];
    }
    // the share of the set time that is left, 0 to 1, and the two
    // surfaces it puts the charge at (design px, on whole px of the
    // window: a line between two is drawn soft)
    readonly property real share: usable && shown.span > 0 ? Math.max(0, Math.min(1, shown.left / shown.span)) : 0
    readonly property real upperLevel: Math.round((bed - (bed - brim) * share) * unitY) / unitY
    readonly property real lowerLevel: Math.round((sill - (sill - crest) * (1 - share)) * unitY) / unitY
    // the valve is open and is drawn so: the neck is glass
    readonly property bool flowing: running && shown.phase === "running"

    // ---- the glass ----
    // A wash over the dark of the two tanks in the edge's colour, strongest
    // at the flanges and gone at the neck: the glass has depth, and what
    // it holds stays the one bright thing in it.
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: 30 * widget.unitY
                x2: 0
                y2: 350 * widget.unitY

                GradientStop {
                    position: 0
                    color: Colours.alpha(widget.line, 0.13)
                }
                GradientStop {
                    position: 0.4
                    color: Colours.alpha(widget.line, 0)
                }
                GradientStop {
                    position: 0.6
                    color: Colours.alpha(widget.line, 0)
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(widget.line, 0.13)
                }
            }

            PathSvg {
                path: widget.pieces.map(p => Geom.closed(p.points.map(q => widget.dp(q[0], q[1])))).join(" ")
            }
        }
    }

    // ---- the flanges ----
    // Plate, drawn here over the glass (the body is one piece of glass
    // while the timer runs): set in from the outline by its hairline, which
    // so stays the body's own, and with a line where it ends over the tank.
    Repeater {
        model: 2

        Item {
            id: plate

            required property int index
            readonly property bool lower: index === 1

            anchors.fill: parent

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeWidth: -1
                    fillGradient: LinearGradient {
                        x1: 0
                        y1: (plate.lower ? 380 : 0) * widget.unitY
                        x2: 0
                        y2: (plate.lower ? 350 : 30) * widget.unitY

                        GradientStop {
                            position: 0
                            color: Colours.surface0
                        }
                        GradientStop {
                            position: 1
                            color: Colours.base
                        }
                    }

                    PathSvg {
                        path: Geom.closed(widget.flange(plate.lower, 1 / widget.dpr))
                    }
                }
            }
            Rectangle {
                x: Math.round(widget.px(14))
                y: plate.lower ? Math.round(350 * widget.unitY) : Math.round(30 * widget.unitY) - height
                width: Math.round(widget.px(206)) - x
                height: Tokens.s(1)
                color: Colours.alpha(widget.line, 0.5)
            }
        }
    }
    WidgetLegend {
        objectName: "legend"
        x: Math.round(widget.px(14))
        y: Math.round((30 * widget.unitY - height) / 2)
        text: widget.legend
        tone: widget.tone
    }
    Row {
        visible: widget.shown.phase !== "off"
        x: Math.round(widget.px(206) - width)
        y: Math.round((30 * widget.unitY - height) / 2)
        spacing: Tokens.s(4)

        Txt {
            anchors.verticalCenter: parent.verticalCenter
            text: "SET"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            objectName: "set"
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, widget.px(52))
            horizontalAlignment: Text.AlignRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Math.round(Tokens.font.tiny * 0.7)
            text: widget.setting
            // (brighter where the wheel would set it)
            color: widget.zone !== "" && widget.usable && !widget.flowing ? Colours.bright : Colours.label
            font.pixelSize: Tokens.font.tiny
        }
    }

    // ---- the tanks ----
    // Each tank's vessel and what it holds (TankGlass.qml): teal, and the
    // lower tank's red once the timer has gone off, when it flashes.
    TankGlass {
        objectName: "upper"
        anchors.fill: parent
        unit: widget.unit
        unitY: widget.unitY
        head: widget.brim - 4
        full: widget.brim
        foot: widget.bed
        level: widget.upperLevel
        charged: widget.usable
        etch: widget.etch
    }
    TankGlass {
        objectName: "lower"
        anchors.fill: parent
        unit: widget.unit
        unitY: widget.unitY
        lower: true
        head: widget.crest
        full: widget.crest
        foot: widget.sill
        level: widget.lowerLevel
        charged: widget.usable
        etch: widget.etch
        tint: widget.shown.phase === "ringing" ? Colours.displayAccent : Colours.displayCoolant
        strength: widget.shown.phase !== "ringing" ? 1 : widget.glare ? 2.2 : 0.6
    }

    // ---- the neck ----
    // The valve open: what runs through the neck and falls to the lower
    // tank's surface, in dashes that step down a third of their pitch
    // each second, and the drip lamp, a diamond that is lit every other
    // second. Only while the neck is glass: standing, the slot there is
    // desktop, and nothing may be drawn on it.
    Item {
        id: stream

        readonly property real pitch: Tokens.s(9)
        // how far down its pitch the dashes stand this second
        readonly property real step: (2 - widget.shown.left % 3) * pitch / 3

        objectName: "stream"
        visible: widget.flowing
        x: Math.round(widget.px(110)) - Tokens.s(1)
        y: Math.round(widget.bed * widget.unitY)
        width: Tokens.s(2)
        height: Math.max(0, Math.round(widget.lowerLevel * widget.unitY) - y)
        clip: true

        Repeater {
            model: Math.ceil(stream.height / stream.pitch) + 1

            Rectangle {
                required property int index

                y: (index - 1) * stream.pitch + stream.step
                width: stream.width
                height: Tokens.s(5)
                color: Colours.alpha(Colours.displayCoolant, 0.8)
            }
        }
    }
    Shape {
        id: drip

        readonly property bool lit: widget.shown.test || widget.shown.left % 2 === 0

        objectName: "drip"
        visible: widget.flowing
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // (its glow)
        ShapePath {
            strokeWidth: -1
            fillColor: Colours.alpha(Colours.displayCoolant, drip.lit ? 0.16 : 0)

            PathSvg {
                path: Geom.closed(widget.diamond(9))
            }
        }
        ShapePath {
            fillColor: drip.lit ? Colours.displayCoolant : Colours.display
            strokeColor: drip.lit ? Colours.displayCoolant : Colours.displayEdge
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathSvg {
                path: Geom.closed(widget.diamond(4.5))
            }
        }
    }

    // ---- the time left ----
    SevenSegment {
        id: digits

        // The figures' cells across: a colon is a third of a digit, and a
        // fifth of one stands between two.
        readonly property real cells: {
            let n = 0.2 * (text.length - 1);
            for (const c of text)
                n += c === ":" ? 0.36 : 1;
            return n;
        }

        objectName: "figures"
        // (whole px: a painted item on half a px is drawn soft. Lower
        // where the figures would be wider than the tank has room for:
        // hours.)
        x: Math.round(widget.px(110) - width / 2)
        y: Math.round(58 * widget.unitY - height / 2)
        width: Math.ceil(implicitWidth)
        height: Math.round(Math.min(widget.px(44), (widget.px(118) - glow) / (cells * digitAspect) + glow))
        text: widget.figures
        color: widget.ink
        glow: Tokens.sf(7)
    }
    Tear {
        id: tear

        objectName: "tear"
        target: digits
        tone: Colours.displayCoolant
        crossTone: Colours.displayBlue
    }
    // how the timer stands, or what the hand would do where the pointer is
    Txt {
        objectName: "readout"
        // (a label's tracking follows its last letter too: half of it back)
        x: Math.round(widget.px(110) - (width - font.letterSpacing) / 2)
        y: Math.round(88 * widget.unitY - height / 2)
        width: Math.round(widget.px(114))
        horizontalAlignment: Text.AlignHCenter
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Math.round(Tokens.font.tiny * 0.7)
        text: widget.hint !== "" ? widget.hint : widget.caption
        label: true
        color: widget.hint !== "" ? Colours.displayText : widget.shown.phase === "ringing" ? Colours.displayAccent : widget.shown.phase === "paused" ? Colours.displayHazard : Colours.displayLabel
        font.pixelSize: Tokens.font.tiny
    }

    // ---- the keys ----
    // In the lower tank, under its floor: a minute less, start or pause
    // (and the bell stopped), a minute more.
    Key {
        objectName: "minus"
        x: Math.round(widget.px(53))
        y: Math.round(298 * widget.unitY)
        width: Math.round(widget.px(30))
        height: Math.round(widget.px(34))
        icon: "remove"
        iconSize: 18
        cut: Tokens.s(5)
        // (not from a timer that runs, and never to under a minute)
        enabled: widget.shown.phase === "set" ? widget.shown.span >= 120 : widget.shown.phase === "paused" && widget.shown.left > 60
        onClicked: widget.nudge(-1)
        onHoveredChanged: widget.point(objectName, hovered)
    }
    Key {
        objectName: "toggle"
        x: Math.round(widget.px(89))
        y: Math.round(298 * widget.unitY)
        width: Math.round(widget.px(42))
        height: Math.round(widget.px(34))
        icon: widget.shown.phase === "running" ? "pause" : widget.shown.phase === "ringing" ? "notifications_off" : "play_arrow"
        iconSize: 22
        cut: Tokens.s(5)
        lamp: widget.shown.phase === "ringing" ? Colours.accent : Colours.coolant
        lit: widget.usable && (widget.shown.test || widget.shown.phase === "running" || widget.shown.phase === "ringing")
        enabled: widget.usable
        onClicked: Chrono.toggle()
        onHoveredChanged: widget.point(objectName, hovered)
    }
    Key {
        objectName: "plus"
        x: Math.round(widget.px(137))
        y: Math.round(298 * widget.unitY)
        width: Math.round(widget.px(30))
        height: Math.round(widget.px(34))
        icon: "add"
        iconSize: 18
        cut: Tokens.s(5)
        enabled: widget.usable
        onClicked: widget.nudge(1)
        onHoveredChanged: widget.point(objectName, hovered)
    }
    // The presets, on the bottom flange: two to the left and two to the
    // right, and the middle of the flange bare to hold the widget by. One
    // is lit while the timer runs from it.
    Repeater {
        model: 4

        Key {
            required property int index
            readonly property int minutes: widget.shown.chips[index] ?? 0

            objectName: "preset-" + index
            visible: minutes > 0 && widget.shown.refusal === ""
            x: Math.round(widget.px([14, 55, 130, 171][index]))
            y: Math.round(355 * widget.unitY)
            width: Math.round(widget.px(35))
            height: Math.round(widget.px(21))
            text: minutes >= 60 && minutes % 60 === 0 ? minutes / 60 + "H" : String(minutes)
            fontSize: Tokens.font.tiny
            cut: Tokens.s(4)
            lamp: Colours.coolant
            lit: widget.usable && (widget.shown.test || (widget.shown.phase === "running" && widget.shown.span === minutes * 60))
            enabled: widget.usable
            onClicked: widget.preset(minutes)
            onHoveredChanged: widget.point(objectName, hovered)
        }
    }
    // (in the presets' place: none of them would do anything)
    Txt {
        objectName: "refusal"
        visible: text !== ""
        x: Math.round(widget.px(14))
        y: Math.round(352 * widget.unitY)
        width: Math.round(widget.px(192))
        height: Math.round(widget.px(26))
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        fontSizeMode: Text.Fit
        minimumPixelSize: Math.round(Tokens.font.tiny * 0.7)
        text: widget.shown.phase === "off" ? "" : widget.shown.refusal
        color: Colours.hazard
        font.pixelSize: Tokens.font.tiny
    }
}
