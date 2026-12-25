// modules/widgets/SynchroDial.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// The synchroscope's dial (Synchroscope.qml): a bezel, a face of dark
// glass with a scale of twelve ticks and an index mark at twelve, a
// pointer, the turn behind the pointer lit along the rim, and a hub cap
// with a glyph on it. The one true circle on the desk: an instrument's
// dial is round, whatever the plates round it are.
//
// It draws what it is told and takes no pointer: the hand is the
// widget's, which asks `bezel`, `ring` and `cap` where a point is.
Item {
    id: root

    // px to one px of the design: every radius here is in design px
    property real unit: 1
    // where the pointer stands: degrees clockwise from twelve
    property real angle: 0
    // the track has a timecode: the turn behind the pointer is lit
    property bool timed: false
    // how brightly its lit parts burn: 2 for a source that plays, 1 for
    // one that holds, 0 for none (nothing is lit)
    property int strength: 0
    // the colour they burn in
    property color tone: Colours.displayHazard
    // the hub cap's glyph; its key does something; the pointer is on it
    property string glyph: "play_arrow"
    property bool armed: true
    property bool hot: false
    // where a click on the scale would send the pointer, in degrees
    // (under 0: nowhere, no mark)
    property real mark: -1

    // the bezel's edge, where the scale ring begins (from there out to
    // the bezel a click is one on the scale), and the hub cap
    readonly property real bezel: 88
    readonly property real ring: 58
    readonly property real cap: 20
    // the glass, the lit rim, the ticks and how far the pointer reaches
    readonly property real glass: 82
    readonly property real rim: 77.5
    readonly property real tickOut: 72
    readonly property real tickIn: 65
    readonly property real reach: 61

    readonly property real mid: width / 2
    readonly property color lit: strength >= 2 ? tone : strength === 1 ? Colours.mix(Colours.display, tone, 0.5) : Colours.displayEdge

    // the scale as one path: a stroke every `every` degrees from `from`
    // to `to`, but not where a stroke of every `skip` degrees stands
    function scale(from: real, to: real, every: int, skip: int): string {
        let d = "";
        for (let a = 0; a < 360; a += every) {
            if (skip > 0 && a % skip === 0)
                continue;
            const s = Math.sin(a * Math.PI / 180), c = -Math.cos(a * Math.PI / 180);
            d += "M " + (mid + s * from * unit).toFixed(3) + " " + (mid + c * from * unit).toFixed(3) + " L " + (mid + s * to * unit).toFixed(3) + " " + (mid + c * to * unit).toFixed(3) + " ";
        }
        return d;
    }
    // a polygon given from the middle, in design px, y up the dial
    function shaped(points: var): var {
        return points.map(p => Qt.point(mid + p[0] * unit, mid - p[1] * unit));
    }

    width: bezel * 2 * unit
    height: width

    // ---- what stands still ----
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // the bezel: a ring of plate round the glass, its rim a hairline
        // of steel
        ShapePath {
            fillColor: Colours.base
            strokeColor: Colours.alpha(Colours.displayLabel, 0.6)
            strokeWidth: 1

            PathAngleArc {
                centerX: root.mid
                centerY: root.mid
                radiusX: root.bezel * root.unit - 0.5
                radiusY: radiusX
                sweepAngle: 360
            }
        }
        // the glass
        ShapePath {
            fillColor: Colours.display
            strokeColor: Colours.displayEdge
            strokeWidth: 1

            PathAngleArc {
                centerX: root.mid
                centerY: root.mid
                radiusX: root.glass * root.unit
                radiusY: radiusX
                sweepAngle: 360
            }
        }
        // (a faint sheen down its upper half, as a display's glass has)
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0
                y1: root.mid - root.glass * root.unit
                x2: 0
                y2: root.mid

                GradientStop {
                    position: 0
                    color: Colours.alpha(Colours.displayText, 0.06)
                }
                GradientStop {
                    position: 1
                    color: "transparent"
                }
            }

            PathAngleArc {
                centerX: root.mid
                centerY: root.mid
                radiusX: root.glass * root.unit - 1
                radiusY: radiusX
                sweepAngle: 360
            }
        }
        // the rim the turn is lit along, dark
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.displayEdge
            strokeWidth: 1

            PathAngleArc {
                centerX: root.mid
                centerY: root.mid
                radiusX: root.rim * root.unit
                radiusY: radiusX
                sweepAngle: 360
            }
        }
        // (and a fainter one where the scale ring begins: from there out
        // a click on the dial is one on the scale)
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(Colours.displayEdge, 0.7)
            strokeWidth: 1

            PathAngleArc {
                centerX: root.mid
                centerY: root.mid
                radiusX: root.ring * root.unit
                radiusY: radiusX
                sweepAngle: 360
            }
        }
        // the scale: sixty fine strokes, and twelve ticks
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.displayEdge
            strokeWidth: 1

            PathSvg {
                path: root.scale(root.tickOut - 3, root.tickOut, 6, 30)
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.strength > 0 ? Colours.displayLabel : Colours.displayEdge
            strokeWidth: Tokens.sf(1.5)

            PathSvg {
                path: root.scale(root.tickIn, root.tickOut, 30, 0)
            }
        }
        // the index mark at twelve: where a track begins, and ends
        ShapePath {
            strokeWidth: -1
            fillColor: root.strength > 0 ? Colours.displayText : Colours.displayLabel

            PathSvg {
                path: Geom.closed(root.shaped([[-4.5, root.bezel - 1.5], [4.5, root.bezel - 1.5], [0, root.rim - 3]]))
            }
        }
    }

    // ---- the turn behind the pointer, lit along the rim ----
    Shape {
        visible: root.timed && root.strength > 0 && root.angle > 0
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // (its glow first: one wide faint stroke)
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(root.lit, 0.12)
            strokeWidth: Tokens.sf(7)
            capStyle: ShapePath.FlatCap

            PathAngleArc {
                centerX: root.mid
                centerY: root.mid
                radiusX: root.rim * root.unit
                radiusY: radiusX
                startAngle: -90
                sweepAngle: Math.max(0, Math.min(360, root.angle))
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.lit
            strokeWidth: Tokens.sf(2)
            capStyle: ShapePath.FlatCap

            PathAngleArc {
                centerX: root.mid
                centerY: root.mid
                radiusX: root.rim * root.unit
                radiusY: radiusX
                startAngle: -90
                sweepAngle: Math.max(0, Math.min(360, root.angle))
            }
        }
    }

    // ---- where a click on the scale would send it ----
    Item {
        visible: root.mark >= 0
        anchors.fill: parent
        rotation: Math.max(0, root.mark)

        Rectangle {
            x: root.mid - width / 2
            y: root.mid - root.rim * root.unit
            width: Tokens.sf(1.5)
            height: (root.rim - root.ring) * root.unit
            color: Colours.displayText
        }
    }

    // ---- the pointer ----
    Item {
        anchors.fill: parent
        rotation: root.angle

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // (its glow, under it: one wide faint stroke up its middle)
            ShapePath {
                fillColor: "transparent"
                strokeColor: Colours.alpha(root.lit, root.strength > 0 ? 0.14 : 0)
                strokeWidth: Tokens.sf(6)
                capStyle: ShapePath.RoundCap

                PathSvg {
                    path: "M " + root.mid.toFixed(3) + " " + (root.mid - root.cap * root.unit).toFixed(3) + " L " + root.mid.toFixed(3) + " " + (root.mid - (root.reach - 3) * root.unit).toFixed(3)
                }
            }
            // a needle with a short tail past the hub, as a meter's has
            ShapePath {
                strokeWidth: -1
                fillColor: root.lit

                PathSvg {
                    path: Geom.closed(root.shaped([[-1.5, -(root.cap + 8)], [1.5, -(root.cap + 8)], [2, 0], [1.25, root.reach - 12], [0, root.reach], [-1.25, root.reach - 12], [-2, 0]]))
                }
            }
        }
    }

    // ---- the hub cap ----
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: Colours.base
            strokeColor: root.hot && root.armed ? Colours.bright : Colours.edgeStrong
            strokeWidth: 1

            PathAngleArc {
                centerX: root.mid
                centerY: root.mid
                radiusX: root.cap * root.unit
                radiusY: radiusX
                sweepAngle: 360
            }
        }
        // (the bevel of a cap, as a plate has one)
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(Colours.edge, 0.8)
            strokeWidth: 1

            PathAngleArc {
                centerX: root.mid
                centerY: root.mid
                radiusX: (root.cap - 4) * root.unit
                radiusY: radiusX
                sweepAngle: 360
            }
        }
    }
    Icon {
        objectName: "breaker"
        anchors.centerIn: parent
        text: root.glyph
        size: 22
        fill: 1
        color: !root.armed ? Colours.engraving : root.hot ? Colours.bright : Colours.text
    }
}
