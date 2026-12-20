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
// angles out to the frame and back (at 45°, steeper on a wider bar:
// `pocketRun`), so the frame proper shows between (where a drawer comes out of it, along the top or bottom).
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
    // the least floor it keeps: a short mouth makes a shallower pocket
    property real pocketFloorMin: 2
    // how far each side runs along the edge for each pixel of depth: 1 is
    // a 45° slant, 0 a wall square to the edge (cot of the slant's angle)
    property real pocketRun: 1

    readonly property var innerPath: outline(inner.x, inner.y, inner.width, inner.height, 0)
    readonly property var edgePath: outline(inner.x - 0.5, inner.y - 0.5, inner.width + 1, inner.height + 1, 0.5)

    // the inner edge round (x, y, w, h), with the corners cut and the
    // pocket in it; `k` is how far that is out from the edge itself (the
    // hairline's half width: the pocket's sides move out with it too)
    function outline(x: real, y: real, w: real, h: real, k: real): var {
        const c = Math.min(cut, w / 2, h / 2);
        const pts = [];
        const add = (px, py) => pts.push(Qt.point(px, py));
        // the slant's shift along the edge for an offset of k across it
        const run = Math.max(0, pocketRun);
        const slant = k * (Math.sqrt(1 + run * run) - run);
        const upright = pocket === "left" || pocket === "right";
        const from = Math.max(pocketFrom, (upright ? y : x) + c);
        const to = Math.min(pocketTo, upright ? y + h - c : x + w - c);
        const d = run > 0.001 ? Math.min(pocketDepth, (to - from - pocketFloorMin) / (2 * run)) : pocketDepth;
        // the slant's length along the edge
        const e = d * run;
        const cuts = pocket !== "" && d > 0.5 && to - from > pocketFloorMin;
        add(x + c, y);
        if (cuts && pocket === "top") {
            add(from - slant, y);
            add(from + e - slant, y - d);
            add(to - e + slant, y - d);
            add(to + slant, y);
        }
        add(x + w - c, y);
        add(x + w, y + c);
        if (cuts && pocket === "right") {
            add(x + w, from - slant);
            add(x + w + d, from + e - slant);
            add(x + w + d, to - e + slant);
            add(x + w, to + slant);
        }
        add(x + w, y + h - c);
        add(x + w - c, y + h);
        if (cuts && pocket === "bottom") {
            add(to + slant, y + h);
            add(to - e + slant, y + h + d);
            add(from + e - slant, y + h + d);
            add(from - slant, y + h);
        }
        add(x + c, y + h);
        add(x, y + h - c);
        if (cuts && pocket === "left") {
            add(x, to + slant);
            add(x - d, to - e + slant);
            add(x - d, from + e - slant);
            add(x, from - slant);
        }
        add(x, y + c);
        add(x + c, y);
        return pts;
    }

    // The drawers' visible windows (their hitboxes): the hairline stops
    // where one crosses it, so a plate joins the frame without a line
    // through it. Covering the line with a strip of frame colour only works
    // while the frame is opaque; a see-through one (appearance.transparency)
    // shows it through the strip. (Each is placed in its own drawer, which
    // may stand in from the edge, under a bar: mapped here. Its drawer
    // moves only with the bar, which moves the edge as well.)
    property list<Item> openings
    readonly property var edgeLines: {
        const holes = [];
        for (const o of openings) {
            if (!o.visible || o.width <= 0 || o.height <= 0)
                continue;
            const at = o.parent.mapToItem(root, o.x, o.y);
            holes.push(Qt.rect(at.x, at.y, o.width, o.height));
        }
        return cutPath(edgePath, holes);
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
