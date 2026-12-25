// modules/widgets/FuelLattice.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// FUEL LATTICE, a desk widget: the processor as a reactor core seen from
// above. One hexagonal fuel cell to a CPU thread, all of them one
// saw-edged plate, and one more cell drawn out to the right of it: the
// HOT CHANNEL, which names the busiest thread, its load and the peaking
// factor Fq (the busiest over the mean), or the cell under the pointer.
//
// In each cell a pane of glass (LatticeGlass.qml), and in the pane a
// pellet (LatticePellet.qml) that grows and brightens with the thread's
// load (Plant.monitor.coreUsage, a sample every plant.interval): teal
// glass, and an amber lamp from plant.loadWarn up. Amber, where the
// dashboard's rods go red: on the desk red is kept for the core outlet
// too hot (Plant.overTemp), which turns the hot channel red (its edge,
// its figure and its gauge) and nothing else. The hottest cell's pane has
// a lit edge. Round the hot channel's own pane runs a gauge of the load
// it names, clockwise from the top.
//
// The lattice is cut for the machine: lattice() picks the rows for the
// number of threads and makes the outline from them, once, before the
// window is shown (a window keeps the size it was made at). Eight threads
// are rows of 3, 2 and 3.
//
// A click on the lattice opens the processes window, one on the hot
// channel the dashboard's performance tab. The annunciator's lamp test
// (Alarms.lampTest) lights every cell and every figure.
WidgetWindow {
    id: widget

    key: "lattice"
    tone: Colours.displayCoolant
    // held back until the machine has said how many threads it has
    ready: false
    designWidth: plan.width
    designHeight: plan.height
    pieces: [
        {
            points: plan.outline,
            material: "plate"
        },
        {
            points: plan.channel,
            material: "plate",
            line: tooHot ? Colours.displayAccent : undefined
        }
    ]

    // The threads the lattice is cut for: the machine's, taken once.
    // `threads` in the widget's kept state says another number, for
    // pictures of other machines' cores (the rig sets it): the cells past
    // the machine's own stand at nothing.
    property int threads: 0
    readonly property var plan: lattice(threads)
    function begin(): void {
        if (threads > 0)
            return;
        const said = Math.round(Number(store.threads) || 0);
        const n = said > 0 ? said : Plant.monitor.coreCount;
        if (n <= 0)
            return;
        // (the number first: the plan, the design size and the window's
        // size follow it at once, and only then is the window shown)
        threads = n;
        ready = true;
    }
    Component.onCompleted: begin()
    Connections {
        target: Plant.monitor
        enabled: widget.threads === 0

        function onUpdated(): void {
            widget.begin();
        }
    }

    // The rows of cells a lattice may have, smallest first: each row is
    // one cell longer or shorter than the one over it, so they interlock,
    // and no outline has more than the 64 points the plugin takes. A
    // count between two takes the next one up and leaves its last cells
    // dark; past 80 threads cells are shared (the busiest of its threads
    // is what a cell shows).
    readonly property var patches: [[1], [2], [1, 2], [1, 2, 1], [2, 3], [1, 2, 3], [2, 3, 2], [3, 2, 3], [3, 4, 3], [2, 3, 2, 3, 2], [2, 3, 4, 3, 2], [5, 6, 5], [3, 4, 5, 4, 3], [4, 5, 4, 5, 4], [4, 5, 6, 5, 4], [6, 5, 6, 5, 6], [6, 7, 6, 7, 6], [4, 5, 6, 7, 6, 5, 4], [5, 6, 7, 8, 7, 6, 5], [7, 8, 7, 8, 7, 8, 7], [5, 6, 7, 8, 9, 8, 7, 6, 5], [9, 10, 9, 10, 9, 10, 9], [6, 7, 8, 9, 10, 9, 8, 7, 6], [5, 6, 7, 8, 9, 10, 9, 8, 7, 6, 5]]
    // A cell's radius and half its width over the flats, largest first:
    // whole numbers (within a hundredth of a regular hexagon), so every
    // corner of the outline is a whole px of the design.
    readonly property var sizes: [[52, 45], [48, 42], [44, 38], [40, 35], [36, 31], [32, 28], [28, 24], [24, 21], [20, 17]]
    // the hot channel is always the largest size: it holds words
    readonly property int channelR: 52
    readonly property int channelHw: 45

    // a point-up hexagon round (x, y), clockwise from its top
    function hexagon(x: real, y: real, r: real, hw: real): var {
        return [[x, y - r], [x + hw, y - r / 2], [x + hw, y + r / 2], [x, y + r], [x - hw, y + r / 2], [x - hw, y - r / 2]];
    }

    // The lattice for `n` threads, in design px: how many threads share a
    // cell (`per`), the cells that hold one (`count`, the first of
    // `cells`), each cell's centre, the size of a cell (`r`, `hw`), the
    // lattice's outline, the hot channel's hexagon and centre, and the
    // size of the whole. (Plain numbers in and out: a probe can ask for
    // any count.)
    function lattice(n: int): var {
        const per = Math.max(1, Math.ceil(n / 80));
        const count = Math.max(1, Math.ceil(n / per));
        const rows = patches.find(p => p.reduce((a, b) => a + b, 0) >= count) ?? patches[patches.length - 1];
        const widest = Math.max(...rows);
        // the largest cell that keeps the lattice within 400 by 340
        const size = sizes.find(s => widest * 2 * s[1] <= 400 && s[0] * (1.5 * rows.length + 0.5) <= 340) ?? sizes[sizes.length - 1];
        const r = size[0], hw = size[1];
        const cells = [];
        rows.forEach((length, row) => {
            for (let i = 0; i < length; i++)
                cells.push({
                    x: hw * (widest - length + 1 + 2 * i),
                    y: r + 1.5 * r * row
                });
        });
        // The outline: every edge that is one cell's only (an edge two
        // cells share is in the other the other way round), chained
        // clockwise from the first cell's top. The corners are whole
        // numbers, so two cells' corners at one spot are the same text.
        const edges = {};
        for (const c of cells) {
            const v = hexagon(c.x, c.y, r, hw);
            for (let i = 0; i < 6; i++)
                edges[v[i] + ">" + v[(i + 1) % 6]] = [v[i], v[(i + 1) % 6]];
        }
        const next = {};
        for (const k in edges) {
            const [a, b] = edges[k];
            if (!((b + ">" + a) in edges))
                next[a] = b;
        }
        const outline = [];
        const first = hexagon(cells[0].x, cells[0].y, r, hw)[0];
        for (let at = first; at && outline.length < 128; at = next[at]) {
            outline.push(at);
            if (String(next[at]) === String(first))
                break;
        }
        // The hot channel stands clear of the lattice's whole box (the
        // plugin takes no two parts whose boxes overlap; 5 px is as near
        // as it lets one come), level with the middle row.
        const width = widest * 2 * hw;
        const height = r * (1.5 * rows.length + 0.5);
        const channelAt = {
            x: width + 5 + channelHw,
            y: Math.max(channelR, Math.min(height - channelR, r + 1.5 * r * Math.floor(rows.length / 2)))
        };
        return {
            per: per,
            count: count,
            rows: rows,
            r: r,
            hw: hw,
            cells: cells,
            outline: outline,
            channelAt: channelAt,
            channel: hexagon(channelAt.x, channelAt.y, channelR, channelHw),
            width: width + 5 + channelHw * 2,
            height: Math.max(height, channelR * 2),
            // (under this the cells are too small for their numbers)
            numbered: r >= 30
        };
    }

    // ---- the readings ----
    // each thread's load, 0 to 1, as the plant last sampled it. (Not
    // readonly, none of the three: the rig gives each a value of its own.)
    property var usage: Plant.monitor.coreUsage
    // the core outlet is too hot
    property bool overTemp: Plant.overTemp
    // the annunciator's lamp test: every cell and every figure lit
    property bool lampTest: Alarms.lampTest
    // the two as they were when the lattice was last seen: what is drawn
    property bool tooHot: false
    property bool testing: false
    // The cells go from the sample before to the last one as `mix` runs 0
    // to 1, stepped on the shell's ambient tick (Pulse) over a short ease
    // and then still; `levels` is what each shows now, in hundredths (a
    // cell that moved by less is not drawn again).
    property var before: []
    property var after: []
    property real mix: 1
    property real since: 0
    property var levels: []
    // the thread a cell's figure is (the busiest of those that share it)
    property var threadOf: []
    // the hottest cell, the mean of them all and the peaking factor
    property int hot: 0
    property real factor: 1
    // a sample was taken that held a thread: before one, the hot channel
    // names nothing
    property bool sampled: false

    function render(): void {
        levels = after.map((b, i) => {
            const a = before[i] ?? 0;
            return Math.round((a + (b - a) * mix) * 100) / 100;
        });
    }
    // the last sample taken: eased to from what is shown, or shown at once
    // where nothing steps (no ambient motion, no animation)
    function take(): void {
        const n = usage?.length ?? 0;
        const per = plan.per;
        const now = [], who = [];
        for (let k = 0; k < plan.count; k++) {
            let top = 0, at = k * per;
            for (let j = k * per; j < Math.min(n, (k + 1) * per); j++) {
                const u = Math.max(0, Math.min(1, Number(usage[j]) || 0));
                if (u > top) {
                    top = u;
                    at = j;
                }
            }
            now.push(top);
            who.push(at);
        }
        let top = 0, sum = 0;
        for (let k = 0; k < now.length; k++) {
            sum += now[k];
            if (now[k] > now[top])
                top = k;
        }
        // (the hottest stays the hottest until another is clearly hotter:
        // on an idle machine the lit edge would hop about at every sample)
        if (hot < 0 || hot >= now.length || now[top] - now[hot] > 0.02)
            hot = top;
        factor = sum > 0 ? now[top] / (sum / now.length) : 1;
        sampled = n > 0;
        const ease = live && Pulse.running && Tokens.anim.normal > 0;
        before = ease ? levels : now;
        after = now;
        threadOf = who;
        since = Pulse.time;
        mix = ease ? 0 : 1;
        render();
    }
    function note(): void {
        tooHot = overTemp;
        testing = lampTest;
    }
    // (unseen, nothing is taken: what holds in the moment it is seen again is)
    onUsageChanged: if (live)
        take()
    onOverTempChanged: if (live)
        note()
    onLampTestChanged: if (live)
        note()
    onLiveChanged: if (live) {
        note();
        take();
    }
    // (the tick is kept going while an ease is under way)
    pulsing: mix < 1
    Connections {
        target: Pulse
        enabled: widget.live && widget.mix < 1

        function onTimeChanged(): void {
            const span = Tokens.anim.normal / 1000;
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

    // ---- the hand ----
    // the cell the pointer is over (-1: none, or a dark one)
    readonly property int pointing: {
        if (pointedPiece !== 0)
            return -1;
        const p = pointer;
        for (let i = 0; i < plan.count; i++) {
            const dx = Math.abs(p.x - plan.cells[i].x), dy = Math.abs(p.y - plan.cells[i].y);
            if (dx <= plan.hw && dy <= plan.r - dx * plan.r / 2 / plan.hw)
                return i;
        }
        return -1;
    }
    // the cell the hot channel names: the one pointed at, or the hottest
    readonly property int named: pointing >= 0 ? pointing : hot
    readonly property real namedLoad: after[named] ?? 0

    onTapped: (at, piece) => {
        if (piece === 1)
            ShellState.dashboardRequested(ShellState.tabIndex("performance"), false);
        else
            ShellApps.find("processes")?.open();
    }

    // the name the dashboard gives a thread: C00, C01, ...
    function threadName(thread: int): string {
        return "C" + String(thread).padStart(2, "0");
    }

    // ---- what is drawn ----
    // points of the design in the window's px, for a shape that fills the
    // window: across by the window's scale across and down by its scale
    // down, as the body is drawn
    function placed(points: var): var {
        return points.map(p => Qt.point(p[0] * unit, p[1] * unitY));
    }
    // A hexagon of the design in the window's px, each corner on a whole
    // px of the screen: at a scale between two whole ones (the text scale
    // grows the plates by a fraction) a pane's upright sides are still one
    // sharp column each.
    function corners(x: real, y: real, r: real, hw: real): var {
        return placed(hexagon(x, y, r, hw)).map(p => Qt.point(Math.round(p.x * dpr) / dpr, Math.round(p.y * dpr) / dpr));
    }
    // the same about the top left corner of its box, for an item laid on it
    function own(hex: var): var {
        return hex.map(p => Qt.point(p.x - hex[5].x, p.y - hex[0].y));
    }
    readonly property var hexes: plan.cells.map(c => corners(c.x, c.y, plan.r, plan.hw))
    readonly property var channelHex: corners(plan.channelAt.x, plan.channelAt.y, channelR, channelHw)
    // the body's hairline along the outline, one device px: left to show
    readonly property real hair: 1 / Math.max(1, dpr)
    // the line of a cell's pane (-1 and a dark cell: none)
    function rim(cell: int): var {
        return cell >= 0 && cell < plan.count ? Geom.inset(hexes[cell], Tokens.s(5) + 0.5) : [];
    }
    // The gauge round the hot channel's pane, as a path: a bar along each
    // side, between a hexagon set in by `from` and one set in by `to`,
    // with a notch of `gap` px at each corner, from the top corner
    // clockwise `share` of the way round. The last bar is as much of
    // itself as that comes to, and two notches long at the least: a dot
    // of a bar just begun would look like a flaw in the glass.
    function bars(hex: var, from: real, to: real, gap: real, share: real): string {
        const outer = Geom.inset(hex, from), inner = Geom.inset(hex, to);
        const run = Math.max(0, Math.min(1, share)) * 6;
        const side = Math.hypot(outer[1].x - outer[0].x, outer[1].y - outer[0].y);
        // (half a notch at either end of a bar, as a share of a side)
        const half = side > 0 ? gap / 2 / side : 0;
        const at = (ring, i, part) => {
            const a = ring[i], b = ring[(i + 1) % 6];
            return Qt.point(a.x + (b.x - a.x) * part, a.y + (b.y - a.y) * part);
        };
        const out = [];
        for (let i = 0; i < 6; i++) {
            if (run - i <= half)
                break;
            const end = Math.min(1 - half, Math.max(run - i, 5 * half));
            out.push(Geom.closed([at(outer, i, half), at(outer, i, end), at(inner, i, end), at(inner, i, half)]));
        }
        return out.join(" ");
    }

    // ---- the cells ----
    LatticeGlass {
        objectName: "board"
        anchors.fill: parent
        hexes: widget.hexes
        // (the first cell where the scale puts it, on a whole px or not)
        first: widget.placed(widget.hexagon(widget.plan.cells[0].x, widget.plan.cells[0].y, widget.plan.r, widget.plan.hw))
        plate: widget.placed(widget.plan.outline)
        hair: widget.hair

        // (the last cells of a patch larger than the count hold no thread:
        // dark glass, and no pellet)
        Repeater {
            model: widget.plan.count

            LatticePellet {
                required property int index
                readonly property var hex: widget.hexes[index]

                // (named for the rig: pellet-0, pellet-1, ...)
                objectName: "pellet-" + index
                x: hex[5].x
                y: hex[0].y
                width: hex[1].x - hex[5].x
                height: hex[3].y - hex[0].y
                pane: Geom.inset(widget.own(hex), Tokens.s(5))
                level: widget.testing ? 1 : (widget.levels[index] ?? 0)
                hot: level >= Config.plant.loadWarn
                number: widget.plan.numbered ? String(index).padStart(2, "0") : ""
                cap: channel.capSmall
                dpr: widget.dpr
            }
        }
    }
    // the lit edge of the hottest cell's pane, and over it the edge of the
    // cell pointed at
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.mix(Colours.displayEdge, Colours.displayHazard, 0.4 + 0.6 * (widget.levels[widget.hot] ?? 0))
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathSvg {
                path: Geom.closed(widget.rim(widget.sampled ? widget.hot : -1))
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.displayText
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathSvg {
                path: Geom.closed(widget.rim(widget.pointing))
            }
        }
    }

    // ---- the hot channel ----
    // (its lines are named for the rig: hot, figure, factor)
    LatticeGlass {
        objectName: "channel"
        anchors.fill: parent
        hexes: [widget.channelHex]
        plate: widget.placed(widget.plan.channel)
        hair: widget.hair
        edge: widget.tooHot ? Colours.mix(Colours.displayEdge, Colours.displayAccent, 0.5) : widget.pointedPiece === 1 ? Colours.displayLabel : Colours.mix(Colours.displayEdge, Colours.displayLabel, 0.12)
        lit: widget.tooHot ? Colours.mix(Colours.displayEdge, Colours.displayAccent, 0.8) : widget.pointedPiece === 1 ? Colours.displayText : Colours.mix(Colours.displayEdge, Colours.displayLabel, 0.6)

        Item {
            id: channel

            // what the gauge and the figure are lit in
            readonly property bool warm: widget.testing || widget.namedLoad >= Config.plant.loadWarn
            readonly property color lamp: widget.tooHot ? Colours.displayAccent : warm ? Colours.displayHazard : Colours.displayCoolant
            readonly property color pen: widget.tooHot ? Colours.displayAccent : warm ? Colours.displayHazard : Colours.displayText
            readonly property var hex: widget.own(widget.channelHex)
            // The four lines stand as one block, each set by its capitals
            // and figures and not by its box (which is taller, and not
            // evenly): how tall those are in the two sizes of type is
            // measured on a figure of each (twice from its baseline to
            // its middle: the box round its ink is in whole px, and may
            // reach under the baseline). The room between the lines is
            // in px of the design: 3 under HOT, and 11 either side of the
            // figure, or as much of that as leaves the block no taller
            // than it is at the default text scale (the text scale goes
            // further than the plate's own). The block stands a little
            // over the middle of the pane: its last line is the widest,
            // and the pane narrows towards its lower corner.
            readonly property real capSmall: -2 * small.tightBoundingRect.y - small.tightBoundingRect.height
            readonly property real capLarge: -2 * large.tightBoundingRect.y - large.tightBoundingRect.height
            readonly property real near: 3 * widget.unitY
            readonly property real far: Math.max(5 * widget.unitY, Math.min(11 * widget.unitY, (59 * widget.unitY - 3 * capSmall - capLarge - near) / 2))
            readonly property real head: (height - 3 * capSmall - capLarge - near - 2 * far) / 2 - 2.5 * widget.unitY
            // where the top of a line's box goes for its capitals to
            // start `at` px down the block, and where its left side goes
            // for it to stand in the middle (`push`: px to the right of
            // that). Whole px of the screen, both: the type is drawn sharp.
            function down(line: Item, cap: real, at: real): real {
                return Math.round((y + head + at + cap - line.baselineOffset) * widget.dpr) / widget.dpr - y;
            }
            function across(line: Item, push: real): real {
                return Math.round((x + (width - line.width) / 2 + push) * widget.dpr) / widget.dpr - x;
            }

            TextMetrics {
                id: small

                font: factorLine.font
                text: "0"
            }
            TextMetrics {
                id: large

                font.family: figureLine.font.family
                font.weight: figureLine.font.weight
                font.pixelSize: figureLine.fontInfo.pixelSize
                text: "0"
            }

            x: widget.channelHex[5].x
            y: widget.channelHex[0].y
            width: widget.channelHex[1].x - widget.channelHex[5].x
            height: widget.channelHex[3].y - widget.channelHex[0].y

            // The gauge: the load named, lit along the pane's own edge
            // from the top clockwise, a bar to a side.
            Shape {
                id: gauge

                objectName: "gauge"
                // (how far round it is lit, for the rig)
                readonly property real share: widget.testing ? 1 : widget.sampled ? (widget.levels[widget.named] ?? 0) : 0

                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                // (the unlit bars, faint and inside the pane's own edge:
                // without them a low load is a lone tick that reads as a
                // flaw and not as a gauge)
                ShapePath {
                    strokeWidth: -1
                    fillColor: Colours.mix(Colours.displayEdge, channel.lamp, 0.3)

                    PathSvg {
                        path: widget.bars(channel.hex, Tokens.s(6), Tokens.s(7), Tokens.s(3), 1)
                    }
                }
                ShapePath {
                    strokeWidth: -1
                    fillColor: channel.lamp

                    PathSvg {
                        path: widget.bars(channel.hex, Tokens.s(5), Tokens.s(7), Tokens.s(3), gauge.share)
                    }
                }
            }
            // (A label's letters are spaced out, the last one too: it is
            // set half that to the right to stand in the middle.)
            Txt {
                id: hotLine

                objectName: "hot"
                // (only the hottest is the hot channel: a cell pointed at
                // is a fuel channel, and the line stays so that the block
                // does not lose its head)
                x: channel.across(hotLine, Tokens.font.tracking / 2)
                y: channel.down(hotLine, channel.capSmall, 0)
                text: widget.pointing < 0 || widget.testing ? "HOT" : "FUEL"
                label: true
                color: Colours.displayLabel
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                id: nameLine

                x: channel.across(nameLine, Tokens.font.tracking / 2)
                y: channel.down(nameLine, channel.capSmall, channel.capSmall + channel.near)
                text: "CHANNEL"
                label: true
                color: Colours.displayLabel
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                id: figureLine

                objectName: "figure"
                x: channel.across(figureLine, 0)
                y: channel.down(figureLine, channel.capLarge, 2 * channel.capSmall + channel.near + channel.far)
                width: Math.round(widget.px(70))
                horizontalAlignment: Text.AlignHCenter
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Tokens.font.px(8)
                text: widget.testing ? "C88 888%" : widget.sampled ? widget.threadName(widget.threadOf[widget.named] ?? widget.named) + " " + Math.round(widget.namedLoad * 100) + "%" : "C-- --%"
                color: channel.pen
                font.pixelSize: Tokens.font.body
                font.weight: Font.Bold
            }
            Txt {
                id: factorLine

                objectName: "factor"
                x: channel.across(factorLine, 0)
                y: channel.down(factorLine, channel.capSmall, 2 * channel.capSmall + channel.near + 2 * channel.far + channel.capLarge)
                width: Math.round(widget.px(56))
                horizontalAlignment: Text.AlignHCenter
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Tokens.font.px(8)
                text: "Fq " + (widget.testing ? "8.88" : widget.sampled ? widget.factor.toFixed(2) : "-.--")
                color: Colours.displayLabel
                font.pixelSize: Tokens.font.tiny
            }
        }
    }
}
