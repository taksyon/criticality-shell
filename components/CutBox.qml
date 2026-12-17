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
    // bare metal where the finish is metal (Colours.metal): the name of
    // the wear laid over the fill (see Wear), or "" for none. `wear` is how
    // much of it shows.
    property string metal: ""
    property real wear: 1
    readonly property bool worn: metal !== "" && Colours.metal && color.a > 0

    // inset by half the border, so the stroke stays inside the item
    readonly property real half: borderWidth > 0 ? borderWidth / 2 : 0
    readonly property var points: Geom.box(width - half * 2, height - half * 2, tl, tr, br, bl).map(p => Qt.point(p.x + half, p.y + half))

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

    Loader {
        anchors.fill: parent
        active: root.worn
        sourceComponent: Wear {
            kind: root.metal
            points: root.points
            opacity: root.wear
        }
    }
}
