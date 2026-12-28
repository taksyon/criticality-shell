// components/MachinedPlate.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// A drawer plate machined out of the frame: braced into it with angled
// gussets, its far corners cut (one in two steps), a keyed notch along the
// outer edge, an inset bevel line, hex bolts, and an accent stripe marking
// what it holds. The fill darkens to the frame's black where it joins, so
// plate and frame read as one piece of metal. Geometry: Geom.plate().
// In the plain look it is a rounded sheet (PlainSheet) on the same ground,
// short of the frame by LookSet's `clear`.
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
    // or a steel bezel this wide round the plate, as the settings' tablet
    // has round its screen, with the plate's hairline in its accent; it
    // comes out of the frame in the frame's colour. 0 for none, and not for
    // a plate in a corner
    property real bezel: 0
    // in the frame's corner: joined to the adjoining frame edge at its
    // start (the top, for a side plate) as well. See Geom.plate().
    property bool corner: false
    // run the other way along the frame edge: its start (and so a
    // `corner`) at the right of a top or bottom plate, the bottom of a
    // side one
    property bool reversed: false

    readonly property bool horizontal: edge === "top" || edge === "bottom"
    // how the outline is mirrored to lie on the screen (-1 is turned
    // over), for whatever else draws it: components/RailLock.qml
    readonly property int flipX: (edge === "right") !== (horizontal && reversed) ? -1 : 1
    readonly property int flipY: (edge === "bottom") !== (!horizontal && reversed) ? -1 : 1
    readonly property var geo: Geom.plate(horizontal ? "top" : "left", along, out, {
        gusset: gusset,
        cutStart: cutStart,
        cutEnd: cutEnd,
        notchAt: notchAt,
        corner: corner,
        relief: relief > 0,
        bezel: bezel > 0,
        bevel: bezel > 0 ? bezel : relief > 0 ? relief : Tokens.s(5)
    })

    readonly property LookSet look: Look.of(root)

    readonly property real length: along + gusset * (corner ? 1 : 2)
    readonly property real depth: out + (corner ? gusset : 0)

    width: horizontal ? length : depth
    height: horizontal ? depth : length

    Loader {
        // where the body lies along the frame and out from it, less what
        // is kept clear of the frame edges it would have been joined to
        readonly property real clear: root.look.clear
        readonly property real start: root.corner ? (root.reversed ? root.gusset : clear) : root.gusset
        readonly property real run: root.along - (root.corner ? clear : 0)
        readonly property real rise: root.edge === "bottom" || root.edge === "right" ? root.depth - root.out : clear
        readonly property real reach: root.out - clear

        active: root.look.plain
        x: root.horizontal ? start : rise
        y: root.horizontal ? rise : start
        width: root.horizontal ? run : reach
        height: root.horizontal ? reach : run
        sourceComponent: PlainSheet {}
    }

    Shape {
        visible: !root.look.plain
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        transform: Scale {
            origin.x: root.width / 2
            origin.y: root.height / 2
            xScale: root.flipX
            yScale: root.flipY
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
                path: root.corner ? root.geo.outline : []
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

        // the bezel, lit from the top as steel is (Steel), and the frame's
        // own black where it leaves the frame
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: root.flipY > 0 ? 0 : root.height
                x2: 0
                y2: root.flipY > 0 ? root.height : 0

                GradientStop {
                    position: 0
                    color: Qt.tint(Colours.crust, Colours.alpha(Colours.edgeStrong, 0.75))
                }
                GradientStop {
                    position: 1
                    color: Qt.tint(Colours.crust, Colours.alpha(Colours.edgeStrong, 0.4))
                }
            }

            PathPolyline {
                path: root.geo.rim
            }
        }
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: 0
                x2: root.horizontal ? 0 : root.gusset * 4
                y2: root.horizontal ? root.gusset * 4 : 0

                GradientStop {
                    position: 0
                    color: Colours.frame
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(Colours.frame, 0)
                }
            }

            PathPolyline {
                path: root.geo.rim
            }
        }

        // hairline round the outside, continuing the frame's inner edge
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.bezel > 0 ? Colours.alpha(root.accent, 0.6) : Colours.edgeStrong
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathPolyline {
                path: root.geo.hairline
            }
        }

        // machined bevel just inside it
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.bezel > 0 ? Colours.edgeStrong : Colours.alpha(Colours.edge, 0.8)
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
}
