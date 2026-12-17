import QtQuick
import QtQuick.Shapes
import qs.config

// The wear on a metal plate: one of the photographed textures in
// assets/textures (tools/gen-textures.py), laid over the plate's own colour
// inside `points`. The textures only lighten and darken, so the plate keeps
// its colour. Each plate shows a patch of its own, picked when it's made;
// no two alike.
Item {
    id: root

    // "plate", "frame", "cap" or "scored"
    property string kind: "plate"
    // the outline, or several where one is a hole in another
    property var points: []
    property var paths: [points]
    // Where in the texture this plate's patch is, as a share of the room
    // there is to move in. The fill doesn't repeat, so the patch stays
    // inside the texture, and a plate larger than it gets it enlarged.
    readonly property real fx: Math.random()
    readonly property real fy: Math.random()
    readonly property real side: 1024
    readonly property real zoom: Math.max(1, width / side, height / side)
    readonly property real ox: Math.round(fx * (side - width / zoom))
    readonly property real oy: Math.round(fy * (side - height / zoom))

    Image {
        id: sheet

        visible: false
        source: Assets.url("textures/" + root.kind + ".png")
        width: root.side
        height: root.side
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillColor: "transparent"
            fillRule: ShapePath.OddEvenFill
            fillItem: sheet
            fillTransform: PlanarTransform.fromAffineMatrix(root.zoom, 0, 0, root.zoom, -root.ox * root.zoom, -root.oy * root.zoom)

            PathMultiline {
                paths: root.paths
            }
        }
    }
}
