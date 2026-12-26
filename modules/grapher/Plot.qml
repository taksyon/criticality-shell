// modules/grapher/Plot.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import "Maths.js" as Maths

// The graph paper: a grid that picks its own steps, the axes, and every
// line of the sheet that draws. Drag to move, the wheel (or a pinch) to
// zoom about the pointer, a double click to go home. Near a curve y = f(x)
// the pointer reads it off.
Item {
    id: root

    // Maths.sheet()'s result, and for each line how it is drawn:
    // {colour, hidden, width (0 thin, 1, 2 thick), dash (0 solid, 1
    // dashed, 2 dotted), from, to (the span of t or θ)}
    property var sheet: null
    property var looks: []
    // the middle of the paper, in units, and pixels to the unit
    property real ox: 0
    property real oy: 0
    property real ppu: 0
    readonly property real homePpu: Math.max(8, width / 20)
    // the point read off a curve: {px, py, x, y, colour}
    property var trace: null
    // while the paper is dragged or zoomed it is drawn coarser (a sample
    // every other pixel, wider cells for F(x, y) = 0), and finely again
    // once it comes to rest
    property bool busy: false

    signal moved

    function home(): void {
        ox = 0;
        oy = 0;
        ppu = homePpu;
        moved();
    }
    // the paper is moving: draw it coarse until it stops
    function stir(): void {
        busy = true;
        settle.restart();
    }
    function zoom(factor: real, px: real, py: real): void {
        stir();
        const next = Math.max(1e-4, Math.min(1e7, ppu * factor));
        const ux = toX(px), uy = toY(py);
        ppu = next;
        ox = ux - (px - width / 2) / ppu;
        oy = uy + (py - height / 2) / ppu;
        moved();
    }
    function toX(px: real): real {
        return ox + (px - width / 2) / ppu;
    }
    function toY(py: real): real {
        return oy - (py - height / 2) / ppu;
    }
    function fromX(x: real): real {
        return (x - ox) * ppu + width / 2;
    }
    function fromY(y: real): real {
        return (oy - y) * ppu + height / 2;
    }
    function label(v: real): string {
        return String(Number(v.toPrecision(10))).replace("-", "−");
    }
    function shown(i: int): bool {
        const l = sheet?.lines[i];
        return !!l && !(looks[i]?.hidden ?? false) && (l.missing ?? []).length === 0;
    }

    onWidthChanged: if (ppu <= 0 && width > 0)
        ppu = homePpu
    onSheetChanged: {
        canvas.memo = {};
        canvas.requestPaint();
    }
    onLooksChanged: canvas.requestPaint()
    onOxChanged: view()
    onOyChanged: view()
    onPpuChanged: view()

    // The paper has moved. A drawing takes longer than a frame on a busy
    // sheet, and a touchpad or a pinch sends far more moves than frames,
    // so while it moves the last drawing (which reaches past the window)
    // is shifted and scaled into place on the GPU, and drawn afresh only
    // when its margin runs out or it would blur; at rest every change is
    // drawn straight away.
    function view(): void {
        if (!busy || !canvas.covers())
            canvas.requestPaint();
    }

    Timer {
        id: settle

        interval: 140
        onTriggered: {
            root.busy = false;
            canvas.requestPaint();
        }
    }

    // the glass the paper is behind: dark in every scheme
    Rectangle {
        anchors.fill: parent
        color: Colours.display
        border.width: 1
        border.color: Colours.displayEdge
    }

    Item {
        anchors.fill: parent
        anchors.margins: 1
        clip: true

        Canvas {
            id: canvas

            // The bitmap reaches a little of the paper past each edge, so a
            // drag or a zoom can move it about on the GPU (its transform)
            // for a while before anything must be drawn afresh. QML's
            // Canvas paints on the CPU at every device pixel, too slow on
            // a big sheet to redraw each frame, but moving a finished
            // bitmap is nearly free. The margin is a trade: a quarter a side
            // drew 2.25 times the window's pixels on every fresh drawing and
            // stuttered; 12% still stuttered on a 2880x1800 panel; 8% a
            // side is about 1.35 times.
            readonly property real margin: 0.08
            // In motion the drawing is cheapened by sampling every other
            // pixel (see busy), not by a smaller bitmap: a Canvas does not
            // stretch a smaller canvasSize over the item, and resizing it
            // clears the surface.
            readonly property int padX: Math.round(root.width * margin)
            readonly property int padY: Math.round(root.height * margin)
            // how much margin must be left before a fresh drawing starts,
            // so it is begun a little before the edge would show rather
            // than once it has
            readonly property real lead: Math.min(padX, padY) * 0.35
            x: -padX
            y: -padY
            width: parent.width + 2 * padX
            height: parent.height + 2 * padY

            // the bitmap's own pixels from units, and back: the paper's,
            // moved by the margin
            function fx(x: real): real {
                return root.fromX(x) + padX;
            }
            function fy(y: real): real {
                return root.fromY(y) + padY;
            }
            function tx(px: real): real {
                return root.toX(px - padX);
            }
            function ty(py: real): real {
                return root.toY(py - padY);
            }
            // whether the bitmap, as it is moved now, still covers the
            // whole window, with the lead to spare, and isn't blown up past
            // sharpness
            function covers(): bool {
                if (drawnPpu <= 0)
                    return false;
                const g = grow;
                if (g > 1.6 || g < 0.55)
                    return false;
                const dx = Math.abs((drawnX - root.ox) * root.ppu), dy = Math.abs((root.oy - drawnY) * root.ppu);
                return width * g / 2 - dx >= root.width / 2 + lead && height * g / 2 - dy >= root.height / 2 + lead;
            }

            // the view the bitmap was last drawn at; until it is drawn again
            // it is moved to where that paper now lies
            property real drawnX: 0
            property real drawnY: 0
            property real drawnPpu: 0
            readonly property real grow: drawnPpu > 0 && root.ppu > 0 ? root.ppu / drawnPpu : 1

            transform: [
                Scale {
                    origin.x: canvas.width / 2
                    origin.y: canvas.height / 2
                    xScale: canvas.grow
                    yScale: canvas.grow
                },
                Translate {
                    x: canvas.drawnPpu > 0 ? (canvas.drawnX - root.ox) * root.ppu : 0
                    y: canvas.drawnPpu > 0 ? (root.oy - canvas.drawnY) * root.ppu : 0
                }
            ]

            function env(): var {
                return Object.create(root.sheet.env);
            }
            // the pen for a line: its weight and its dashes
            function pen(ctx: var, look: var, strict: bool): void {
                const w = Tokens.sf([1.2, 2.2, 4][look.width] ?? 2.2);
                ctx.strokeStyle = look.colour;
                ctx.lineWidth = w;
                ctx.setLineDash(strict || look.dash === 1 ? [7, 5] : look.dash === 2 ? [0.5, Math.max(4, w * 2.2)] : []);
            }
            // the kth of a value that may be a list (a family of curves)
            function kth(v: var, k: int): real {
                if (typeof v === "number")
                    return v;
                return Array.isArray(v) && typeof v[k] === "number" ? v[k] : NaN;
            }
            function count(values: var): int {
                let n = 1;
                for (const v of values)
                    if (Array.isArray(v))
                        n = Math.max(n, v.length);
                return Math.min(n, 60);
            }

            // What each line worked out to last time it was drawn, by its
            // index: a curve's values and F's grid are kept at points fixed
            // on the paper (whole multiples of a step in units), so a drag
            // works out only the strip that comes into view, and the fine
            // drawing once it stops only the points the coarse one skipped;
            // a trail's points don't move with the paper at all. Emptied
            // when the sheet changes.
            property var memo: ({})

            // y = f(x), or x = f(y) with the paper turned: a sample to the
            // pixel (every other while it moves), the pen lifted where the
            // function is undefined or leaps the whole paper (an asymptote)
            function curve(ctx: var, at: int, line: var, look: var): void {
                const upright = line.axis === "y";
                // samples a pixel apart, kept; drawn every step-th of them
                const step = root.busy ? 2 : 1;
                const du = 1 / root.ppu;
                const span = upright ? height : width;
                const lo = upright ? tx(0) : ty(height), hi = upright ? tx(width) : ty(0);
                const k0 = Math.floor(lo / du / step) * step, k1 = Math.ceil(hi / du / step) * step;
                const old = memo[at];
                const same = old && old.fn === line.fn && old.du === du;
                const kept = new Array(k1 - k0 + 1);
                if (same) {
                    const from = Math.max(k0, old.k0), to = Math.min(k1, old.k0 + old.kept.length - 1);
                    for (let k = from; k <= to; k++)
                        kept[k - k0] = old.kept[k - old.k0];
                }
                const e = env();
                const values = [];
                for (let k = k0; k <= k1; k += step) {
                    let v = kept[k - k0];
                    if (v === undefined) {
                        if (upright)
                            e.x = k * du;
                        else
                            e.y = k * du;
                        v = line.fn(e);
                        kept[k - k0] = v === undefined ? NaN : v;
                    }
                    values.push(v);
                }
                memo[at] = {
                    fn: line.fn,
                    du: du,
                    k0: k0,
                    kept: kept
                };
                const strict = line.rel === "<" || line.rel === ">";
                const fill = line.rel !== "=";
                // the side an inequality shades: towards the far edge
                const far = (line.rel === "<" || line.rel === "≤") === upright ? span : 0;
                const along = k => upright ? fx(k * du) : fy(k * du);
                const across = v => Math.max(-1e4, Math.min(1e4, upright ? fy(v) : fx(v)));
                const point = (q, p) => upright ? [q, p] : [p, q];
                const many = count(values);
                for (let m = 0; m < many; m++) {
                    const pts = values.map(v => {
                        const w = kth(v, m);
                        return isNaN(w) ? NaN : across(w);
                    });
                    if (fill) {
                        // the shading: for each stretch where the curve is,
                        // one shape from it to the far edge
                        ctx.fillStyle = Qt.alpha(look.colour, 0.16);
                        ctx.beginPath();
                        let open = -1;
                        for (let i = 0; i <= pts.length; i++) {
                            const p = i < pts.length ? pts[i] : NaN;
                            if (!isNaN(p)) {
                                const q = along(k0 + i * step), c = Math.max(0, Math.min(span, p));
                                if (open < 0) {
                                    const f = point(q, far);
                                    ctx.moveTo(f[0], f[1]);
                                    open = q;
                                }
                                const t = point(q, c);
                                ctx.lineTo(t[0], t[1]);
                            } else if (open >= 0) {
                                const f = point(along(k0 + (i - 1) * step), far);
                                ctx.lineTo(f[0], f[1]);
                                ctx.closePath();
                                open = -1;
                            }
                        }
                        ctx.fill();
                    }
                    pen(ctx, look, strict);
                    ctx.beginPath();
                    let down = false, last = 0;
                    for (let i = 0; i < pts.length; i++) {
                        const p = pts[i];
                        if (isNaN(p)) {
                            down = false;
                            continue;
                        }
                        if (down && ((p < 0 && last > span) || (p > span && last < 0)))
                            down = false;
                        const t = point(along(k0 + i * step), p);
                        if (down)
                            ctx.lineTo(t[0], t[1]);
                        else
                            ctx.moveTo(t[0], t[1]);
                        down = true;
                        last = p;
                    }
                    ctx.stroke();
                }
                ctx.setLineDash([]);
            }

            // a curve drawn by a letter of its own: (x(t), y(t)), or
            // r(θ) about the origin. `at(u)` gives [x, y], each perhaps a
            // list, or null where the curve isn't
            function trail(ctx: var, which: int, line: var, look: var, from: real, to: real, steps: int, at: var): void {
                if (!isFinite(from) || !isFinite(to) || from === to)
                    return;
                const old = memo[which];
                let got, many;
                if (old && old.line === line && old.from === from && old.to === to && old.steps === steps) {
                    got = old.got;
                    many = old.many;
                } else {
                    got = [];
                    const flat = [];
                    for (let i = 0; i <= steps; i++) {
                        const p = at(from + (to - from) * i / steps);
                        got.push(p);
                        if (p) {
                            flat.push(p[0]);
                            flat.push(p[1]);
                        }
                    }
                    many = count(flat);
                    memo[which] = {
                        line: line,
                        from: from,
                        to: to,
                        steps: steps,
                        got: got,
                        many: many
                    };
                }
                const reach = Math.max(width, height);
                pen(ctx, look, false);
                for (let k = 0; k < many; k++) {
                    ctx.beginPath();
                    let down = false, lx = 0, ly = 0;
                    for (let i = 0; i <= steps; i++) {
                        const p = got[i];
                        const x = p ? kth(p[0], k) : NaN, y = p ? kth(p[1], k) : NaN;
                        if (!isFinite(x) || !isFinite(y)) {
                            down = false;
                            continue;
                        }
                        const px = Math.max(-1e5, Math.min(1e5, fx(x))), py = Math.max(-1e5, Math.min(1e5, fy(y)));
                        // a leap across the paper from off it is a break
                        if (down && Math.abs(px - lx) + Math.abs(py - ly) > reach * 2)
                            down = false;
                        if (down)
                            ctx.lineTo(px, py);
                        else
                            ctx.moveTo(px, py);
                        down = true;
                        lx = px;
                        ly = py;
                    }
                    ctx.stroke();
                }
                ctx.setLineDash([]);
            }

            // F(x, y) = 0 by marching squares: F at the corners of a grid
            // of small cells, and in each cell a stroke between the edges
            // it changes sign across
            function implicit(ctx: var, at: int, line: var, look: var): void {
                // the grid's corners sit at whole multiples of du on the
                // paper, 5 px apart, and are kept; while the paper moves
                // every other one is used (cells of 10). c counts columns
                // from the left, r rows from the top
                const fine = 5, step = root.busy ? 2 : 1, cell = fine * step;
                const du = fine / root.ppu;
                const i0 = Math.floor(tx(0) / du / step) * step, jTop = Math.ceil(ty(0) / du / step) * step;
                const nx = Math.ceil((tx(width) / du - i0) / step), ny = Math.ceil((jTop - ty(height) / du) / step);
                const ox = fx(i0 * du), oy = fy(jTop * du);
                // the kept grid, at the fine spacing, over this view
                const W = nx * step + 1, H = ny * step + 1;
                // (and which of its corners are worked out)
                const kept = new Float64Array(W * H), done = new Uint8Array(W * H);
                const old = memo[at];
                if (old && old.fn === line.fn && old.du === du) {
                    const c0 = Math.max(0, old.i0 - i0), c1 = Math.min(W, old.i0 + old.W - i0);
                    for (let r = 0; c1 > c0 && r < H; r++) {
                        const wr = old.jTop - (jTop - r);
                        if (wr < 0 || wr >= old.H)
                            continue;
                        const from = wr * old.W + c0 + i0 - old.i0;
                        kept.set(old.kept.subarray(from, from + c1 - c0), r * W + c0);
                        done.set(old.done.subarray(from, from + c1 - c0), r * W + c0);
                    }
                }
                const e = env();
                const f = new Array((nx + 1) * (ny + 1));
                for (let r = 0; r <= ny; r++) {
                    e.y = (jTop - r * step) * du;
                    for (let c = 0; c <= nx; c++) {
                        const at2 = r * step * W + c * step;
                        let v = kept[at2];
                        if (!done[at2]) {
                            e.x = (i0 + c * step) * du;
                            const got = line.fn(e);
                            v = typeof got === "number" ? got : NaN;
                            kept[at2] = v;
                            done[at2] = 1;
                        }
                        f[r * (nx + 1) + c] = v;
                    }
                }
                memo[at] = {
                    fn: line.fn,
                    du: du,
                    i0: i0,
                    jTop: jTop,
                    W: W,
                    H: H,
                    kept: kept,
                    done: done
                };
                if (line.rel !== "=") {
                    const below = line.rel === "<" || line.rel === "≤";
                    ctx.fillStyle = Qt.alpha(look.colour, 0.16);
                    ctx.beginPath();
                    for (let j = 0; j < ny; j++) {
                        let from = -1;
                        for (let i = 0; i <= nx; i++) {
                            const v = i < nx ? (f[j * (nx + 1) + i] + f[j * (nx + 1) + i + 1] + f[(j + 1) * (nx + 1) + i] + f[(j + 1) * (nx + 1) + i + 1]) / 4 : NaN;
                            const inside = below ? v < 0 : v > 0;
                            if (inside && from < 0)
                                from = i;
                            if (!inside && from >= 0) {
                                ctx.rect(ox + from * cell, oy + j * cell, (i - from) * cell, cell);
                                from = -1;
                            }
                        }
                    }
                    ctx.fill();
                }
                pen(ctx, look, line.rel === "<" || line.rel === ">");
                ctx.beginPath();
                // where F crosses nought between two corners
                const cut = (a, b) => a / (a - b);
                for (let j = 0; j < ny; j++) {
                    for (let i = 0; i < nx; i++) {
                        const a = f[j * (nx + 1) + i], b = f[j * (nx + 1) + i + 1];
                        const c = f[(j + 1) * (nx + 1) + i + 1], d = f[(j + 1) * (nx + 1) + i];
                        if (!(isFinite(a) && isFinite(b) && isFinite(c) && isFinite(d)))
                            continue;
                        const code = (a > 0 ? 1 : 0) | (b > 0 ? 2 : 0) | (c > 0 ? 4 : 0) | (d > 0 ? 8 : 0);
                        if (code === 0 || code === 15)
                            continue;
                        // a leap from one infinity to the other is no root
                        const big = Math.max(Math.abs(a), Math.abs(b), Math.abs(c), Math.abs(d)), small = Math.min(Math.abs(a), Math.abs(b), Math.abs(c), Math.abs(d));
                        if (big > 1e6 * Math.max(1e-9, small) && big > 1e3)
                            continue;
                        const x = ox + i * cell, y = oy + j * cell;
                        const top = [x + cut(a, b) * cell, y], right = [x + cell, y + cut(b, c) * cell];
                        const bottom = [x + cut(d, c) * cell, y + cell], left = [x, y + cut(a, d) * cell];
                        const seg = (p, q) => {
                            ctx.moveTo(p[0], p[1]);
                            ctx.lineTo(q[0], q[1]);
                        };
                        switch (code) {
                        case 1:
                        case 14:
                            seg(left, top);
                            break;
                        case 2:
                        case 13:
                            seg(top, right);
                            break;
                        case 3:
                        case 12:
                            seg(left, right);
                            break;
                        case 4:
                        case 11:
                            seg(right, bottom);
                            break;
                        case 6:
                        case 9:
                            seg(top, bottom);
                            break;
                        case 7:
                        case 8:
                            seg(left, bottom);
                            break;
                        case 5:
                            seg(left, top);
                            seg(right, bottom);
                            break;
                        case 10:
                            seg(top, right);
                            seg(left, bottom);
                            break;
                        }
                    }
                }
                ctx.stroke();
                ctx.setLineDash([]);
            }

            function paper(ctx: var): void {
                const major = Maths.niceStep(Tokens.sf(84) / root.ppu);
                const mant = Math.round(major / Math.pow(10, Math.floor(Math.log(major) / Math.LN10 + 1e-9)));
                const minor = major / (mant === 2 ? 4 : 5);
                const x0 = tx(0), x1 = tx(width), y0 = ty(height), y1 = ty(0);
                const rule = (step, colour) => {
                    ctx.strokeStyle = colour;
                    ctx.lineWidth = 1;
                    ctx.beginPath();
                    for (let k = Math.ceil(x0 / step); k * step <= x1; k++) {
                        const px = Math.round(fx(k * step)) + 0.5;
                        ctx.moveTo(px, 0);
                        ctx.lineTo(px, height);
                    }
                    for (let k = Math.ceil(y0 / step); k * step <= y1; k++) {
                        const py = Math.round(fy(k * step)) + 0.5;
                        ctx.moveTo(0, py);
                        ctx.lineTo(width, py);
                    }
                    ctx.stroke();
                };
                rule(minor, Qt.alpha(Colours.displayLabel, 0.1));
                rule(major, Qt.alpha(Colours.displayLabel, 0.26));
                // the axes
                const ax = Math.round(fx(0)) + 0.5, ay = Math.round(fy(0)) + 0.5;
                ctx.strokeStyle = Colours.displayLabel;
                ctx.lineWidth = Tokens.sf(1.4);
                ctx.beginPath();
                ctx.moveTo(ax, 0);
                ctx.lineTo(ax, height);
                ctx.moveTo(0, ay);
                ctx.lineTo(width, ay);
                ctx.stroke();
                // the numbers along them, held on the paper when the axis
                // itself is off it
                const px = Tokens.font.tiny;
                ctx.font = px + "px \"" + Tokens.font.mono + "\"";
                ctx.fillStyle = Colours.displayLabel;
                ctx.textBaseline = "top";
                const ly = Math.max(padY + 4, Math.min(padY + root.height - px - 4, ay + 4));
                for (let k = Math.ceil(x0 / major); k * major <= x1; k++) {
                    if (k === 0)
                        continue;
                    const s = root.label(k * major);
                    ctx.fillText(s, fx(k * major) - ctx.measureText(s).width / 2, ly);
                }
                ctx.textBaseline = "middle";
                for (let k = Math.ceil(y0 / major); k * major <= y1; k++) {
                    if (k === 0)
                        continue;
                    const s = root.label(k * major), w = ctx.measureText(s).width;
                    ctx.fillText(s, Math.max(padX + 4, Math.min(padX + root.width - w - 4, ax - w - 6)), fy(k * major));
                }
                ctx.textBaseline = "top";
                if (ax > 0 && ax < width && ay > 0 && ay < height)
                    ctx.fillText("0", ax - ctx.measureText("0").width - 6, ay + 4);
            }

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                drawnX = root.ox;
                drawnY = root.oy;
                drawnPpu = root.ppu;
                if (root.ppu <= 0 || width < 4 || height < 4)
                    return;
                ctx.lineJoin = "round";
                ctx.lineCap = "round";
                paper(ctx);
                const lines = root.sheet?.lines ?? [];
                for (let i = 0; i < lines.length; i++) {
                    const l = lines[i], look = root.looks[i];
                    if (!look || !root.shown(i))
                        continue;
                    try {
                        if (l.kind === "curve") {
                            curve(ctx, i, l, look);
                        } else if (l.kind === "def" && l.params.length === 1 && l.params[0] === "x") {
                            curve(ctx, i, {
                                axis: "y",
                                rel: "=",
                                fn: l.fn
                            }, look);
                        } else if (l.kind === "implicit") {
                            implicit(ctx, i, l, look);
                        } else if (l.kind === "parametric") {
                            const e = env();
                            trail(ctx, i, l, look, look.from, look.to, 1500, t => {
                                e.t = t;
                                if (l.ok && isNaN(l.ok(e)))
                                    return null;
                                return [l.fx(e), l.fy(e)];
                            });
                        } else if (l.kind === "polar") {
                            const e = env();
                            trail(ctx, i, l, look, look.from, look.to, Math.min(6000, Math.max(1500, Math.round(Math.abs(look.to - look.from) * 120))), th => {
                                e["θ"] = th;
                                const r = l.fn(e), c = Math.cos(th), s = Math.sin(th);
                                return Array.isArray(r) ? [r.map(v => v * c), r.map(v => v * s)] : [r * c, r * s];
                            });
                        }
                    } catch (e) {
                        // a line that can't be worked out isn't drawn
                    }
                }
                // the points over the curves
                for (let i = 0; i < lines.length; i++) {
                    const l = lines[i], look = root.looks[i];
                    if (l.kind !== "point" || !look || !root.shown(i) || !Array.isArray(l.value))
                        continue;
                    ctx.fillStyle = look.colour;
                    const r = Tokens.sf([3.2, 4.5, 6.5][look.width] ?? 4.5);
                    for (const p of l.value) {
                        ctx.beginPath();
                        ctx.arc(fx(p[0]), fy(p[1]), r, 0, Math.PI * 2);
                        ctx.fill();
                    }
                    if (l.value.length === 1) {
                        const p = l.value[0];
                        ctx.font = Tokens.font.small + "px \"" + Tokens.font.mono + "\"";
                        ctx.textBaseline = "bottom";
                        ctx.fillText("(" + Maths.show(p[0]) + ", " + Maths.show(p[1]) + ")", fx(p[0]) + 8, fy(p[1]) - 6);
                    }
                }
            }
        }

        // the reading off a curve
        Rectangle {
            visible: root.trace !== null
            x: (root.trace?.px ?? 0) - width / 2
            y: (root.trace?.py ?? 0) - height / 2
            width: Tokens.s(10)
            height: width
            radius: width / 2
            color: root.trace?.colour ?? "transparent"
            border.width: 2
            border.color: Colours.display
        }
        Rectangle {
            visible: root.trace !== null
            x: Math.max(4, Math.min(root.width - width - 6, (root.trace?.px ?? 0) + Tokens.s(10)))
            y: Math.max(4, (root.trace?.py ?? 0) - height - Tokens.s(8))
            width: reading.implicitWidth + Tokens.s(12)
            height: reading.implicitHeight + Tokens.s(6)
            color: Colours.display
            border.width: 1
            border.color: root.trace?.colour ?? Colours.displayEdge

            Txt {
                id: reading

                anchors.centerIn: parent
                text: root.trace ? "(" + Maths.show(root.trace.x) + ", " + Maths.show(root.trace.y) + ")" : ""
                color: Colours.displayText
                font.pixelSize: Tokens.font.small
            }
        }

        MouseArea {
            id: mouse

            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.CrossCursor

            property real lastX: 0
            property real lastY: 0

            function read(mx: real, my: real): void {
                const lines = root.sheet?.lines ?? [];
                let best = null, least = Tokens.s(16);
                const e = Object.create(root.sheet?.env ?? {});
                e.x = root.toX(mx);
                for (let i = 0; i < lines.length; i++) {
                    const l = lines[i];
                    const plain = (l.kind === "curve" && l.axis === "y") || (l.kind === "def" && l.params.length === 1 && l.params[0] === "x");
                    if (!plain || !root.shown(i))
                        continue;
                    let got = NaN;
                    try {
                        got = l.fn(e);
                    } catch (err) {}
                    // each of a family, if the line is one
                    for (const v of Array.isArray(got) ? got : [got]) {
                        const d = Math.abs(root.fromY(v) - my);
                        if (typeof v === "number" && isFinite(v) && d < least) {
                            least = d;
                            best = {
                                px: mx,
                                py: root.fromY(v),
                                x: e.x,
                                y: v,
                                colour: root.looks[i]?.colour ?? Colours.displayText
                            };
                        }
                    }
                }
                root.trace = best;
            }

            onPressed: event => {
                lastX = event.x;
                lastY = event.y;
                root.trace = null;
            }
            onPositionChanged: event => {
                if (pressed) {
                    root.stir();
                    root.ox -= (event.x - lastX) / root.ppu;
                    root.oy += (event.y - lastY) / root.ppu;
                    lastX = event.x;
                    lastY = event.y;
                    root.moved();
                } else {
                    read(event.x, event.y);
                }
            }
            onExited: root.trace = null
            onDoubleClicked: {
                Sounds.play("reset");
                root.home();
            }
            onWheel: event => {
                const turn = event.angleDelta.y / 120;
                if (turn !== 0)
                    root.zoom(Math.pow(1.18, turn), event.x, event.y);
                root.trace = null;
            }
        }

        PinchHandler {
            target: null
            onScaleChanged: delta => root.zoom(delta, centroid.position.x, centroid.position.y)
        }
    }
}
