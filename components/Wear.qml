import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import qs.config
import qs.services

// A plate's surface under the metal finish (Colours.metal): a patch of the
// photographed metal in assets/textures/metal.jpg (tools/gen-textures.py),
// drawn inside `paths` in place of the plate's flat colour. Each plate has
// a patch of its own, picked when it's made, so no two are alike.
//
// Every plate is the same metal, so what `tone` (the colour the plate would
// have had) still says is drawn as a wash over it: a darker plate in
// shadow, a lighter one caught by the light, a lit one in its lamp's colour.
Item {
    id: root

    // the outline, or several where one is a hole in another
    property var points: []
    property var paths: [points]
    property color tone: Colours.plate

    // The fill is drawn a texel to a screen pixel, so the photograph spans
    // fewer of this item's px the denser the screen is. It doesn't repeat:
    // the patch stays inside it, and a plate larger than it gets it
    // enlarged. `fx` and `fy` say where the patch is, as a share of the
    // room there is to move in.
    readonly property real fx: Math.random()
    readonly property real fy: Math.random()
    readonly property real side: 2048 / Math.max(1, Screen.devicePixelRatio)
    readonly property real zoom: Math.max(1, width / side, height / side)
    readonly property real ox: Math.round(fx * (side - width / zoom))
    readonly property real oy: Math.round(fy * (side - height / zoom))

    // a lamp's colour, or a plate's grey
    readonly property bool lit: tone.hsvSaturation > 0.3
    readonly property real lift: tone.hslLightness - Colours.base.hslLightness
    readonly property color wash: lit ? Qt.rgba(tone.r, tone.g, tone.b, Math.min(0.5, tone.a * 1.6)) : lift < 0 ? Qt.rgba(0, 0, 0, Math.min(0.7, -lift * 5)) : Qt.rgba(1, 1, 1, Math.min(0.3, lift * 2))

    // a see-through plate (appearance.transparency) is see-through metal
    opacity: lit ? 1 : tone.a

    Image {
        id: sheet

        visible: false
        source: Assets.url("textures/metal.jpg")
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
        ShapePath {
            strokeWidth: -1
            fillColor: root.wash
            fillRule: ShapePath.OddEvenFill

            PathMultiline {
                paths: root.paths
            }
        }
    }
}
