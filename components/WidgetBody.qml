// components/WidgetBody.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// THE BODY of a desk widget (WidgetWindow.qml): its pieces, each a polygon
// in straight lines, all drawn the one way so that the six read as one
// family. A piece is filled solid (dark glass, or plate), and carries
// three lines, every one of them inside its outline:
//   - a hairline one device px wide, lying half a px in from the outline,
//     in the widget's tone;
//   - under it a glow, one wide faint stroke in the same colour;
//   - a quiet second line a little way in: the bevel of a plate, the
//     grid colour on glass.
// Nothing is drawn outside the outline: the window is see-through there,
// and what gives it that shape (the shell's Hyprland plugin) cuts nothing
// off.
Item {
    id: root

    // The pieces, in this item's own px:
    // [{ points: [Qt.point(x, y), ...], material: "glass" | "plate", line }]
    // `line` is a colour of the piece's own for its hairline and glow
    // (none: `tone`). The list may change: the body follows at once.
    property var pieces: []
    // the hairline's and the glow's colour
    property color tone: Colours.edgeStrong
    // true: every piece's are the alarm red, its own colour or not
    property bool alarm: false
    // device px to one px here (the window's devicePixelRatio)
    property real dpr: 1

    Repeater {
        // (by number, so that a piece whose points or colour change is
        // drawn again in place and not made anew)
        model: root.pieces.length

        Shape {
            id: piece

            required property int index
            readonly property var given: root.pieces[index] ?? null
            readonly property var points: given?.points ?? []
            readonly property bool glass: given?.material === "glass"
            readonly property color line: root.alarm ? Colours.displayAccent : (given?.line ?? root.tone)
            readonly property real hair: 1 / Math.max(1, root.dpr)

            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // the piece itself: never see-through, whatever
            // appearance.transparency says of the shell's plates
            ShapePath {
                strokeWidth: -1
                fillColor: piece.glass ? Colours.display : Colours.base

                PathSvg {
                    path: Geom.closed(piece.points)
                }
            }
            // the glow: from the hairline to Tokens.s(8) further in
            ShapePath {
                fillColor: "transparent"
                strokeColor: Colours.alpha(piece.line, 0.08)
                strokeWidth: Tokens.s(8)
                joinStyle: ShapePath.MiterJoin

                PathSvg {
                    path: Geom.closed(piece.points.length < 3 ? [] : Geom.inset(piece.points, Tokens.sf(4.5)))
                }
            }
            // the second line: the px that starts Tokens.s(5) in (its
            // middle is half a px further, so an upright edge of it is one
            // sharp column and not two grey ones)
            ShapePath {
                fillColor: "transparent"
                strokeColor: piece.glass ? Colours.displayGrid : Colours.alpha(Colours.edge, 0.8)
                strokeWidth: 1
                joinStyle: ShapePath.MiterJoin

                PathSvg {
                    path: Geom.closed(piece.points.length < 3 ? [] : Geom.inset(piece.points, Tokens.s(5) + 0.5))
                }
            }
            // the hairline
            ShapePath {
                fillColor: "transparent"
                strokeColor: piece.line
                strokeWidth: piece.hair
                joinStyle: ShapePath.MiterJoin

                PathSvg {
                    path: Geom.closed(piece.points.length < 3 ? [] : Geom.inset(piece.points, piece.hair / 2))
                }
            }
        }
    }
}
