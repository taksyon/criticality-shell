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
// In each cell a pane of glass, and in the pane a pellet that grows and
// brightens with the thread's load (Plant.monitor.coreUsage, a sample
// every plant.interval): teal, and amber from plant.loadWarn up. Amber,
// where the dashboard's rods go red: on the desk red is kept for the core
// outlet too hot (Plant.overTemp), which turns the hot channel's edge and
// figure red and nothing else. The hottest cell's pane has a lit edge.
//
// The lattice is cut for the machine: lattice() picks the rows for the
// number of threads and makes the outline from them, once, before the
// window is shown (a window keeps the size it was made at). Eight threads
// are rows of 3, 2 and 3.
//
// A click on the lattice opens the processes window, one on the hot
// channel the dashboard's performance tab.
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
            line: Plant.overTemp ? Colours.displayAccent : undefined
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
    // readonly: the rig gives it figures of its own.)
    property var usage: Plant.monitor.coreUsage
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
        const ease = live && Pulse.running && Tokens.anim.normal > 0;
        before = ease ? levels : now;
        after = now;
        threadOf = who;
        since = Pulse.time;
        mix = ease ? 0 : 1;
        render();
    }
    // (unseen, nothing is taken: the sample of the moment it is seen again is)
    onUsageChanged: if (live)
        take()
    onLiveChanged: if (live)
        take()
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
    // the colour a figure is read in on a ground of `ground`: the glass's
    // label colour where that reads, else the stronger of its text colour
    // and the glass itself (a full pellet is a bright ground)
    function ink(ground: color): color {
        if (Colours.contrast(Colours.displayLabel, ground) >= 4.5)
            return Colours.displayLabel;
        return Colours.contrast(Colours.displayText, ground) >= Colours.contrast(Colours.display, ground) ? Colours.displayText : Colours.display;
    }

    // A pane of glass in a hexagon (`hex`, in the item's own px): set in
    // from it by half the web's width, lined, with a faint sheen down its
    // top facets as a display's glass has.
    component Pane: Shape {
        id: pane

        property var hex: []
        property color edge: Colours.displayEdge
        readonly property var inner: hex.length < 3 ? [] : Geom.inset(hex, Tokens.s(5))

        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillColor: Colours.display

            PathSvg {
                path: Geom.closed(pane.inner)
            }
        }
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: pane.inner[0]?.y ?? 0
                x2: 0
                y2: pane.inner[1]?.y ?? 1

                GradientStop {
                    position: 0
                    color: Colours.alpha(Colours.displayText, 0.07)
                }
                GradientStop {
                    position: 1
                    color: "transparent"
                }
            }

            PathSvg {
                path: Geom.closed(pane.inner.length < 6 ? [] : [pane.inner[5], pane.inner[0], pane.inner[1]])
            }
        }
        // (its line: the px just inside the glass's edge)
        ShapePath {
            fillColor: "transparent"
            strokeColor: pane.edge
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathSvg {
                path: Geom.closed(pane.hex.length < 3 ? [] : Geom.inset(pane.hex, Tokens.s(5) + 0.5))
            }
        }
    }

    // ---- the cells ----
    Repeater {
        model: widget.plan.cells.length

        Item {
            id: cell

            required property int index
            readonly property var at: widget.plan.cells[index]
            // (the last cells of a patch larger than the count hold no
            // thread: dark glass)
            readonly property bool fuelled: index < widget.plan.count
            readonly property real level: fuelled ? (widget.levels[index] ?? 0) : 0
            readonly property color tint: level >= Config.plant.loadWarn ? Colours.displayHazard : Colours.displayCoolant
            readonly property bool hottest: fuelled && index === widget.hot
            readonly property var hex: [Qt.point(width / 2, 0), Qt.point(width, height / 4), Qt.point(width, height * 3 / 4), Qt.point(width / 2, height), Qt.point(0, height * 3 / 4), Qt.point(0, height / 4)]
            // the pellet: the pane's own hexagon, smaller about the middle
            readonly property real grown: 0.3 + 0.6 * Math.sqrt(level)
            readonly property var pellet: glass.inner.map(p => Qt.point(width / 2 + (p.x - width / 2) * grown, height / 2 + (p.y - height / 2) * grown))

            // (across by the window's scale across and down by its scale
            // down, as the body is drawn: the web is the same width all round)
            x: (at.x - widget.plan.hw) * widget.unit
            y: (at.y - widget.plan.r) * widget.unitY
            width: widget.plan.hw * 2 * widget.unit
            height: widget.plan.r * 2 * widget.unitY

            Pane {
                id: glass

                anchors.fill: parent
                hex: cell.hex
                edge: widget.pointing === cell.index ? Colours.displayLabel : cell.hottest ? Colours.mix(Colours.displayEdge, Colours.displayHazard, 0.35 + 0.65 * cell.level) : Colours.displayEdge
            }
            Shape {
                visible: cell.fuelled
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: Colours.alpha(cell.tint, 0.12 + 0.6 * cell.level)
                    strokeColor: Colours.alpha(cell.tint, 0.3 + 0.7 * cell.level)
                    strokeWidth: 1
                    joinStyle: ShapePath.MiterJoin

                    PathSvg {
                        path: Geom.closed(cell.pellet)
                    }
                }
                // its glow: one wide faint stroke, inside the pellet
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: Colours.alpha(cell.tint, 0.04 + 0.1 * cell.level)
                    strokeWidth: Math.min(Tokens.s(8), cell.width * cell.grown / 5)
                    joinStyle: ShapePath.MiterJoin

                    PathSvg {
                        path: Geom.closed(cell.pellet.length < 3 ? [] : Geom.inset(cell.pellet, 0.5 + Math.min(Tokens.s(8), cell.width * cell.grown / 5) / 2))
                    }
                }
            }
            Txt {
                visible: cell.fuelled && widget.plan.numbered
                anchors.centerIn: parent
                text: String(cell.index).padStart(2, "0")
                color: widget.ink(Colours.mix(Colours.display, cell.tint, 0.12 + 0.6 * cell.level))
                font.pixelSize: Tokens.font.tiny
            }
        }
    }

    // ---- the hot channel ----
    // (its lines are named for the rig: hot, figure, factor)
    Item {
        id: channel

        readonly property color figure: Plant.overTemp ? Colours.displayAccent : widget.namedLoad >= Config.plant.loadWarn ? Colours.displayHazard : Colours.displayText
        // a line of it, by how far down from the middle it stands (design px)
        function down(n: real): real {
            return height / 2 + n * widget.unitY;
        }

        x: (widget.plan.channelAt.x - widget.channelHw) * widget.unit
        y: (widget.plan.channelAt.y - widget.channelR) * widget.unitY
        width: widget.channelHw * 2 * widget.unit
        height: widget.channelR * 2 * widget.unitY

        Pane {
            anchors.fill: parent
            hex: [Qt.point(width / 2, 0), Qt.point(width, height / 4), Qt.point(width, height * 3 / 4), Qt.point(width / 2, height), Qt.point(0, height * 3 / 4), Qt.point(0, height / 4)]
            edge: Plant.overTemp ? Colours.mix(Colours.displayEdge, Colours.displayAccent, 0.6) : Colours.displayEdge
        }
        // (only the hottest is the hot channel: a cell pointed at is a channel)
        Txt {
            objectName: "hot"
            visible: widget.pointing < 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: channel.down(-33) - height / 2
            text: "HOT"
            label: true
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            y: channel.down(-21) - height / 2
            text: "CHANNEL"
            label: true
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            objectName: "figure"
            anchors.horizontalCenter: parent.horizontalCenter
            y: channel.down(0) - height / 2
            width: widget.px(74)
            horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Tokens.font.tiny
            text: widget.threadName(widget.threadOf[widget.named] ?? widget.named) + " " + Math.round(widget.namedLoad * 100) + "%"
            color: channel.figure
            font.pixelSize: Tokens.font.body
            font.weight: Font.Bold
        }
        Txt {
            objectName: "factor"
            anchors.horizontalCenter: parent.horizontalCenter
            y: channel.down(21) - height / 2
            text: "Fq " + widget.factor.toFixed(2)
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.tiny
        }
    }
}
