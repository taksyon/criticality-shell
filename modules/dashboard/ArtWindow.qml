// modules/dashboard/ArtWindow.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services
import qs.components

// Cover art behind a cut-corner monitor bezel, with faint scanlines. With
// nothing to show it reads NO SIGNAL over hazard striping.
Item {
    id: root

    property string source
    property real cut: Tokens.s(14)
    property color backing: Colours.plate
    readonly property bool hasArt: art.status === Image.Ready

    Rectangle {
        anchors.fill: parent
        color: Colours.crust
    }

    HazardStripes {
        anchors.fill: parent
        visible: !root.hasArt
        colour: Colours.alpha(Colours.hazard, 0.12)
        stripe: Tokens.s(10)
    }
    Txt {
        anchors.centerIn: parent
        visible: !root.hasArt
        // stacked in a small window, one line in a large one
        text: root.width < Tokens.s(140) ? "NO\nSIGNAL" : "NO SIGNAL"
        horizontalAlignment: Text.AlignHCenter
        lineHeight: 1.3
        label: true
        color: Colours.engraving
        font.letterSpacing: root.width < Tokens.s(140) ? Tokens.font.tracking : Tokens.font.trackingWide
    }

    Image {
        id: art

        anchors.fill: parent
        source: root.source
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(width * 2, height * 2)
        asynchronous: true
        smooth: true
        mipmap: true
        visible: root.hasArt
    }

    // scanlines
    Canvas {
        anchors.fill: parent
        visible: root.hasArt
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.fillStyle = "rgba(0, 0, 0, 0.22)";
            for (let y = 0; y < height; y += 3)
                ctx.fillRect(0, y, width, 1);
        }
    }

    // the bezel: panel colour outside the cut outline, then its edge
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.backing
            fillRule: ShapePath.OddEvenFill
            strokeWidth: -1

            PathRectangle {
                width: root.width
                height: root.height
            }
            PathPolyline {
                path: Geom.box(root.width, root.height, root.cut, 0, root.cut, 0)
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.edgeStrong
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathPolyline {
                path: Geom.box(root.width - 1, root.height - 1, root.cut, 0, root.cut, 0).map(p => Qt.point(p.x + 0.5, p.y + 0.5))
            }
        }
    }
}
