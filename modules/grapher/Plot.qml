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

    // Maths.sheet()'s result, and a colour and a `hidden` for each line
    property var sheet: null
    property var colours: []
    property var hidden: []
    // the middle of the paper, in units, and pixels to the unit
    property real ox: 0
    property real oy: 0
    property real ppu: 0
    readonly property real homePpu: Math.max(8, width / 20)
    // the point read off a curve: {px, py, x, y, colour}
    property var trace: null

    signal moved

    function home(): void {
        ox = 0;
        oy = 0;
        ppu = homePpu;
        moved();
    }
    function zoom(factor: real, px: real, py: real): void {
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
    function tone(i: int): color {
        return colours[i] ?? Colours.displayText;
    }
    function label(v: real): string {
        return String(Number(v.toPrecision(10))).replace("-", "−");
    }

    onWidthChanged: if (ppu <= 0 && width > 0)
        ppu = homePpu
    onSheetChanged: canvas.requestPaint()
    onColoursChanged: canvas.requestPaint()
    onHiddenChanged: canvas.requestPaint()
    onOxChanged: canvas.requestPaint()
    onOyChanged: canvas.requestPaint()
    onPpuChanged: canvas.requestPaint()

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

            anchors.fill: parent

            function env(): var {
                return Object.create(root.sheet.env);
            }

            // y = f(x), or x = f(y) with the paper turned: one sample to
            // the pixel, the pen lifted where the function is undefined
            // or leaps the whole paper (an asymptote)
            function curve(ctx: var, line: var, colour: color): void {
                const upright = line.axis === "y";
                const n = Math.ceil(upright ? width : height);
                const span = upright ? height : width;
                const e = env();
                const strict = line.rel === "<" || line.rel === ">";
                const fill = line.rel !== "=";
                // the side an inequality shades: towards the far edge
                const far = (line.rel === "<" || line.rel === "≤") === upright ? span : 0;
                const pts = [];
                for (let i = 0; i <= n; i++) {
                    let v;
                    if (upright) {
                        e.x = root.toX(i);
                        v = line.fn(e);
                    } else {
                        e.y = root.toY(i);
                        v = line.fn(e);
                    }
                    if (typeof v !== "number" || isNaN(v)) {
                        pts.push(NaN);
                        continue;
                    }
                    const p = upright ? root.fromY(v) : root.fromX(v);
                    pts.push(Math.max(-1e4, Math.min(1e4, p)));
                }
                if (fill) {
                    ctx.fillStyle = Qt.alpha(colour, 0.16);
                    for (let i = 0; i <= n; i++) {
                        const p = pts[i];
                        if (isNaN(p))
                            continue;
                        const a = Math.max(0, Math.min(span, Math.min(p, far))), b = Math.max(0, Math.min(span, Math.max(p, far)));
                        if (b > a) {
                            if (upright)
                                ctx.fillRect(i, a, 1, b - a);
                            else
                                ctx.fillRect(a, i, b - a, 1);
                        }
                    }
                }
                ctx.strokeStyle = colour;
                ctx.lineWidth = Tokens.sf(2.2);
                ctx.setLineDash(strict ? [4, 3] : []);
                ctx.beginPath();
                let pen = false, last = 0;
                for (let i = 0; i <= n; i++) {
                    const p = pts[i];
                    if (isNaN(p)) {
                        pen = false;
                        continue;
                    }
                    if (pen && ((p < 0 && last > span) || (p > span && last < 0)))
                        pen = false;
                    if (upright) {
                        if (pen)
                            ctx.lineTo(i, p);
                        else
                            ctx.moveTo(i, p);
                    } else {
                        if (pen)
                            ctx.lineTo(p, i);
                        else
                            ctx.moveTo(p, i);
                    }
                    pen = true;
                    last = p;
                }
                ctx.stroke();
                ctx.setLineDash([]);
            }

            // F(x, y) = 0 by marching squares: F at the corners of a grid
            // of small cells, and in each cell a stroke between the edges
            // it changes sign across
            function implicit(ctx: var, line: var, colour: color): void {
                const cell = 5;
                const nx = Math.ceil(width / cell), ny = Math.ceil(height / cell);
                const e = env();
                const f = new Array((nx + 1) * (ny + 1));
                for (let j = 0; j <= ny; j++) {
                    e.y = root.toY(j * cell);
                    for (let i = 0; i <= nx; i++) {
                        e.x = root.toX(i * cell);
                        f[j * (nx + 1) + i] = line.fn(e);
                    }
                }
                if (line.rel !== "=") {
                    const below = line.rel === "<" || line.rel === "≤";
                    ctx.fillStyle = Qt.alpha(colour, 0.16);
                    for (let j = 0; j < ny; j++) {
                        let from = -1;
                        for (let i = 0; i <= nx; i++) {
                            const v = i < nx ? (f[j * (nx + 1) + i] + f[j * (nx + 1) + i + 1] + f[(j + 1) * (nx + 1) + i] + f[(j + 1) * (nx + 1) + i + 1]) / 4 : NaN;
                            const inside = below ? v < 0 : v > 0;
                            if (inside && from < 0)
                                from = i;
                            if (!inside && from >= 0) {
                                ctx.fillRect(from * cell, j * cell, (i - from) * cell, cell);
                                from = -1;
                            }
                        }
                    }
                }
                ctx.strokeStyle = colour;
                ctx.lineWidth = Tokens.sf(2.2);
                ctx.setLineDash(line.rel === "<" || line.rel === ">" ? [4, 3] : []);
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
                        const x = i * cell, y = j * cell;
                        const top = [x + cut(a, b) * cell, y], right = [x + cell, y + cut(b, c) * cell];
                        const bottom = [x + cut(d, c) * cell, y + cell], left = [x, y + cut(a, d) * cell];
                        const seg = (p, q) => {
                            ctx.moveTo(p[0], p[1]);
                            ctx.lineTo(q[0], q[1]);
                        };
                        switch (code) {
                        case 1: case 14: seg(left, top); break;
                        case 2: case 13: seg(top, right); break;
                        case 3: case 12: seg(left, right); break;
                        case 4: case 11: seg(right, bottom); break;
                        case 6: case 9: seg(top, bottom); break;
                        case 7: case 8: seg(left, bottom); break;
                        case 5: seg(left, top); seg(right, bottom); break;
                        case 10: seg(top, right); seg(left, bottom); break;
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
                const x0 = root.toX(0), x1 = root.toX(width), y0 = root.toY(height), y1 = root.toY(0);
                const rule = (step, colour) => {
                    ctx.strokeStyle = colour;
                    ctx.lineWidth = 1;
                    ctx.beginPath();
                    for (let k = Math.ceil(x0 / step); k * step <= x1; k++) {
                        const px = Math.round(root.fromX(k * step)) + 0.5;
                        ctx.moveTo(px, 0);
                        ctx.lineTo(px, height);
                    }
                    for (let k = Math.ceil(y0 / step); k * step <= y1; k++) {
                        const py = Math.round(root.fromY(k * step)) + 0.5;
                        ctx.moveTo(0, py);
                        ctx.lineTo(width, py);
                    }
                    ctx.stroke();
                };
                rule(minor, Qt.alpha(Colours.displayLabel, 0.1));
                rule(major, Qt.alpha(Colours.displayLabel, 0.26));
                // the axes
                const ax = Math.round(root.fromX(0)) + 0.5, ay = Math.round(root.fromY(0)) + 0.5;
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
                const ly = Math.max(4, Math.min(height - px - 4, ay + 4));
                for (let k = Math.ceil(x0 / major); k * major <= x1; k++) {
                    if (k === 0)
                        continue;
                    const s = root.label(k * major);
                    ctx.fillText(s, root.fromX(k * major) - ctx.measureText(s).width / 2, ly);
                }
                ctx.textBaseline = "middle";
                for (let k = Math.ceil(y0 / major); k * major <= y1; k++) {
                    if (k === 0)
                        continue;
                    const s = root.label(k * major), w = ctx.measureText(s).width;
                    ctx.fillText(s, Math.max(4, Math.min(width - w - 4, ax - w - 6)), root.fromY(k * major));
                }
                ctx.textBaseline = "top";
                if (ax > 0 && ax < width && ay > 0 && ay < height)
                    ctx.fillText("0", ax - ctx.measureText("0").width - 6, ay + 4);
            }

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                if (root.ppu <= 0 || width < 4 || height < 4)
                    return;
                ctx.lineJoin = "round";
                ctx.lineCap = "round";
                paper(ctx);
                const lines = root.sheet?.lines ?? [];
                for (let i = 0; i < lines.length; i++) {
                    const l = lines[i];
                    if (root.hidden[i] || (l.missing ?? []).length > 0)
                        continue;
                    const colour = root.tone(i);
                    try {
                        if (l.kind === "curve")
                            curve(ctx, l, colour);
                        else if (l.kind === "def" && l.param === "x")
                            curve(ctx, { axis: "y", rel: "=", fn: l.fn }, colour);
                        else if (l.kind === "implicit")
                            implicit(ctx, l, colour);
                    } catch (e) {
                        // a line that can't be worked out isn't drawn
                    }
                }
                // the points over the curves
                for (let i = 0; i < lines.length; i++) {
                    const l = lines[i];
                    if (l.kind !== "point" || root.hidden[i] || !l.value || !isFinite(l.value[0]) || !isFinite(l.value[1]))
                        continue;
                    const px = root.fromX(l.value[0]), py = root.fromY(l.value[1]);
                    ctx.fillStyle = root.tone(i);
                    ctx.beginPath();
                    ctx.arc(px, py, Tokens.sf(4.5), 0, Math.PI * 2);
                    ctx.fill();
                    ctx.font = Tokens.font.small + "px \"" + Tokens.font.mono + "\"";
                    ctx.textBaseline = "bottom";
                    ctx.fillText("(" + Maths.show(l.value[0]) + ", " + Maths.show(l.value[1]) + ")", px + 8, py - 6);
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
                    const plain = (l.kind === "curve" && l.axis === "y") || (l.kind === "def" && l.param === "x");
                    if (!plain || root.hidden[i] || (l.missing ?? []).length > 0)
                        continue;
                    let v = NaN;
                    try {
                        v = l.fn(e);
                    } catch (err) {}
                    const d = Math.abs(root.fromY(v) - my);
                    if (isFinite(v) && d < least) {
                        least = d;
                        best = { px: mx, py: root.fromY(v), x: e.x, y: v, colour: root.tone(i) };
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
            onDoubleClicked: root.home()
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
