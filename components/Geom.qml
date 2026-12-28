// components/Geom.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// Polygon geometry for the shell's machined shapes: cut-corner boxes, and
// the drawer plates that come out of the frame. Everything is straight lines
// and 45° cuts; nothing in the control room is rounded.
Singleton {
    id: root

    // A box with its corners cut off: tl, tr, br, bl are the cut sizes.
    function box(w: real, h: real, tl: real, tr: real, br: real, bl: real): var {
        const pts = [];
        const add = (x, y) => pts.push(Qt.point(x, y));
        add(tl, 0);
        add(w - tr, 0);
        if (tr > 0)
            add(w, tr);
        add(w, h - br);
        if (br > 0)
            add(w - br, h);
        add(bl, h);
        if (bl > 0)
            add(0, h - bl);
        add(0, tl);
        if (tl > 0)
            add(tl, 0);
        return pts;
    }

    // A hexagon (pointy side up) of radius r round (cx, cy), closed.
    function hex(cx: real, cy: real, r: real): var {
        const pts = [];
        for (let i = 0; i <= 6; i++) {
            const a = Math.PI / 180 * (60 * i - 90);
            pts.push(Qt.point(cx + r * Math.cos(a), cy + r * Math.sin(a)));
        }
        return pts;
    }

    // Offset a closed polygon (no repeated end point) inwards by d: each edge
    // moves along its inward normal, and neighbouring edges meet again.
    function inset(pts: var, d: real): var {
        const n = pts.length;
        let area = 0;
        for (let i = 0; i < n; i++) {
            const p = pts[i], q = pts[(i + 1) % n];
            area += p.x * q.y - q.x * p.y;
        }
        const sign = area > 0 ? 1 : -1;
        const lines = [];
        for (let i = 0; i < n; i++) {
            const p = pts[i], q = pts[(i + 1) % n];
            const dx = q.x - p.x, dy = q.y - p.y;
            const len = Math.hypot(dx, dy) || 1;
            const nx = -dy / len * sign, ny = dx / len * sign;
            lines.push({
                x: p.x + nx * d,
                y: p.y + ny * d,
                dx: dx,
                dy: dy
            });
        }
        const out = [];
        for (let i = 0; i < n; i++) {
            const a = lines[(i + n - 1) % n], b = lines[i];
            const cross = a.dx * b.dy - a.dy * b.dx;
            if (Math.abs(cross) < 1e-9) {
                out.push(Qt.point(b.x, b.y));
                continue;
            }
            const t = ((b.x - a.x) * b.dy - (b.y - a.y) * b.dx) / cross;
            out.push(Qt.point(a.x + a.dx * t, a.y + a.dy * t));
        }
        return out;
    }

    // The parts of a tray's edge outside the plate it slides out of. `chain`
    // is its points from the plate's side out and back, without the closing
    // edge, which is under the plate; `past(p)` is how far a point is past
    // that side. A tray half out can cross it more than once (at its notch),
    // so the parts come back in order, each from the side and back to it.
    function runs(chain: var, past: var): var {
        const parts = [];
        let run = null;
        for (let i = 0; i < chain.length; i++) {
            const p = chain[i], d = past(p);
            if (i > 0) {
                const q = chain[i - 1], e = past(q);
                if ((e > 0) !== (d > 0)) {
                    const t = e / (e - d);
                    const x = Qt.point(q.x + (p.x - q.x) * t, q.y + (p.y - q.y) * t);
                    if (run) {
                        run.push(x);
                        parts.push(run);
                        run = null;
                    } else {
                        run = [x];
                    }
                }
            }
            if (d > 0) {
                if (!run)
                    run = [];
                run.push(p);
            }
        }
        if (run)
            parts.push(run);
        return parts;
    }

    // A cut-corner plate and the trays out of its sides as one polygon,
    // clockwise from its top left corner: the plate's box and `cuts` ({tl,
    // tr, br, bl}), and the edge of the tray on each side (`runs`' chain,
    // in the plate's px; [] for none). null where a tray doesn't meet the
    // plate along the straight part of its side. `over` and `under` are what
    // stands out of the middle of its top and its foot, the points of each
    // clockwise too (a tablet's bar and chin, components/Slate.qml).
    function joined(px: real, py: real, pw: real, ph: real, cuts: var, right: var, left: var, over: var, under: var): var {
        const tl = cuts.tl, tr = cuts.tr, br = cuts.br, bl = cuts.bl;
        const rights = runs(right, p => p.x - (px + pw));
        const lefts = runs(left, p => px - p.x);
        const onSide = (parts, from, to) => parts.every(r => r[0].y >= from && r[r.length - 1].y <= to && r[r.length - 1].y >= from && r[0].y <= to);
        if (!onSide(rights, py + tr, py + ph - br) || !onSide(lefts, py + tl, py + ph - bl))
            return null;
        const pts = [];
        const add = (x, y) => pts.push(Qt.point(x, y));
        if (tl > 0)
            add(px, py + tl);
        add(px + tl, py);
        pts.push(...(over ?? []));
        add(px + pw - tr, py);
        if (tr > 0)
            add(px + pw, py + tr);
        for (const r of rights)
            pts.push(...r);
        add(px + pw, py + ph - br);
        if (br > 0)
            add(px + pw - br, py + ph);
        pts.push(...(under ?? []));
        add(px + bl, py + ph);
        if (bl > 0)
            add(px, py + ph - bl);
        // up the left side: that tray's parts the other way
        for (const r of lefts.slice().reverse())
            pts.push(...r.slice().reverse());
        return pts;
    }

    // A drawer plate hanging off the frame.
    //
    // Worked out along the frame edge (a) and out from it (o), then laid on
    // the screen: edge "left" puts a down the screen and o rightwards, edge
    // "top" puts a rightwards and o down. The body is `along` x `out`; angled
    // gussets of size `gusset` brace it into the frame at both ends, so the
    // whole plate is `along + 2 * gusset` long.
    //
    //   opts: gusset, cutStart (stepped double chamfer on the far corner at
    //   the start), cutEnd (plain chamfer at the end), notchAt (0..1, where
    //   a keyed notch sits along the outer edge), bevel (inset of the inner
    //   line), corner (the plate sits in the frame's corner: its start
    //   side lies along the adjoining frame edge, with no gusset there and
    //   no far-corner cut; a gusset braces the outer edge into that frame
    //   instead, so the plate reaches `out + gusset` along it and is
    //   `along + gusset` long)
    //
    // Returns polylines in item coordinates: outline (closed, for the fill),
    // hairline (round the outside, not along the frame), bevel, facets (with
    // opts.relief: the chamfer between the two, by how each faces the light),
    // rim (with opts.bezel: the band between them in one piece, from the
    // frame round to the frame again; closed, not for a corner),
    // stripe (an
    // accent mark on the outer edge), key (a mark under the notch) and bolts
    // (hexagon outlines).
    //
    // What is given is in px as drawn; the plate's own details (the notch,
    // the stripe, the bolts) are at the UI scale, read here, so a binding
    // on plate() follows Tokens.ui.
    function plate(edge: string, along: real, out: real, opts: var): var {
        const px = n => Tokens.s(n);
        const g = opts.gusset ?? px(12);
        const fit = Math.max(0, Math.min(along, out) - g - px(4));
        const cA = Math.min(opts.cutStart ?? px(22), fit);
        const cB = Math.min(opts.cutEnd ?? px(10), fit);
        const land = cA > px(8) ? px(4) : 0;
        const bevel = opts.bevel ?? px(5);

        const corner = !!opts.corner;
        // where the body starts along the edge
        const s = corner ? 0 : g;

        const P = [];
        const add = (a, o) => P.push([a, o]);

        add(0, 0);
        if (corner) {
            // along the adjoining frame, then its gusset back to the outer edge
            add(0, out + g);
            add(g, out);
        } else {
            add(g, g);
            // start side, then the stepped double chamfer
            add(g, out - cA);
            if (land > 0) {
                add(g + cA / 2, out - cA / 2);
                add(g + cA / 2 + land, out - cA / 2);
            }
            add(g + cA + land, out);
        }

        // outer edge, with a keyed notch if there's room
        const outerFrom = corner ? g : g + cA + land, outerTo = s + along - cB;
        const nl = px(44), nd = px(5), clear = px(28);
        const nAt = outerFrom + (outerTo - outerFrom) * (opts.notchAt ?? 0.66) - nl / 2;
        const hasNotch = nAt - outerFrom > clear && outerTo - (nAt + nl) > clear;
        if (hasNotch) {
            add(nAt, out);
            add(nAt + nd, out - nd);
            add(nAt + nl - nd, out - nd);
            add(nAt + nl, out);
        }
        add(outerTo, out);
        add(s + along, out - cB);
        // end side, then its gusset back into the frame
        add(s + along, g);
        add(s + along + g, 0);

        const map = p => edge === "left" ? Qt.point(p[1], p[0]) : Qt.point(p[0], p[1]);

        // the body without its gussets, for the bevel line
        const body = (corner ? [[0, 0], [0, out]].concat(P.slice(3, P.length - 2)) : [[g, 0]].concat(P.slice(2, P.length - 2))).concat([[s + along, 0]]).map(map);
        const inner = inset(body, bevel);

        // relief: the band between the body's edge and that line as a
        // chamfer, one facet to an edge, sorted by how it faces a light up
        // and to the left: [lit, level, shaded] lists of closed quads. (Not
        // the edge along the frame.)
        const facets = [[], [], []];
        if (opts.relief) {
            let area = 0;
            for (let i = 0; i < body.length; i++) {
                const p = body[i], q = body[(i + 1) % body.length];
                area += p.x * q.y - q.x * p.y;
            }
            const sign = area > 0 ? 1 : -1;
            for (let i = 0; i < body.length; i++) {
                const j = (i + 1) % body.length;
                const p = body[i], q = body[j];
                const onFrame = edge === "left" ? (p.x === 0 && q.x === 0) : (p.y === 0 && q.y === 0);
                if (onFrame)
                    continue;
                const len = Math.hypot(q.x - p.x, q.y - p.y) || 1;
                // the edge's outward normal, against the light's direction
                const ox = (q.y - p.y) / len * sign, oy = -(q.x - p.x) / len * sign;
                const facing = ox * -0.55 + oy * -0.83;
                facets[facing > 0.25 ? 0 : facing > -0.6 ? 1 : 2].push([p, q, inner[j], inner[i], p]);
            }
        }
        // drop the closing edge, which would run along the frame (and in a
        // corner the first one, along the other frame)
        let bevelLine = corner ? inner.slice(1) : inner.slice(0);

        // bezel: that band in one piece, and the line inside it, both
        // carried on into the frame
        let rim = [];
        if (opts.bezel && !corner) {
            const home = p => edge === "left" ? Qt.point(0, p.y) : Qt.point(p.x, 0);
            bevelLine = [home(inner[0])].concat(inner, [home(inner[inner.length - 1])]);
            rim = body.concat(bevelLine.slice().reverse(), [body[0]]);
        }

        // the stripe is px(3) wide (MachinedPlate), and lies just inside the edge
        const stripeFrom = outerFrom + px(6), stripeAt = out - px(3) / 2;
        const stripe = [[stripeFrom, stripeAt], [stripeFrom + Math.min(px(34), (outerTo - outerFrom) * 0.25), stripeAt]].map(map);
        const key = hasNotch ? [[nAt + nd + px(3), out - nd - px(3)], [nAt + nl - nd - px(3), out - nd - px(3)]].map(map) : [];

        // (in the middle of a bezel, or just inside the line)
        const sunk = opts.bezel ? bevel / 2 : bevel + px(4);
        const bolts = [];
        const bolt = (a, o) => {
            const c = map([a, o]);
            bolts.push(hex(c.x, c.y, Tokens.sf(2.6)));
        };
        if (out - cA > g + px(30)) {
            bolt(s + sunk, g + px(14));
            bolt(s + along - sunk, g + px(14));
        }
        if (outerTo - outerFrom > px(60)) {
            bolt(outerFrom + px(10), out - sunk);
            bolt(outerTo - px(10), out - sunk);
        }

        const outline = P.map(map);
        return {
            outline: outline.concat([outline[0]]),
            hairline: corner ? outline.slice(1) : outline,
            bevel: bevelLine,
            facets: facets,
            rim: rim,
            stripe: stripe,
            key: key,
            bolts: bolts
        };
    }
}
