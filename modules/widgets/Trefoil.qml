// modules/widgets/Trefoil.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// TREFOIL, a desk widget: three blades of plant readings round a hub. The
// radiation sign as an instrument: each blade is a gauge glass that fills
// from its throat outwards with one of the plant's primary readings, and
// the hub between them is a lamp in the regime's colour with k-eff on it.
//
//   upper left   THERMAL POWER   the processor's load (Plant.power)
//   upper right  PRIMARY PRESS   the memory in use (Plant.pressure)
//   lower        CORE OUTLET     the processor's temperature, of plant.tempMax
//
// A blade is lit in its system's colour, as the dashboard shows that
// reading (teal for the processor, violet for the memory), and amber past
// its warn line: plant.loadWarn, nine tenths of the memory, and for the
// outlet ten degrees short of its limit (Plant.tempWarn). At the limit the
// plant is over temperature: the lower blade and its edge are red, as the
// bar's core is, and flash with the annunciator for as long as its CORE
// OUTLET window is not acknowledged. Without a sensor the lower blade
// stays dark and reads a dash.
//
// It is a warning sign by its shape, so it runs dark: idle, a sliver at
// each throat and the hub's lamp are all that is lit.
//
// The pointer on a blade has its legend give way to the long reading: the
// load average, the memory in GiB, the outlet's two lines. A click on
// THERMAL POWER opens the processes window, one on PRIMARY PRESS or CORE
// OUTLET the bar's core monitor, one on the hub the plant room. Nothing on
// it takes the pointer for itself, so the whole of it is body to drag.
WidgetWindow {
    id: widget

    key: "trefoil"
    designWidth: 328
    designHeight: 306
    tone: Colours.displayUranium
    pieces: [
        {
            material: "glass",
            points: corners[0]
        },
        {
            material: "glass",
            points: corners[1]
        },
        {
            material: "glass",
            points: corners[2],
            line: outletLine
        },
        {
            material: "glass",
            points: corners[3],
            line: hubTone
        }
    ]

    // ---- the plan ----
    // The pieces' corners in design px: three blades, each from 64 to 164
    // px out of the middle and 60 degrees wide with one facet joint at mid
    // arc, and the hub, a hexagon of radius 30 whose every other corner
    // points into a blade's throat.
    readonly property var corners: [[[100, 142], [0, 142], [21.97, 60], [82, 0], [132, 86.57]], [[196, 86.57], [246, 0], [306.03, 60], [328, 142], [228, 142]], [[132, 197.43], [196, 197.43], [246, 284.03], [164, 306], [82, 284.03]], [[164, 112], [189.98, 127], [189.98, 157], [164, 172], [138.02, 157], [138.02, 127]]]
    readonly property point middle: Qt.point(164, 142)
    readonly property real throat: 64
    readonly property real rim: 164
    // how far out a blade's own middle is: where its words stand
    readonly property real heart: 112
    // The blades, in the order of their pieces: the angle each begins at
    // (clockwise from the right, as the screen turns), its name for the
    // rig, its legend and its unit.
    readonly property var blades: [
        {
            name: "power",
            from: 180,
            legend: ["THERMAL", "POWER"],
            unit: "%"
        },
        {
            name: "press",
            from: 300,
            legend: ["PRIMARY", "PRESS"],
            unit: "%"
        },
        {
            name: "outlet",
            from: 60,
            legend: ["CORE", "OUTLET"],
            unit: "°C"
        }
    ]
    // each blade's colour: its system's, as the dashboard has them
    readonly property var hues: [Colours.displayCoolant, Colours.displayIon, Colours.displayCoolant]
    // the share of the memory from which PRIMARY PRESS is amber (the
    // dashboard's gauge has the same line), and how many degrees short of
    // its limit CORE OUTLET is
    readonly property real pressWarn: 0.9
    readonly property real approach: 10
    readonly property real gib: 1024 * 1024 * 1024
    // one device px in design px: the hairline's width
    readonly property real hair: 1 / dpr / unit
    // The pane of a blade is the glass inside its body's second line: the
    // hairline, its glow and that line are the bezel round it, `moat`
    // design px wide. `low` and `high` are how far out of the middle the
    // pane's inner corners and its rim lie, measured as the rim's own
    // facets are; a reading runs from the one to the other.
    readonly property real moat: (Tokens.s(5) + 1) / unit
    readonly property real low: throat + moat * (Math.tan(Math.PI / 6) + Math.tan(Math.PI / 12))
    readonly property real high: rim - moat / Math.cos(Math.PI / 12)
    function reach(level: real): real {
        return low + (high - low) * level;
    }

    // ---- the look ----
    // How strongly a blade is lit: its fill at the leading edge (the
    // throat's end of it has `throatShare` of that), the faint line behind
    // the edge, the graduations, the warn and limit lines, and how much of
    // its strength a line keeps where it passes behind words.
    readonly property real fillAlpha: 0.3
    readonly property real throatShare: 0.3
    readonly property real echoAlpha: 0.4
    readonly property real tickAlpha: 0.34
    readonly property real warnAlpha: 0.5
    readonly property real behind: 0.3
    // the leading edge's width, its glow's, and how far behind it the
    // faint line runs, in design px
    readonly property real leadWidth: 1.5
    readonly property real glowWidth: 7
    readonly property real echoGap: 4

    // a point `r` design px out of the middle towards `deg`
    function polar(r: real, deg: real): point {
        const a = deg * Math.PI / 180;
        return Qt.point(middle.x + r * Math.cos(a), middle.y + r * Math.sin(a));
    }
    // The part of a polygon that lies inside a convex one (Sutherland and
    // Hodgman's cut, an edge of the frame at a time): both are lists of
    // points, and so is the answer, [] where nothing is left.
    function clipped(subject: var, frame: var): var {
        let area = 0;
        for (let i = 0; i < frame.length; i++) {
            const p = frame[i], q = frame[(i + 1) % frame.length];
            area += p.x * q.y - q.x * p.y;
        }
        const sign = area > 0 ? 1 : -1;
        let kept = subject;
        for (let i = 0; i < frame.length && kept.length > 0; i++) {
            const a = frame[i], b = frame[(i + 1) % frame.length];
            const side = p => sign * ((b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x));
            const next = [];
            for (let j = 0; j < kept.length; j++) {
                const p = kept[j], q = kept[(j + 1) % kept.length];
                const sp = side(p), sq = side(q);
                if (sp >= 0)
                    next.push(p);
                if ((sp >= 0) !== (sq >= 0))
                    next.push(Qt.point(p.x + (q.x - p.x) * sp / (sp - sq), p.y + (q.y - p.y) * sp / (sp - sq)));
            }
            kept = next;
        }
        return kept;
    }
    // a polygon of design px as a closed path in the window's px
    function trace(points: var): string {
        return Geom.closed(points.map(p => Qt.point(p.x * unit, p.y * unitY)));
    }
    // the part of the line from a to b that lies inside a convex polygon,
    // as shares of the way along it: [from, to], or null for none
    function span(a: point, b: point, frame: var): var {
        let area = 0;
        for (let i = 0; i < frame.length; i++) {
            const p = frame[i], q = frame[(i + 1) % frame.length];
            area += p.x * q.y - q.x * p.y;
        }
        const sign = area > 0 ? 1 : -1;
        let from = 0, to = 1;
        for (let i = 0; i < frame.length; i++) {
            const p = frame[i], q = frame[(i + 1) % frame.length];
            const sa = sign * ((q.x - p.x) * (a.y - p.y) - (q.y - p.y) * (a.x - p.x));
            const sb = sign * ((q.x - p.x) * (b.y - p.y) - (q.y - p.y) * (b.x - p.x));
            if (sa < 0 && sb < 0)
                return null;
            if (sa < 0)
                from = Math.max(from, sa / (sa - sb));
            else if (sb < 0)
                to = Math.min(to, sa / (sa - sb));
        }
        return to - from > 1e-6 ? [from, to] : null;
    }
    // Lines to stroke, as a path in the window's px: each of `lines` ([a,
    // b] in design px, one running on from the one before) cut to the
    // convex `room` and broken where it crosses one of the boxes in
    // `clear`, as a map's contour is broken for its figure.
    function strokes(lines: var, room: var, clear: var): string {
        const xy = p => (p.x * unit).toFixed(3) + " " + (p.y * unitY).toFixed(3);
        let path = "", pen = null;
        for (const [a, b] of lines) {
            const whole = span(a, b, room);
            let parts = whole ? [whole] : [];
            for (const gap of clear) {
                const hid = parts.length > 0 ? span(a, b, gap) : null;
                if (!hid)
                    continue;
                const left = [];
                for (const [t0, t1] of parts) {
                    if (hid[0] > t0)
                        left.push([t0, Math.min(t1, hid[0])]);
                    if (hid[1] < t1)
                        left.push([Math.max(t0, hid[1]), t1]);
                }
                parts = left.filter(part => part[1] - part[0] > 1e-6);
            }
            for (const [t0, t1] of parts) {
                const p = Qt.point(a.x + (b.x - a.x) * t0, a.y + (b.y - a.y) * t0), q = Qt.point(a.x + (b.x - a.x) * t1, a.y + (b.y - a.y) * t1);
                // (on from where the pen is, the two lines meet in a mitre)
                if (pen === null || Math.abs(pen.x - p.x) + Math.abs(pen.y - p.y) > 1e-6)
                    path += "M " + xy(p) + " ";
                path += "L " + xy(q) + " ";
                pen = q;
            }
        }
        return path.trim();
    }
    // a box of the window's px as a polygon of design px
    function box(x: real, y: real, w: real, h: real): var {
        const x0 = x / unit, x1 = (x + w) / unit, y0 = y / unitY, y1 = (y + h) / unitY;
        return [Qt.point(x0, y0), Qt.point(x1, y0), Qt.point(x1, y1), Qt.point(x0, y1)];
    }

    // ---- the readings ----
    // As the plant has them, a sample every plant.interval. (Not readonly:
    // the rig gives each a figure of its own.)
    property real power: Plant.power
    property real pressure: Plant.pressure
    property real temperature: Plant.temperature
    property bool hasTemperature: Plant.hasTemperature
    property real tempMax: Config.plant.tempMax
    property real tempWarn: Plant.tempWarn
    property bool overTemp: Plant.overTemp
    property real loadWarn: Config.plant.loadWarn
    property real keff: Plant.keff
    property color regimeColour: Plant.regimeColour
    property real memUsed: Plant.monitor.memUsed
    property real memTotal: Plant.monitor.memTotal
    property real load1: Plant.monitor.load1
    // the annunciator's window for the outlet (CORE OUTLET TEMP HI) has
    // tripped and nobody has acknowledged it; its slow flash; its TEST key
    readonly property var outletAlarm: Alarms.tiles.find(t => t.key === "outlet") ?? null
    property bool unacked: outletAlarm !== null && outletAlarm.latched && !outletAlarm.acked
    property bool beat: Alarms.slow
    property bool lampTest: Alarms.lampTest
    // every reading in one text: a change in any of them is a new reading
    readonly property string reading: [power, pressure, temperature, hasTemperature, tempMax, tempWarn, overTemp, loadWarn, keff, regimeColour, memUsed, memTotal, load1, unacked, lampTest].join(" ")

    // What is shown: the reading last taken while the widget could be seen
    // (`shown`, the hub's colour with it), and how full each blade is
    // drawn, 0 to 1. The blades go from the reading before to the last one
    // as `mix` runs 0 to 1, stepped on the shell's ambient tick (Pulse)
    // over a short ease and then still.
    property var shown: ({
            power: 0,
            pressure: 0,
            temperature: 0,
            hasTemperature: false,
            tempMax: 105,
            tempWarn: 85,
            overTemp: false,
            loadWarn: 0.85,
            keff: 1,
            memUsed: 0,
            memTotal: 0,
            load1: 0,
            unacked: false,
            test: false
        })
    property color hubTone: Colours.displayCoolant
    property var before: [0, 0, 0]
    property var after: [0, 0, 0]
    property real mix: 1
    property real since: 0
    property var levels: [0, 0, 0]
    // the flash's half that is lit, as last seen
    property bool phase: true

    function render(): void {
        // (quick away and slow to rest, as a needle is)
        const t = 1 - Math.pow(1 - mix, 3);
        levels = after.map((b, i) => {
            const a = before[i] ?? 0;
            return Math.round((a + (b - a) * t) * 1000) / 1000;
        });
    }
    // the reading of this moment: shown, and the blades eased to it from
    // where they stand, or set at once where nothing steps (no ambient
    // motion, no animation)
    function take(): void {
        // (a sensor can hand over NaN or an infinity: those are no
        // reading, and a figure shows the dash for them, never the word)
        const finite = v => Number.isFinite(Number(v)) ? Number(v) : NaN;
        const share = v => Math.max(0, Math.min(1, finite(v) || 0));
        const total = finite(memTotal) > 0 ? finite(memTotal) : 0;
        const now = {
            power: share(power),
            pressure: share(pressure),
            temperature: finite(temperature),
            hasTemperature: hasTemperature && Number.isFinite(finite(temperature)),
            tempMax: finite(tempMax) || 0,
            tempWarn: finite(tempWarn),
            overTemp: overTemp,
            loadWarn: finite(loadWarn) || 0.85,
            keff: finite(keff) >= 0 ? finite(keff) : NaN,
            memUsed: Math.max(0, Math.min(total, finite(memUsed) || 0)),
            memTotal: total,
            load1: Math.max(0, finite(load1)),
            unacked: unacked,
            test: lampTest
        };
        const to = now.test ? [1, 1, 1] : [now.power, now.pressure, now.hasTemperature && now.tempMax > 0 ? share(now.temperature / now.tempMax) : 0];
        shown = now;
        hubTone = Colours.lit(regimeColour);
        phase = beat;
        // (a reading that moves no blade begins no ease)
        if (to.every((v, i) => v === after[i]))
            return;
        const ease = live && Pulse.running && Tokens.anim.slow > 0;
        before = ease ? levels : to;
        after = to;
        since = Pulse.time;
        mix = ease ? 0 : 1;
        render();
    }
    // (unseen, nothing is taken: the reading of the moment it is seen again is)
    onReadingChanged: if (live)
        take()
    onLiveChanged: if (live)
        take()
    onBeatChanged: if (live && flashing)
        phase = beat
    Component.onCompleted: if (live)
        take()
    // (the tick is kept going while an ease is under way)
    pulsing: mix < 1
    Connections {
        target: Pulse
        enabled: widget.live && widget.mix < 1

        function onTimeChanged(): void {
            const span = Tokens.anim.slow / 1000;
            widget.mix = span > 0 ? Math.max(0, Math.min(1, (Pulse.time - widget.since) / span)) : 1;
            widget.render();
        }
        // (the tick stopped in the middle of an ease: it would never end)
        function onRunningChanged(): void {
            if (Pulse.running)
                return;
            widget.mix = 1;
            widget.render();
        }
    }

    // each blade's state ("" as it should be, "warn", "alarm") and the
    // colour that gives it: its own, amber, red
    readonly property var marks: shown.test ? ["", "", ""] : [shown.power >= shown.loadWarn ? "warn" : "", shown.pressure >= pressWarn ? "warn" : "", shown.overTemp ? "alarm" : shown.hasTemperature && shown.temperature >= shown.tempWarn - approach ? "warn" : ""]
    readonly property var tints: marks.map((mark, i) => mark === "alarm" ? Colours.displayAccent : mark === "warn" ? Colours.displayHazard : hues[i])
    // its figure (with no sensor the dashboard's own mark for no reading),
    // and the long reading the pointer on it brings up
    readonly property var figures: shown.test ? ["888", "888", "888"] : [String(Math.round(shown.power * 100)), String(Math.round(shown.pressure * 100)), shown.hasTemperature ? String(Math.round(shown.temperature)) : "\u2014"]
    readonly property var more: [["LOAD AVG", Number.isFinite(shown.load1) ? shown.load1.toFixed(2) : "\u2014"], shown.memTotal > 0 ? [(shown.memUsed / gib).toFixed(1) + " GiB", "OF " + (shown.memTotal / gib).toFixed(1)] : ["NO", "READING"], !shown.hasTemperature ? ["NO", "SENSOR"] : Number.isFinite(shown.tempWarn) ? ["WARN " + Math.round(shown.tempWarn - approach) + " °C", "LIMIT " + Math.round(shown.tempWarn) + " °C"] : ["NO", "LIMIT"]]
    // how full a blade is at its warn line, and the outlet at its limit
    // (under 0: it has none)
    readonly property var warnAt: [shown.loadWarn, pressWarn, shown.hasTemperature && shown.tempMax > 0 && Number.isFinite(shown.tempWarn) ? (shown.tempWarn - approach) / shown.tempMax : -1]
    readonly property var limitAt: [-1, -1, shown.hasTemperature && shown.tempMax > 0 && Number.isFinite(shown.tempWarn) ? shown.tempWarn / shown.tempMax : -1]
    // The outlet's alarm flashes while nobody has acknowledged it (and
    // animations are on): `dimmed` is the half of a flash that is out.
    readonly property bool flashing: shown.overTemp && shown.unacked && !shown.test && Tokens.anim.speed > 0
    readonly property bool dimmed: flashing && !phase
    readonly property var outletLine: marks[2] !== "alarm" ? undefined : dimmed ? Colours.mix(Colours.displayEdge, Colours.displayAccent, 0.4) : Colours.displayAccent

    // ---- the hand ----
    onTapped: (at, piece) => {
        const plant = ShellApps.find("plant");
        if (piece === 0)
            ShellApps.find("processes")?.open();
        else if (piece === 3 && plant?.on)
            plant.open();
        else
            // (the plant room is a part of the updates: with those off the
            // hub opens what the outlet does)
            ShellState.openRequested("core");
    }

    // ---- the blades ----
    // a line of a blade's gauge: stroked, square at its ends
    component Stroke: ShapePath {
        property alias path: svg.path

        fillColor: "transparent"
        capStyle: ShapePath.FlatCap
        joinStyle: ShapePath.MiterJoin

        PathSvg {
            id: svg
        }
    }

    Repeater {
        model: widget.blades.length

        Item {
            id: blade

            required property int index
            readonly property var plan: widget.blades[index]
            readonly property real from: plan.from
            readonly property string mark: widget.marks[index] ?? ""
            readonly property color tint: widget.tints[index] ?? widget.hues[index]
            // no reading to show: the outlet with no sensor
            readonly property bool dark: index === 2 && !widget.shown.hasTemperature && !widget.shown.test
            readonly property bool dimmed: widget.dimmed && mark === "alarm"
            readonly property bool pointed: widget.pointedPiece === index
            readonly property var words: pointed ? widget.more[index] : plan.legend
            readonly property real level: widget.levels[index] ?? 0
            // how far out of the middle the reading reaches; how many of
            // the graduations (fifths) it has passed; whether its warn
            // line and its limit are still ahead of it
            readonly property real reach: widget.reach(level)
            readonly property int passed: dark ? 0 : Math.min(4, Math.floor(level * 5 + 1e-9))
            readonly property bool warnAhead: widget.warnAt[index] > level && widget.warnAt[index] < 1
            readonly property bool limitAhead: widget.limitAt[index] > level && widget.limitAt[index] < 1
            // the piece in design px, its pane, and its own middle
            readonly property var outline: widget.corners[index].map(p => Qt.point(p[0], p[1]))
            readonly property var room: Geom.inset(outline, widget.moat)
            readonly property point at: widget.polar(widget.heart, from + 30)
            // Where words stand on it, with a little air at either end: the
            // legend's two lines, the figure under them, and on the first
            // blade the widget's name (down to the blade's lower side: the
            // few px of a line left under it would be specks). A line
            // across the blade goes quiet behind them.
            readonly property var clear: {
                const air = Tokens.s(4), foot = block.y + second.y + second.height;
                const boxes = [first, second].map(line => widget.box(block.x + line.x + (line.width - line.contentWidth) / 2 - air, block.y + line.y, line.contentWidth + 2 * air, line.height));
                boxes.push(widget.box(block.x + amount.x - air, foot, amount.width + 2 * air, block.y + amount.y + amount.height - Tokens.s(2) - foot));
                if (index === 0)
                    boxes.push(widget.box(nameplate.x - air, nameplate.y, nameplate.width + 2 * air, widget.middle.y * widget.unitY - nameplate.y));
                return boxes;
            }

            // a line across the blade `r` out, on the rim's own two facets
            function facets(r: real): var {
                const tip = widget.polar(r, from + 30);
                return [[widget.polar(r, from), tip], [tip, widget.polar(r, from + 60)]];
            }
            // what of it lies in the pane, as a path: the whole of that, or
            // only what is clear of the words
            function whole(r: real): string {
                return widget.strokes(facets(r), room, []);
            }
            function line(r: real): string {
                return widget.strokes(facets(r), room, clear);
            }

            anchors.fill: parent

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                // The graduations ahead of the reading, at fifths:
                // engraved, so quiet, and quieter still behind the words.
                Stroke {
                    strokeColor: Colours.alpha(Colours.displayLabel, widget.tickAlpha * widget.behind)
                    strokeWidth: 1 / widget.dpr
                    path: [1, 2, 3, 4].filter(n => n > blade.passed).map(n => blade.whole(widget.reach(n / 5))).join(" ")
                }
                Stroke {
                    strokeColor: Colours.alpha(Colours.displayLabel, widget.tickAlpha)
                    strokeWidth: 1 / widget.dpr
                    path: [1, 2, 3, 4].filter(n => n > blade.passed).map(n => blade.line(widget.reach(n / 5))).join(" ")
                }
                // where it turns amber, and where the outlet turns red
                Stroke {
                    strokeColor: Colours.alpha(Colours.displayHazard, widget.warnAlpha)
                    strokeWidth: 1 / widget.dpr
                    path: blade.warnAhead ? blade.line(widget.reach(widget.warnAt[blade.index])) : ""
                }
                Stroke {
                    strokeColor: Colours.alpha(Colours.displayAccent, widget.warnAlpha)
                    strokeWidth: 1 / widget.dpr
                    path: blade.limitAhead ? blade.line(widget.reach(widget.limitAt[blade.index])) : ""
                }
                // The reading: the blade lit from its throat as far as it
                // reaches, brighter towards its leading edge.
                ShapePath {
                    strokeWidth: -1
                    fillGradient: RadialGradient {
                        centerX: widget.middle.x * widget.unit
                        centerY: widget.middle.y * widget.unitY
                        focalX: centerX
                        focalY: centerY
                        focalRadius: widget.low * widget.unit
                        centerRadius: Math.max(widget.low + 1, blade.reach) * widget.unit

                        GradientStop {
                            position: 0
                            color: Colours.alpha(blade.tint, (blade.dimmed ? widget.fillAlpha / 3 : widget.fillAlpha) * widget.throatShare)
                        }
                        GradientStop {
                            position: 1
                            color: Colours.alpha(blade.tint, blade.dimmed ? widget.fillAlpha / 3 : widget.fillAlpha)
                        }
                    }

                    PathSvg {
                        path: blade.dark ? "" : widget.trace(widget.clipped([widget.polar(widget.throat, blade.from), widget.polar(widget.throat, blade.from + 60), widget.polar(blade.reach, blade.from + 60), widget.polar(blade.reach, blade.from + 30), widget.polar(blade.reach, blade.from)], blade.room))
                    }
                }
                // the graduations it has passed: cut into the light
                Stroke {
                    strokeColor: Colours.alpha(Colours.display, 0.7)
                    strokeWidth: 1 / widget.dpr
                    path: [1, 2, 3, 4].filter(n => n <= blade.passed).map(n => blade.whole(widget.reach(n / 5))).join(" ")
                }
                // The leading edge: a glow round it, one faint line behind
                // it, and the edge itself at full strength, but for where
                // it passes behind words.
                Stroke {
                    strokeColor: Colours.alpha(blade.tint, blade.dimmed ? 0.04 : 0.12)
                    strokeWidth: widget.glowWidth * widget.unit
                    path: blade.dark ? "" : blade.whole(blade.reach - widget.leadWidth / 2)
                }
                Stroke {
                    strokeColor: Colours.alpha(blade.tint, blade.dimmed ? widget.echoAlpha / 3 : widget.echoAlpha)
                    strokeWidth: widget.unit
                    path: blade.dark ? "" : blade.line(blade.reach - widget.echoGap)
                }
                Stroke {
                    strokeColor: Colours.alpha(blade.tint, widget.behind * (blade.dimmed ? 0.35 : 1))
                    strokeWidth: widget.leadWidth * widget.unit
                    path: blade.dark ? "" : blade.whole(blade.reach - widget.leadWidth / 2)
                }
                Stroke {
                    strokeColor: Colours.alpha(blade.tint, blade.dimmed ? 0.35 : 1)
                    strokeWidth: widget.leadWidth * widget.unit
                    path: blade.dark ? "" : blade.line(blade.reach - widget.leadWidth / 2)
                }
            }

            // The legend's two lines and the figure under them, about the
            // blade's own middle (its lines are named for the rig:
            // power-1, power-2, power). Capitals have nothing under the
            // line, so the lines stand close.
            Column {
                id: block

                x: Math.round(blade.at.x * widget.unit - width / 2)
                y: Math.round(blade.at.y * widget.unitY - height / 2)
                width: widget.px(84)
                spacing: -Tokens.s(3)

                Txt {
                    id: first

                    objectName: blade.plan.name + "-1"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Tokens.font.px(8)
                    text: blade.words[0]
                    label: true
                    // (a reading keeps its case: GiB)
                    font.capitalization: Font.MixedCase
                    font.letterSpacing: blade.pointed ? 1 : Tokens.font.tracking
                    color: blade.pointed ? Colours.displayText : Colours.displayLabel
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    id: second

                    objectName: blade.plan.name + "-2"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Tokens.font.px(8)
                    text: blade.words[1]
                    label: true
                    font.capitalization: Font.MixedCase
                    font.letterSpacing: blade.pointed ? 1 : Tokens.font.tracking
                    color: blade.pointed ? Colours.displayText : Colours.displayLabel
                    font.pixelSize: Tokens.font.tiny
                }
                Row {
                    id: amount

                    anchors.horizontalCenter: parent.horizontalCenter
                    topPadding: Tokens.s(3)
                    spacing: Tokens.s(2)

                    Txt {
                        id: figure

                        objectName: blade.plan.name
                        text: widget.figures[blade.index]
                        color: blade.mark === "" ? Colours.displayText : blade.tint
                        font.pixelSize: Tokens.font.large
                        font.weight: Font.Bold
                    }
                    Txt {
                        anchors.baseline: figure.baseline
                        text: blade.plan.unit
                        label: true
                        color: Colours.displayLabel
                        font.pixelSize: Tokens.font.tiny
                        font.letterSpacing: 0
                    }
                }
            }
        }
    }

    // ---- the hub ----
    // a lamp: the regime's colour over the glass, brighter under the
    // pointer and in a lamp test
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillColor: widget.shown.test || widget.pointedPiece === 3 ? Colours.alpha(widget.hubTone, 0.3) : Colours.lampFill(widget.hubTone)

            PathSvg {
                path: widget.trace(Geom.inset(widget.corners[3].map(p => Qt.point(p[0], p[1])), widget.hair))
            }
        }
    }
    Txt {
        objectName: "keff"
        x: Math.round(widget.middle.x * widget.unit - width / 2)
        y: Math.round(widget.middle.y * widget.unitY - height / 2)
        width: widget.px(38)
        horizontalAlignment: Text.AlignHCenter
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Tokens.font.px(8)
        text: widget.shown.test ? "8.888" : Number.isFinite(widget.shown.keff) ? widget.shown.keff.toFixed(3) : "\u2014"
        color: widget.hubTone
        font.pixelSize: Tokens.font.small
        font.weight: Font.Bold
    }

    // ---- its name ----
    // (low in the first blade: the one corner with room for it)
    WidgetLegend {
        id: nameplate

        x: widget.px(20)
        y: Math.round(126 * widget.unitY - height / 2)
        text: widget.legend
        glass: true
        tone: widget.tone
    }
}
