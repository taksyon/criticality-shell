import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// The screen border: solid black outside an inner rectangle with its corners
// cut at 45° (border.rounding is the cut), a hairline along the inner edge
// and, optionally, the corner brackets with a red pip from the GRUB /
// Plymouth screens.
Item {
    id: root

    property real leftEdge: Tokens.s(8)
    property real thickness: Tokens.s(8)
    property real rounding: Tokens.border.rounding
    property color colour: Colours.frame

    readonly property rect inner: Qt.rect(leftEdge, thickness, width - leftEdge - thickness, height - thickness * 2)
    readonly property real cut: Math.min(rounding, inner.width / 2, inner.height / 2)
    readonly property var innerPath: Geom.box(inner.width, inner.height, cut, cut, cut, cut).map(p => Qt.point(p.x + inner.x, p.y + inner.y))
    readonly property var edgePath: Geom.box(inner.width + 1, inner.height + 1, cut, cut, cut, cut).map(p => Qt.point(p.x + inner.x - 0.5, p.y + inner.y - 0.5))

    // The drawers' visible windows (their hitboxes, in this item's
    // coordinates): the hairline stops where one crosses it, so a plate
    // joins the frame without a line through it. Covering the line with a
    // strip of frame colour only works while the frame is opaque; a
    // see-through one (appearance.transparency) shows it through the strip.
    property list<Item> openings
    readonly property var edgeLines: {
        const holes = [];
        for (const o of openings)
            if (o.visible && o.width > 0 && o.height > 0)
                holes.push(Qt.rect(o.x, o.y, o.width, o.height));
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
            fillColor: root.worn ? "transparent" : root.colour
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

    // bare metal, where the finish is (Colours.metal), under the hairline
    readonly property bool worn: Colours.metal && colour.a > 0
    Loader {
        anchors.fill: parent
        z: -1
        active: root.worn
        sourceComponent: Wear {
            tone: root.colour
            paths: [[Qt.point(0, 0), Qt.point(root.width, 0), Qt.point(root.width, root.height), Qt.point(0, root.height), Qt.point(0, 0)], root.innerPath]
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
