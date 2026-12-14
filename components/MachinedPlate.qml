import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// A drawer plate machined out of the frame: braced into it with angled
// gussets, its far corners cut (one in two steps), a keyed notch along the
// outer edge, an inset bevel line, hex bolts, and an accent stripe marking
// what it holds. The fill darkens to the frame's black where it joins, so
// plate and frame read as one piece of metal. Geometry: Geom.plate().
Item {
    id: root

    // the frame edge it hangs from: "left" (the bar), "top", "right" or
    // "bottom". Right and bottom are the left and top plates mirrored.
    property string edge: "left"
    // body length along the frame edge, and depth out from it
    property real along: 100
    property real out: 60
    property real gusset: 12
    property real cutStart: 22
    property real cutEnd: 10
    property real notchAt: 0.66
    property color accent: Colours.accent

    readonly property bool horizontal: edge === "top" || edge === "bottom"
    readonly property var geo: Geom.plate(horizontal ? "top" : "left", along, out, {
        gusset: gusset,
        cutStart: cutStart,
        cutEnd: cutEnd,
        notchAt: notchAt
    })

    width: horizontal ? along + gusset * 2 : out
    height: horizontal ? out : along + gusset * 2

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        transform: Scale {
            origin.x: root.width / 2
            origin.y: root.height / 2
            xScale: root.edge === "right" ? -1 : 1
            yScale: root.edge === "bottom" ? -1 : 1
        }

        // the plate: black at the frame, a dull sheen at the far edge
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: 0
                x2: root.horizontal ? 0 : root.out
                y2: root.horizontal ? root.out : 0

                GradientStop {
                    position: 0
                    color: Colours.frame
                }
                GradientStop {
                    position: 1
                    color: Colours.surfaceContainer
                }
            }

            PathPolyline {
                path: root.geo.outline
            }
        }

        // hairline round the outside, continuing the frame's inner edge
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.edgeStrong
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathPolyline {
                path: root.geo.hairline
            }
        }

        // machined bevel just inside it
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(Colours.edge, 0.8)
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathPolyline {
                path: root.geo.bevel
            }
        }

        // what the drawer holds, marked in its colour on the outer edge
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.accent
            strokeWidth: 3
            capStyle: ShapePath.FlatCap

            PathPolyline {
                path: root.geo.stripe
            }
        }

        // a hazard key under the notch
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(Colours.hazard, 0.75)
            strokeWidth: 2
            capStyle: ShapePath.FlatCap

            PathPolyline {
                path: root.geo.key
            }
        }

        // bolts
        ShapePath {
            fillColor: Colours.surface1
            strokeColor: Colours.overlay0
            strokeWidth: 0.8

            PathMultiline {
                paths: root.geo.bolts
            }
        }
    }
}
