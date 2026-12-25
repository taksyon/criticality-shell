// modules/widgets/LatticePellet.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// ONE FUEL PELLET of the fuel lattice (FuelLattice.qml): the lit hexagon
// in a cell's pane that grows and brightens with its thread's load, and
// the cell's number on it. A pellet is a body with a core brighter than
// its rim, a sharp line round it, and a glow that falls off towards the
// pane's walls and is cut by them: no light of a cell leaves its pane.
//
// Under the warn line a pellet is glass: teal, never more than half lit,
// its number in the display's text colour. From the warn line up it is a
// lamp: amber, lit whole, its number in dark ink. So the only bright
// things on the board are the threads that are working hard.
Item {
    id: root

    // the pane it lies in, in this item's px: six corners, clockwise from
    // the top one
    property var pane: []
    // the thread's load, 0 to 1
    property real level: 0
    // at or over the warn line
    property bool hot: false
    // the cell's number ("" for none), and how tall its figures are: the
    // number is set by them, to stand in the very middle of the cell
    property string number: ""
    property real cap: 0
    // device px to one px here: the number is set on whole px of the screen
    property real dpr: 1

    readonly property color tint: hot ? Colours.displayHazard : Colours.displayCoolant
    readonly property point middle: pane.length < 6 ? Qt.point(width / 2, height / 2) : Qt.point((pane[5].x + pane[1].x) / 2, (pane[0].y + pane[3].y) / 2)
    // from the middle to a corner of the pane, and to one of its upright sides
    readonly property real corner: pane.length < 6 ? 0 : middle.y - pane[0].y
    readonly property real flat: pane.length < 6 ? 0 : pane[1].x - middle.x
    // The pellet: the pane's own hexagon, smaller about the middle. Its
    // upright sides stand on whole px, so that each is one sharp column:
    // `off` is how far the middle itself is from one (a pane an odd number
    // of px wide has its middle on half a px).
    readonly property real least: Math.max(0.3, flat > 0 && number !== "" ? (label.implicitWidth / 2 + Tokens.s(4)) / flat : 0)
    readonly property real grown: least + (0.9 - least) * Math.sqrt(level)
    readonly property real off: x + middle.x - Math.round(x + middle.x)
    readonly property real size: flat > 0 ? Math.max(1, Math.round(flat * grown - off) + off) / flat : 0
    readonly property var pellet: pane.map(p => Qt.point(middle.x + (p.x - middle.x) * size, middle.y + (p.y - middle.y) * size))
    // how lit its core and its rim are, its line, and its glow at the middle
    readonly property real core: hot ? 0.78 + 0.17 * level : 0.15 + 0.3 * level
    readonly property real rim: hot ? 0.5 + 0.2 * level : 0.07 + 0.14 * level
    readonly property real line: hot ? 1 : 0.4 + 0.6 * level
    readonly property real glow: hot ? 0.34 + 0.1 * level : 0.04 + 0.3 * level
    // (a lamp's core is paler than its colour, as a filament is)
    readonly property color heart: hot ? Colours.mix(tint, Colours.displayText, 0.3) : tint
    // The number's ink: the display's text colour where that reads on the
    // core, else the glass's own dark.
    readonly property color ground: Colours.mix(Colours.display, heart, core)
    readonly property color ink: Colours.contrast(Colours.displayText, ground) >= Colours.contrast(Colours.display, ground) ? Colours.displayText : Colours.display

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // the glow: round the middle, gone at the pane's corners, and cut
        // by its walls
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: root.middle.x
                centerY: root.middle.y
                focalX: centerX
                focalY: centerY
                centerRadius: Math.max(1, root.corner)

                GradientStop {
                    position: 0
                    color: Colours.alpha(root.tint, root.glow)
                }
                GradientStop {
                    position: root.size * 0.86
                    color: Colours.alpha(root.tint, root.glow)
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(root.tint, 0)
                }
            }

            PathSvg {
                path: Geom.closed(root.pane)
            }
        }
        // the body and its line (the px just inside the pellet's edge)
        ShapePath {
            strokeColor: Colours.alpha(root.hot ? root.heart : root.tint, root.line)
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin
            fillGradient: RadialGradient {
                centerX: root.middle.x
                centerY: root.middle.y
                focalX: centerX
                focalY: centerY
                centerRadius: Math.max(1, root.corner * root.size)

                GradientStop {
                    position: 0
                    color: root.ground
                }
                GradientStop {
                    position: 1
                    color: Colours.mix(Colours.display, root.tint, root.rim)
                }
            }

            PathSvg {
                path: Geom.closed(root.pellet.length < 3 ? [] : Geom.inset(root.pellet, 0.5))
            }
        }
    }
    Txt {
        id: label

        visible: root.number !== ""
        // (its own place in the lattice counted in: the type is drawn sharp)
        x: Math.round((root.x + root.middle.x - width / 2) * root.dpr) / root.dpr - root.x
        y: Math.round((root.y + root.middle.y + root.cap / 2 - baselineOffset) * root.dpr) / root.dpr - root.y
        text: root.number
        color: root.ink
        font.pixelSize: Tokens.font.tiny
    }
}
