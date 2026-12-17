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
    property real along: Tokens.s(100)
    property real out: Tokens.s(60)
    property real gusset: Tokens.s(12)
    property real cutStart: Tokens.s(22)
    property real cutEnd: Tokens.s(10)
    property real notchAt: 0.66
    property color accent: Colours.accent
    // a chamfered edge this wide, each facet shaded by how it faces a light
    // up and to the left, so the plate stands proud of what is behind it;
    // 0 for the flat plate with a bevel line
    property real relief: 0
    // in the frame's corner: joined to the adjoining frame edge at its
    // start (the top, for a side plate) as well. See Geom.plate().
    property bool corner: false

    readonly property bool horizontal: edge === "top" || edge === "bottom"
    readonly property var geo: Geom.plate(horizontal ? "top" : "left", along, out, {
        gusset: gusset,
        cutStart: cutStart,
        cutEnd: cutEnd,
        notchAt: notchAt,
        corner: corner,
        relief: relief > 0,
        bevel: relief > 0 ? relief : Tokens.s(5)
    })

    readonly property real length: along + gusset * (corner ? 1 : 2)
    readonly property real depth: out + (corner ? gusset : 0)

    width: horizontal ? length : depth
    height: horizontal ? depth : length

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
            fillColor: "transparent"
            fillGradient: Colours.metal ? null : sheen
            property LinearGradient sheen: LinearGradient {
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

        // in a corner: black at the other frame edge too
        ShapePath {
            strokeWidth: -1
            fillColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0
                y1: 0
                x2: root.horizontal ? Math.min(root.out, root.along) * 0.6 : 0
                y2: root.horizontal ? 0 : Math.min(root.out, root.along) * 0.6

                GradientStop {
                    position: 0
                    color: root.corner ? Colours.frame : "transparent"
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(Colours.frame, 0)
                }
            }

            PathPolyline {
                path: root.corner && !Colours.metal ? root.geo.outline : []
            }
        }

        // the chamfer's facets: lit, level, shaded
        ShapePath {
            strokeWidth: -1
            fillColor: root.relief > 0 ? Colours.overlay0 : "transparent"

            PathMultiline {
                paths: root.geo.facets[0]
            }
        }
        ShapePath {
            strokeWidth: -1
            fillColor: root.relief > 0 ? Colours.surface2 : "transparent"

            PathMultiline {
                paths: root.geo.facets[1]
            }
        }
        ShapePath {
            strokeWidth: -1
            fillColor: root.relief > 0 ? Colours.surface1 : "transparent"

            PathMultiline {
                paths: root.geo.facets[2]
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
            strokeWidth: Tokens.s(3)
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

    // bare metal, where the finish is (Colours.metal): the frame's own,
    // as the plate is cut from it, under the bevel and the bolts
    Loader {
        anchors.fill: parent
        z: -1
        active: Colours.metal
        sourceComponent: Wear {
            tone: Colours.frame
            points: root.geo.outline
            transform: Scale {
                origin.x: root.width / 2
                origin.y: root.height / 2
                xScale: root.edge === "right" ? -1 : 1
                yScale: root.edge === "bottom" ? -1 : 1
            }
        }
    }
}
