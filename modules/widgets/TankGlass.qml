// modules/widgets/TankGlass.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// ONE TANK of the decay tank (DecayTank.qml): the vessel etched in a
// tank's glass, and what it holds. The vessel is the tank's own shape a
// little way in from its walls, open where it meets the neck, with a tick
// on both sides at each quarter (the half's is longer). The charge stands
// in it from `foot` up to `level`: a fill with a line round it, a bright
// line for its surface and a glow under that.
//
// It lies over the whole widget and counts in the widget's design px
// (`unit`, `unitY`): the middle is x 110, the neck is 36 px wide round
// y 190, and a wall runs from the neck's end out to the flange, 78 across
// in 142 down.
Item {
    id: root

    // window px to a design px, across and down
    property real unit: 1
    property real unitY: 1
    // the lower tank: its vessel is open at its head, the upper one's at
    // its foot
    property bool lower: false
    // The vessel, in design px down the widget: from `head` to `foot`,
    // and the surface of a full tank stands at `full`.
    property real head: 98
    property real full: 102
    property real foot: 178
    // the charge's surface (at `foot`, the tank holds nothing), and
    // whether there is a charge to show at all
    property real level: foot
    property bool charged: true
    // the charge's colour, and how strongly it is lit (1: as it stands)
    property color tint: Colours.displayCoolant
    property real strength: 1
    // the colour the vessel and its ticks are etched in
    property color etch: Colours.displayEdge

    // how far in from the tank's walls the vessel stands
    readonly property real gap: 8
    // how much further a wall is across than square to itself
    readonly property real lean: Math.hypot(78, 142) / 142
    // a height on a whole px of the window: a level line between two is
    // drawn soft
    function whole(y: real): real {
        return Math.round(y * unitY) / unitY;
    }
    // half the glass's width at a height, `d` in from the wall
    function reach(y: real, d: real): real {
        return Math.max(18 - d, 18 + (Math.abs(y - 190) - 18) * 78 / 142 - d * lean);
    }
    // the glass between two heights, `d` in from the walls: a polygon in
    // window px, down its right side and up its left
    function slab(y0: real, y1: real, d: real): var {
        // (how far from the middle a wall turns from upright to its slope)
        const knee = 18 + d * (lean - 1) * 142 / 78;
        const ys = [y0, 190 - knee, 190 + knee, y1].filter((y, i) => i === 0 || i === 3 || (y > y0 && y < y1));
        return ys.map(y => Qt.point((110 + reach(y, d)) * unit, y * unitY)).concat(ys.map(y => Qt.point((110 - reach(y, d)) * unit, y * unitY)).reverse());
    }
    // The vessel's line: half a px inside its shape, so that a level or
    // an upright run of it is one sharp row of px; from one side of its
    // open end round to the other.
    readonly property var vessel: {
        const pts = Geom.inset(slab(whole(head), whole(foot), gap), 0.5);
        return lower ? pts : pts.slice(pts.length / 2).concat(pts.slice(0, pts.length / 2));
    }
    // there is a charge, and at least a px of it
    readonly property bool holding: charged && (foot - level) * unitY >= 1
    readonly property var charge: holding ? slab(whole(level), whole(foot), gap) : []
    // how far down the glow under the surface reaches, and how far up
    // the light over it (never out of the vessel)
    readonly property real depth: Math.min(18, foot - level)
    readonly property real halo: Math.min(7, level - head)

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: root.etch
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin
            capStyle: ShapePath.FlatCap

            PathPolyline {
                path: root.vessel
            }
        }
    }
    Repeater {
        model: 6

        Rectangle {
            required property int index
            readonly property int quarter: Math.floor(index / 2) + 1
            readonly property real at: root.foot - (root.foot - root.full) * quarter / 4
            readonly property real edge: root.reach(at, root.gap) * root.unit

            x: Math.round(110 * root.unit + (index % 2 === 1 ? edge - width : -edge))
            y: Math.round(at * root.unitY)
            width: Math.round((quarter === 2 ? 8 : 5) * root.unit)
            height: Tokens.s(1)
            color: root.etch
        }
    }
    Shape {
        visible: root.holding
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillColor: Colours.alpha(root.tint, Math.min(1, 0.14 * root.strength))

            PathSvg {
                path: Geom.closed(root.charge)
            }
        }
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: root.whole(root.level) * root.unitY
                x2: 0
                y2: (root.whole(root.level) + root.depth) * root.unitY

                GradientStop {
                    position: 0
                    color: Colours.alpha(root.tint, Math.min(1, 0.24 * root.strength))
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(root.tint, 0)
                }
            }

            PathSvg {
                path: Geom.closed(root.holding ? root.slab(root.whole(root.level), root.whole(root.level) + root.depth, root.gap) : [])
            }
        }
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: (root.whole(root.level) - root.halo) * root.unitY
                x2: 0
                y2: root.whole(root.level) * root.unitY

                GradientStop {
                    position: 0
                    color: Colours.alpha(root.tint, 0)
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(root.tint, Math.min(1, 0.2 * root.strength))
                }
            }

            PathSvg {
                path: Geom.closed(root.holding && root.halo >= 1 ? root.slab(root.whole(root.level) - root.halo, root.whole(root.level), root.gap) : [])
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(root.tint, Math.min(1, 0.42 * root.strength))
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathSvg {
                path: Geom.closed(root.holding ? Geom.inset(root.charge, 0.5) : [])
            }
        }
    }
    Rectangle {
        readonly property real half: Math.round(root.reach(root.level, root.gap) * root.unit)

        objectName: root.objectName + "-surface"
        visible: root.holding
        x: Math.round(110 * root.unit) - half
        y: Math.round(root.level * root.unitY)
        width: half * 2
        height: Tokens.s(1)
        color: Colours.alpha(root.tint, Math.min(1, 0.5 + 0.5 * root.strength))
    }
}
