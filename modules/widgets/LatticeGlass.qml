// modules/widgets/LatticeGlass.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// THE GLASS of the fuel lattice (FuelLattice.qml): a pane of dark glass in
// each hexagon it is given, set in from it by half the web's width, with
// whatever the widget puts in the panes behind it (its children). What
// gives a pane depth is light, since the glass itself is as dark as the
// plate round it: the web between the panes stands a shade over the
// plate, each pane has a line along its edge that is brighter on the
// three facets facing the light (it falls from the top left, so it is the
// far wall of a well that catches it), and a faint sheen lies across its
// two top facets, as a Display has along its top, over what is in the
// pane.
//
// All the panes are one shape, whatever their number: a path of each kind
// for the lot of them, so a lattice of eighty cells costs what one of
// eight does. The two sheens are one gradient each, repeated across the
// lattice at the pitch of its facets.
Item {
    id: root

    // the hexagons, in this item's px: six corners each, clockwise from
    // the top one
    property var hexes: []
    // The plate the panes are set in, a polygon in this item's px. It is
    // drawn again over the widget's body, all but the body's hairline
    // (`hair` wide): the body lines its outline some way in too, and where
    // the outline turns inwards those lines would run on into the web
    // between two panes and knot there. (None: nothing is drawn.)
    property var plate: []
    property real hair: 1
    // how far a pane is set in from its hexagon
    property real inset: Tokens.s(5)
    // the pane's line, and the same on the facets that face the light
    property color edge: Colours.mix(Colours.displayEdge, Colours.displayLabel, 0.12)
    property color lit: Colours.mix(Colours.displayEdge, Colours.displayLabel, 0.6)
    // The hexagon the sheens are in step with: the first. A widget that
    // sets its hexagons on whole px of the screen gives this one as its
    // scale has it, between two px or not: the sheen is repeated across
    // the lattice at this one's pitch, and a pitch that was rounded would
    // be further out of step with every row.
    property var first: hexes[0] ?? []
    default property alias behind: slot.data

    // how far the web stands over the plate, towards the edge colour
    readonly property real lift: 0.45
    // how strong the sheen is where it starts, at the pane's edge
    readonly property real sheen: 0.14
    readonly property var panes: hexes.map(h => Geom.inset(h, inset))
    // (a pane's line is the px just inside its edge)
    readonly property var lines: hexes.map(h => Geom.inset(h, inset + 0.5))
    // `first` gives the lattice's pitch: `west` and `east` are its two
    // top facets, each with the unit normal into the hexagon
    // (nx, ny), where the pane's edge crosses that normal from the top
    // corner (x, y), and how far on the same facet of the next row of
    // cells lies (pitch: as far as the hexagon's middle).
    function facet(from: point, to: point, top: point, middle: point): var {
        const dx = to.x - from.x, dy = to.y - from.y;
        const length = Math.hypot(dx, dy) || 1;
        let nx = -dy / length, ny = dx / length;
        if ((middle.x - top.x) * nx + (middle.y - top.y) * ny < 0) {
            nx = -nx;
            ny = -ny;
        }
        return {
            nx: nx,
            ny: ny,
            x: top.x + nx * inset,
            y: top.y + ny * inset,
            pitch: Math.max(1, (middle.x - top.x) * nx + (middle.y - top.y) * ny)
        };
    }
    readonly property point middle: first.length < 6 ? Qt.point(0, 0) : Qt.point((first[0].x + first[3].x) / 2, (first[0].y + first[3].y) / 2)
    readonly property var west: first.length < 6 ? null : facet(first[5], first[0], first[0], middle)
    readonly property var east: first.length < 6 ? null : facet(first[0], first[1], first[0], middle)
    // how far into the pane the sheen reaches: a third of the way to its
    // middle at most, so that the smallest panes keep a dark heart
    readonly property real reach: Math.max(0, Math.min(Tokens.s(11), ((west?.pitch ?? 0) - inset) * 0.34))
    // where in a pitch the sheen ends (a gradient's stops must stand apart)
    function fade(pitch: real): real {
        return Math.max(0.01, Math.min(0.9, reach / Math.max(1, pitch)));
    }
    // the band of each pane along its facet from corner `a` to corner `b`
    // that the sheen lies in
    function bands(a: int, b: int): string {
        if (reach <= 0)
            return "";
        return panes.map(p => {
            const q = Geom.inset(p, reach);
            return Geom.closed([p[a], p[b], q[b], q[a]]);
        }).join(" ");
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // The web. Along the outline it lies over the body's own glow,
        // which shows through it; from where the panes start it is solid,
        // and the body's second line under it is gone.
        ShapePath {
            strokeWidth: -1
            fillColor: Colours.alpha(Colours.edge, root.lift)

            PathSvg {
                path: Geom.closed(root.plate.length < 3 ? [] : Geom.inset(root.plate, root.hair))
            }
        }
        ShapePath {
            strokeWidth: -1
            fillColor: Colours.mix(Colours.base, Colours.edge, root.lift)

            PathSvg {
                path: Geom.closed(root.plate.length < 3 ? [] : Geom.inset(root.plate, root.inset))
            }
        }
        // the panes
        ShapePath {
            strokeWidth: -1
            fillColor: Colours.display

            PathSvg {
                path: root.panes.map(p => Geom.closed(p)).join(" ")
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.edge
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathSvg {
                path: root.lines.map(p => Geom.closed(p)).join(" ")
            }
        }
        // (the right, the lower right and the lower left facet: the walls
        // that face up and to the left)
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.lit
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin
            capStyle: ShapePath.FlatCap

            PathSvg {
                path: root.lines.map(p => "M " + [p[1], p[2], p[3], p[4]].map(q => q.x.toFixed(3) + " " + q.y.toFixed(3)).join(" L ")).join(" ")
            }
        }
    }

    Item {
        id: slot

        anchors.fill: parent
    }

    // the sheen: brighter on the facet that faces the light
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: root.west?.x ?? 0
                y1: root.west?.y ?? 0
                x2: x1 + (root.west?.nx ?? 0) * (root.west?.pitch ?? 1)
                y2: y1 + (root.west?.ny ?? 1) * (root.west?.pitch ?? 1)
                spread: ShapeGradient.RepeatSpread

                GradientStop {
                    position: 0
                    color: Colours.alpha(Colours.displayText, root.sheen)
                }
                GradientStop {
                    position: root.fade(root.west?.pitch ?? 1)
                    color: Colours.alpha(Colours.displayText, 0)
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(Colours.displayText, 0)
                }
            }

            PathSvg {
                path: root.bands(5, 0)
            }
        }
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: root.east?.x ?? 0
                y1: root.east?.y ?? 0
                x2: x1 + (root.east?.nx ?? 0) * (root.east?.pitch ?? 1)
                y2: y1 + (root.east?.ny ?? 1) * (root.east?.pitch ?? 1)
                spread: ShapeGradient.RepeatSpread

                GradientStop {
                    position: 0
                    color: Colours.alpha(Colours.displayText, root.sheen * 0.6)
                }
                GradientStop {
                    position: root.fade(root.east?.pitch ?? 1)
                    color: Colours.alpha(Colours.displayText, 0)
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(Colours.displayText, 0)
                }
            }

            PathSvg {
                path: root.bands(0, 1)
            }
        }
    }
}
