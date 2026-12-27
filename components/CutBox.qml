// components/CutBox.qml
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

    // inset by half the border, so the stroke stays inside the item
    readonly property real half: borderWidth > 0 ? borderWidth / 2 : 0
    // (a plate with more to its outline than corners says its own: Slate)
    property var points: Geom.box(width - half * 2, height - half * 2, tl, tr, br, bl).map(p => Qt.point(p.x + half, p.y + half))

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        fillColor: root.color
        strokeColor: root.borderWidth > 0 ? root.borderColor : "transparent"
        strokeWidth: root.borderWidth > 0 ? root.borderWidth : -1
        joinStyle: ShapePath.MiterJoin

        PathPolyline {
            path: root.points
        }
    }
}
