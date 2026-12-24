// modules/drawers/Frame.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// The screen border: solid black outside an inner rectangle with its corners
// cut at 45° (border.rounding is the cut), a hairline along the inner edge
// and, optionally, the corner brackets with a red pip from the GRUB /
// Plymouth screens. The bar has a pocket cut in it (`pocket`): its edge
// angles in and back out (`pocketRun`), in two steps with a ledge between
// (`pocketStep`), with a fainter lip line inside the bar following it
// (`pocketLip`) and, up a side, a vent grille across its floor
// (`pocketGrille`), or in the bar beside it where the active window's
// legend stands on the floor (`pocketGrilleBeside`). Along the top or
// bottom it reaches the frame, where a drawer comes out of it.
Item {
    id: root

    property real leftEdge: Tokens.s(8)
    property real thickness: Tokens.s(8)
    // any edge is the bar's when it stands there (bar.side)
    property real rightEdge: thickness
    property real topEdge: thickness
    property real bottomEdge: thickness
    property real rounding: Tokens.border.rounding
    property color colour: Colours.frame

    readonly property rect inner: Qt.rect(leftEdge, topEdge, width - leftEdge - rightEdge, height - topEdge - bottomEdge)
    readonly property real cut: Math.min(rounding, inner.width / 2, inner.height / 2)

    // The bar's pocket: in the edge it stands on ("top", "bottom", "left",
    // "right", or "" for none), its mouth from `pocketFrom` to `pocketTo`
    // along the bar's inner edge, `pocketDepth` deep (as far as the frame
    // at the most).
    property string pocket: ""
    property real pocketFrom: 0
    property real pocketTo: 0
    property real pocketDepth: 0
    // its depth with nothing closing it over (unset: as deep as it is).
    // The vent beside the cut is laid out by this one: it lies in the bar,
    // not in the cut, and stays where it is while the pocket closes over
    // under one of the bar's panels.
    property real pocketDepthAtRest: -1
    // the least floor it keeps: a short mouth makes a shallower pocket
    property real pocketFloorMin: 2
    // how far each side runs along the edge for each pixel of depth: 1 is
    // a 45° slant, 0 a wall square to the edge (cot of the slant's angle)
    property real pocketRun: 1
    // each side breaks halfway down for a ledge this long, parallel to the
    // edge (0: one straight slant). Never longer than the pocket is deep, so
    // a pocket closing over flattens smoothly; shorter where the mouth is
    // too narrow for it.
    property real pocketStep: 0
    // a second, fainter hairline this far inside the bar, along the cut and
    // a little past it on either side (0: none). It goes no deeper than the
    // bar does.
    property real pocketLip: 0
    // vent slots across the pocket's floor (for a pocket no drawer comes
    // out of)
    property bool pocketGrille: false
    // the vent in the bar beside the cut instead, alongside the floor,
    // between the lip and the screen's edge, where something else stands
    // on the floor (the active window's legend up a wide bar)
    property bool pocketGrilleBeside: false

    // the pocket's measures along the inner edge: its mouth (from, to),
    // depth, the depth of the first step, the ledge, how far the bar
    // reaches in from the frame there, and whether there is one at all
    readonly property var pocketGeom: pocketGeomAt(pocketDepth)
    readonly property var pocketGeomAtRest: pocketDepthAtRest < 0 ? pocketGeom : pocketGeomAt(pocketDepthAtRest)

    function pocketGeomAt(depth: real): var {
        const upright = pocket === "left" || pocket === "right";
        const lo = (upright ? inner.y : inner.x) + cut;
        const hi = (upright ? inner.y + inner.height : inner.x + inner.width) - cut;
        const from = Math.max(pocketFrom, lo);
        const to = Math.min(pocketTo, hi);
        const run = Math.max(0, pocketRun);
        const room = to - from - pocketFloorMin;
        const d = run > 0.001 ? Math.min(depth, room / (2 * run)) : depth;
        const ledge = Math.max(0, Math.min(pocketStep, d, (room - 2 * d * run) / 2));
        const bar = pocket === "left" ? leftEdge : pocket === "right" ? rightEdge : pocket === "top" ? topEdge : bottomEdge;
        return {
            on: pocket !== "" && d > 0.5 && room > 0,
            from: from,
            to: to,
            run: run,
            depth: d,
            step: d / 2,
            ledge: ledge,
            reach: bar - thickness
        };
    }

    readonly property var innerPath: outline(inner.x, inner.y, inner.width, inner.height, 0)
    readonly property var edgePath: outline(inner.x - 0.5, inner.y - 0.5, inner.width + 1, inner.height + 1, 0.5)

    // The pocket's side profile, `k` out from the inner edge, as [along the
    // edge, depth past it] pairs from its mouth's start to its end: down a
    // slant, along the ledge, down the second slant, across the floor and
    // back up the other side. Moved out by k, each side's slants and ledge
    // shift along the edge together (`slant`), so they stay parallel to
    // the ones at k = 0.
    function pocketProfile(k: real): var {
        const g = pocketGeom;
        const slant = k * (Math.sqrt(1 + g.run * g.run) - g.run);
        const e1 = g.step * g.run;
        const e2 = (g.depth - g.step) * g.run;
        const pts = [[g.from - slant, 0]];
        if (g.ledge > 0)
            pts.push([g.from + e1 - slant, g.step], [g.from + e1 + g.ledge - slant, g.step]);
        pts.push([g.from + e1 + g.ledge + e2 - slant, g.depth], [g.to - e1 - g.ledge - e2 + slant, g.depth]);
        if (g.ledge > 0)
            pts.push([g.to - e1 - g.ledge + slant, g.step], [g.to - e1 + slant, g.step]);
        pts.push([g.to + slant, 0]);
        return pts;
    }

    // [along, depth] in the pocket's edge of the rectangle (x, y, w, h) as
    // a point on screen, depth running into the bar
    function pocketPoint(x: real, y: real, w: real, h: real, along: real, depth: real): point {
        switch (pocket) {
        case "top":
            return Qt.point(along, y - depth);
        case "bottom":
            return Qt.point(along, y + h + depth);
        case "left":
            return Qt.point(x - depth, along);
        default:
            return Qt.point(x + w + depth, along);
        }
    }

    // the inner edge round (x, y, w, h), with the corners cut and the
    // pocket in it; `k` is how far that is out from the edge itself (the
    // hairline's half width: the pocket's sides move out with it too)
    function outline(x: real, y: real, w: real, h: real, k: real): var {
        const c = Math.min(cut, w / 2, h / 2);
        const pts = [];
        const add = (px, py) => pts.push(Qt.point(px, py));
        const at = pocketGeom.on ? pocket : "";
        // clockwise: the bottom and left run against the profile's order
        const notch = backwards => {
            const prof = pocketProfile(k);
            if (backwards)
                prof.reverse();
            for (const [a, d] of prof)
                pts.push(pocketPoint(x, y, w, h, a, d));
        };
        add(x + c, y);
        if (at === "top")
            notch(false);
        add(x + w - c, y);
        add(x + w, y + c);
        if (at === "right")
            notch(false);
        add(x + w, y + h - c);
        add(x + w - c, y + h);
        if (at === "bottom")
            notch(true);
        add(x + c, y + h);
        add(x, y + h - c);
        if (at === "left")
            notch(true);
        add(x, y + c);
        add(x + c, y);
        return pts;
    }

    // The lip: the pocket's profile `pocketLip` into the bar, running on
    // along the edge a little past the mouth. Where the pocket reaches the
    // frame (along the top or bottom) the lip would run into the frame
    // across the floor: it stops at the bar's far side instead, in two
    // pieces.
    readonly property var lipLines: {
        const g = pocketGeom;
        const k = pocketLip;
        if (!g.on || k <= 0)
            return [];
        const r = inner;
        // depths from the lip's own edge, k into the bar
        const prof = pocketProfile(k);
        const tail = Math.max(k * 2, Tokens.s(14));
        prof.unshift([prof[0][0] - tail, 0]);
        prof.push([prof[prof.length - 1][0] + tail, 0]);
        const lim = g.reach - k;
        const lines = [];
        let cur = [];
        const put = (a, d) => cur.push(pocketPoint(r.x, r.y, r.width, r.height, a, d + k));
        for (let i = 0; i < prof.length; i++) {
            const [a, d] = prof[i];
            if (i > 0) {
                const [pa, pd] = prof[i - 1];
                // crossing the limit: cut the segment there
                if ((pd <= lim) !== (d <= lim)) {
                    const u = (lim - pd) / (d - pd);
                    put(pa + (a - pa) * u, lim);
                    if (d > lim) {
                        if (cur.length > 1)
                            lines.push(cur);
                        cur = [];
                    }
                }
            }
            if (d <= lim)
                put(a, d);
        }
        if (cur.length > 1)
            lines.push(cur);
        return lines;
    }

    // The grille: slots across the pocket's floor, from the mouth's side
    // to the floor, inset from its walls, at a steady pitch centred on it.
    // Beside the cut (`pocketGrilleBeside`) the same slots, as long and
    // as far along, lie in the bar instead, centred between the lip and
    // the screen's edge (shorter if the bar is too narrow for them).
    readonly property var grilleLines: {
        const g = pocketGrilleBeside ? pocketGeomAtRest : pocketGeom;
        if (!pocketGrille || !g.on)
            return [];
        const inset = Tokens.s(6);
        const pitch = Tokens.s(10);
        const e = g.depth * g.run + g.ledge;
        const lo = g.from + e + inset;
        const hi = g.to - e - inset;
        if (g.depth < inset * 3 || hi - lo < pitch)
            return [];
        let near = inset;
        let far = g.depth - inset;
        if (pocketGrilleBeside) {
            // depths past the inner edge: the lip, then the bar out to the
            // screen's edge (the frame is the bar's there)
            const from = g.depth + Math.max(0, pocketLip) + inset;
            const to = g.reach + thickness - inset;
            const half = Math.min(far - near, to - from) / 2;
            if (half * 2 < inset)
                return [];
            const mid = (from + to) / 2;
            near = mid - half;
            far = mid + half;
        }
        const n = Math.floor((hi - lo) / pitch) + 1;
        const start = (lo + hi - (n - 1) * pitch) / 2;
        const r = inner;
        const lines = [];
        for (let i = 0; i < n; i++) {
            const a = Math.round(start + i * pitch) + 0.5;
            lines.push([pocketPoint(r.x, r.y, r.width, r.height, a, near), pocketPoint(r.x, r.y, r.width, r.height, a, far)]);
        }
        return lines;
    }

    // The drawers' visible windows (their hitboxes): the hairline stops
    // where one crosses it, so a plate joins the frame without a line
    // through it. Covering the line with a strip of frame colour only works
    // while the frame is opaque; a see-through one (appearance.transparency)
    // shows it through the strip. (Each is placed in its own drawer, which
    // may stand in from the edge, under a bar: mapped here. Its drawer
    // moves only with the bar, which moves the edge as well.)
    property list<Item> openings
    readonly property var holes: {
        const out = [];
        for (const o of openings) {
            if (!o.visible || o.width <= 0 || o.height <= 0)
                continue;
            const at = o.parent.mapToItem(root, o.x, o.y);
            out.push(Qt.rect(at.x, at.y, o.width, o.height));
        }
        return out;
    }
    readonly property var edgeLines: cutPath(edgePath, holes)
    readonly property var lipCut: {
        const out = [];
        for (const l of lipLines)
            out.push(...cutPath(l, holes));
        return out;
    }

    // `path` split into polylines that skip the stretches of its straight
    // (horizontal or vertical) edges that lie inside one of `holes`
    function cutPath(path: var, holes: var): var {
        if (holes.length === 0 || path.length < 2)
            return [path];
        const lines = [];
        let cur = [path[0]];
        const flush = () => {
            if (cur.length > 1)
                lines.push(cur);
        };
        for (let i = 1; i < path.length; i++) {
            const a = path[i - 1];
            const b = path[i];
            const flat = a.y === b.y;
            const upright = a.x === b.x;
            const gaps = [];
            if (flat !== upright) {
                // the hairline is 1px wide, centred on the path
                for (const r of holes) {
                    const across = flat ? a.y : a.x;
                    const lo = flat ? r.y : r.x;
                    const hi = lo + (flat ? r.height : r.width);
                    if (across + 0.5 <= lo || across - 0.5 >= hi)
                        continue;
                    const from = flat ? a.x : a.y;
                    const span = (flat ? b.x : b.y) - from;
                    const s = flat ? r.x : r.y;
                    const e = s + (flat ? r.width : r.height);
                    const u = (s - from) / span;
                    const v = (e - from) / span;
                    const u1 = Math.max(0, Math.min(u, v));
                    const u2 = Math.min(1, Math.max(u, v));
                    if (u2 > u1)
                        gaps.push([u1, u2]);
                }
                gaps.sort((p, q) => p[0] - q[0]);
            }
            const at = u => Qt.point(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u);
            let reached = 0;
            for (const g of gaps) {
                if (g[1] <= reached)
                    continue;
                if (g[0] > reached)
                    cur.push(at(g[0]));
                flush();
                reached = g[1];
                cur = [at(reached)];
            }
            if (reached < 1)
                cur.push(b);
        }
        flush();
        return lines;
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.colour
            fillRule: ShapePath.OddEvenFill
            strokeWidth: -1

            PathRectangle {
                x: 0
                y: 0
                width: root.width
                height: root.height
            }
            PathPolyline {
                path: root.innerPath
            }
        }

        // hairline on the inner edge, broken where a plate is out
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.edge
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathMultiline {
                paths: root.edgeLines
            }
        }

        // the pocket's lip, fainter, broken where a plate is out too
        ShapePath {
            fillColor: "transparent"
            strokeColor: Qt.alpha(Colours.edge, 0.55)
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathMultiline {
                paths: root.lipCut
            }
        }

        // the vent grille across the pocket's floor
        ShapePath {
            fillColor: "transparent"
            strokeColor: Qt.alpha(Colours.edge, 0.4)
            strokeWidth: Math.max(1, Tokens.s(2))
            capStyle: ShapePath.FlatCap

            PathMultiline {
                paths: root.grilleLines
            }
        }
    }

    // corner brackets, just inside the screen area
    Repeater {
        model: Config.border.brackets ? 4 : 0

        Item {
            id: bracket

            required property int index
            readonly property bool onRight: index === 1 || index === 2
            readonly property bool onBottom: index >= 2
            readonly property real inset: Tokens.s(6) + root.rounding * 0.3
            readonly property real arm: Tokens.s(22)

            x: onRight ? root.inner.x + root.inner.width - inset - arm : root.inner.x + inset
            y: onBottom ? root.inner.y + root.inner.height - inset - arm : root.inner.y + inset
            width: arm
            height: arm

            Rectangle {
                y: bracket.onBottom ? parent.height - height : 0
                width: parent.width
                height: 1.5
                color: Colours.edgeStrong
            }
            Rectangle {
                x: bracket.onRight ? parent.width - width : 0
                width: 1.5
                height: parent.height
                color: Colours.edgeStrong
            }
            // the red pip sits in the corner
            Rectangle {
                x: bracket.onRight ? parent.width - width + 1 : -1
                y: bracket.onBottom ? parent.height - height + 1 : -1
                width: Tokens.s(4)
                height: Tokens.s(4)
                color: Colours.accent
            }
        }
    }
}
