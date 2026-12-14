import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// The screen border: solid black outside an inner rectangle with its corners
// cut at 45° (border.rounding is the cut), a hairline along the inner edge
// and, optionally, the corner brackets with a red pip from the GRUB /
// Plymouth screens.
Item {
    id: root

    property real leftEdge: 8
    property real thickness: 8
    property real rounding: Config.border.rounding
    property color colour: Colours.frame

    readonly property rect inner: Qt.rect(leftEdge, thickness, width - leftEdge - thickness, height - thickness * 2)
    readonly property real cut: Math.min(rounding, inner.width / 2, inner.height / 2)
    readonly property var innerPath: Geom.box(inner.width, inner.height, cut, cut, cut, cut).map(p => Qt.point(p.x + inner.x, p.y + inner.y))
    readonly property var edgePath: Geom.box(inner.width + 1, inner.height + 1, cut, cut, cut, cut).map(p => Qt.point(p.x + inner.x - 0.5, p.y + inner.y - 0.5))

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.colour
            fillRule: ShapePath.OddEvenFill
            strokeWidth: -1

            PathRectangle {
                x: 0
                y: 0
                width: root.width
                height: root.height
            }
            PathPolyline {
                path: root.innerPath
            }
        }

        // hairline on the inner edge
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.edge
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathPolyline {
                path: root.edgePath
            }
        }
    }

    // corner brackets, just inside the screen area
    Repeater {
        model: Config.border.brackets ? 4 : 0

        Item {
            id: bracket

            required property int index
            readonly property bool onRight: index === 1 || index === 2
            readonly property bool onBottom: index >= 2
            readonly property real inset: 6 + root.rounding * 0.3
            readonly property real arm: 22

            x: onRight ? root.inner.x + root.inner.width - inset - arm : root.inner.x + inset
            y: onBottom ? root.inner.y + root.inner.height - inset - arm : root.inner.y + inset
            width: arm
            height: arm

            Rectangle {
                y: bracket.onBottom ? parent.height - height : 0
                width: parent.width
                height: 1.5
                color: Colours.edgeStrong
            }
            Rectangle {
                x: bracket.onRight ? parent.width - width : 0
                width: 1.5
                height: parent.height
                color: Colours.edgeStrong
            }
            // the red pip sits in the corner
            Rectangle {
                x: bracket.onRight ? parent.width - width + 1 : -1
                y: bracket.onBottom ? parent.height - height + 1 : -1
                width: 4
                height: 4
                color: Colours.accent
            }
        }
    }
}
