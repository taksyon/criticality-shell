// components/Steel.qml
import QtQuick
import QtQuick.Shapes
import qs.services

// A sheet of steel of any outline: `points` are its corners in turn, in its
// own px. It is the scheme's black with some of its line colour in it, more
// at the top than at the foot, so it is steel in any scheme, and solid
// whatever the plates' transparency. The tablet's body, its grips and the
// panels between them are made of it (components/Slate.qml, SideTray.qml).
Shape {
    id: root

    property var points: []
    // how much of the line colour is in it, at the top and at the foot
    property real shine: 0.24
    property real shade: 0.08
    property color line: Colours.edgeStrong
    property real lineWidth: 1

    function steel(much: real): color {
        return Qt.tint(Colours.crust, Colours.alpha(Colours.edgeStrong, much));
    }

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeColor: root.line
        strokeWidth: root.lineWidth > 0 ? root.lineWidth : -1
        joinStyle: ShapePath.MiterJoin
        fillGradient: LinearGradient {
            x1: 0
            y1: 0
            x2: 0
            y2: root.height

            GradientStop {
                position: 0
                color: root.steel(root.shine)
            }
            GradientStop {
                position: 1
                color: root.steel(root.shade)
            }
        }

        PathPolyline {
            path: root.points.length > 0 ? root.points.concat([root.points[0]]) : []
        }
    }
}
