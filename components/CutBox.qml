import QtQuick
import QtQuick.Shapes
import qs.services

// A box with its corners cut at 45°, the shape of every plate and key on
// the board. `tl`, `tr`, `br`, `bl` are the cut sizes; `cut` sets them all.
Shape {
    id: root

    property real cut: 0
    property real tl: cut
    property real tr: cut
    property real br: cut
    property real bl: cut
    property color color: Colours.plate
    property color borderColor: Colours.edge
    property real borderWidth: 1
    // bare metal where the finish is brushed (Colours.metal): the fill is
    // lit from above, grained along the brushing, with a band of sheen and
    // a bevel inside the border. Off, or on a flat finish, a plain fill.
    property bool metal: false
    // how strongly: 1 for a plate, less for something small or dark
    property real sheen: 1
    readonly property bool brushed: metal && Colours.metal && color.a > 0

    // inset by half the border, so the stroke stays inside the item
    readonly property real half: borderWidth > 0 ? borderWidth / 2 : 0
    readonly property var points: Geom.box(width - half * 2, height - half * 2, tl, tr, br, bl).map(p => Qt.point(p.x + half, p.y + half))
    // the bevel, a pixel inside the border: the edges facing the light
    // (top and left), and those facing away
    readonly property real inset: borderWidth + 0.5
    readonly property var litEdge: brushed ? [Qt.point(inset, height - bl - (bl > 0 ? 0 : inset)), Qt.point(inset, tl > 0 ? tl + inset * 0.41 : inset), Qt.point(tl > 0 ? tl + inset * 0.41 : inset, inset), Qt.point(width - tr - (tr > 0 ? 0 : inset), inset)] : []
    readonly property var shadeEdge: brushed ? [Qt.point(width - inset, tr + (tr > 0 ? 0 : inset)), Qt.point(width - inset, br > 0 ? height - br - inset * 0.41 : height - inset), Qt.point(br > 0 ? width - br - inset * 0.41 : width - inset, height - inset), Qt.point(bl + (bl > 0 ? 0 : inset), height - inset)] : []

    property LinearGradient sheet: LinearGradient {
        x1: 0
        y1: 0
        x2: 0
        y2: root.height

        GradientStop {
            position: 0
            color: Colours.shade(root.color, 0.10 * root.sheen)
        }
        GradientStop {
            position: 0.06
            color: Colours.shade(root.color, 0.045 * root.sheen)
        }
        GradientStop {
            position: 0.55
            color: root.color
        }
        GradientStop {
            position: 1
            color: Colours.shade(root.color, -0.14 * root.sheen)
        }
    }

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        fillColor: root.color
        fillGradient: root.brushed ? root.sheet : null
        strokeColor: root.borderWidth > 0 ? root.borderColor : "transparent"
        strokeWidth: root.borderWidth > 0 ? root.borderWidth : -1
        joinStyle: ShapePath.MiterJoin

        PathPolyline {
            path: root.points
        }
    }
    // the grain
    ShapePath {
        strokeWidth: -1
        fillColor: "transparent"
        fillGradient: Grain {
            strength: root.sheen
        }

        PathPolyline {
            path: root.brushed ? root.points : []
        }
    }
    // a band of light across it, at a slant
    ShapePath {
        strokeWidth: -1
        fillColor: "transparent"
        fillGradient: LinearGradient {
            x1: 0
            y1: 0
            x2: Math.max(root.width, root.height * 1.6)
            y2: Math.max(root.width, root.height * 1.6) * 0.45

            GradientStop {
                position: 0.14
                color: "#00ffffff"
            }
            GradientStop {
                position: 0.30
                color: Qt.rgba(1, 1, 1, 0.075 * root.sheen)
            }
            GradientStop {
                position: 0.37
                color: Qt.rgba(1, 1, 1, 0.02 * root.sheen)
            }
            GradientStop {
                position: 0.44
                color: Qt.rgba(1, 1, 1, 0.05 * root.sheen)
            }
            GradientStop {
                position: 0.62
                color: "#00ffffff"
            }
        }

        PathPolyline {
            path: root.brushed ? root.points : []
        }
    }
    ShapePath {
        fillColor: "transparent"
        strokeColor: Qt.rgba(1, 1, 1, 0.16 * root.sheen)
        strokeWidth: 1
        capStyle: ShapePath.FlatCap

        PathPolyline {
            path: root.litEdge
        }
    }
    ShapePath {
        fillColor: "transparent"
        strokeColor: Qt.rgba(0, 0, 0, 0.30 * root.sheen)
        strokeWidth: 1
        capStyle: ShapePath.FlatCap

        PathPolyline {
            path: root.shadeEdge
        }
    }
}
