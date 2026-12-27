// components/Slate.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// The body of a tablet, as a window's plate: a steel slab with cut corners,
// a bar with a lens and vents that stands up out of the middle of its top,
// and a chin that hangs out of the middle of its foot, under the one key.
// Both are outside its own box, `rise` high, so what holds it leaves room
// for them; `ends` are the two for AppWindow's `shapeTrays`, by which the
// window's outline goes round them. Its line (`borderColor`, a CutBox's)
// goes round all of it. The screen, the key and what is said beside it are
// the window's to put on it, and so are the panels and their grips
// (components/SideTray.qml).
CutBox {
    id: root

    // how far the bar and the chin stand out, and how wide they are there
    readonly property real rise: Tokens.s(8)
    property real barWide: Tokens.s(224)
    property real chinWide: Tokens.s(172)
    readonly property var ends: [bar, chin]

    // the slab, the bar and the chin as one outline
    readonly property var slab: {
        if (width <= 0 || height <= 0)
            return [];
        const at = e => e.chain().map(p => Qt.point(e.x + p.x, e.y + p.y));
        return Geom.joined(0, 0, width, height, root, [], [], at(bar), at(chin));
    }

    tl: Tokens.s(26)
    tr: Tokens.s(12)
    br: Tokens.s(26)
    bl: Tokens.s(12)
    color: "transparent"
    points: slab.length > 0 ? closed(Geom.inset(slab, half)) : []

    function closed(pts: var): var {
        return pts.concat([pts[0]]);
    }

    // an end of it: what WindowShape and AppWindow read of a tray, always
    // out
    component End: Item {
        id: end

        property string side: "top"
        property real wide: 0
        readonly property real slid: 1

        x: (root.width - width) / 2
        y: side === "top" ? -height : root.height
        width: wide + root.rise * 2
        height: root.rise

        // its edge, from the slab out and back, clockwise round the slab
        function chain(): var {
            const w = width, h = height;
            return side === "top" ? [Qt.point(0, h), Qt.point(h, 0), Qt.point(w - h, 0), Qt.point(w, h)] : [Qt.point(w, 0), Qt.point(w - h, h), Qt.point(h, h), Qt.point(0, 0)];
        }
    }

    End {
        id: bar

        wide: root.barWide
    }
    End {
        id: chin

        side: "bottom"
        wide: root.chinWide
    }

    // (under its own line)
    Steel {
        z: -1
        anchors.fill: parent
        points: root.points.slice(0, -1)
        lineWidth: 0
    }
    // a second line inside the first, and the bolts
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.alpha(Colours.edgeStrong, 0.35)
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathPolyline {
                path: root.slab.length > 0 ? root.closed(Geom.inset(root.slab, Tokens.s(4))) : []
            }
        }
        ShapePath {
            fillColor: Colours.crust
            strokeColor: Colours.edgeStrong
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin

            PathMultiline {
                readonly property real far: Tokens.s(22)
                readonly property real near: Tokens.s(11)

                paths: [[far, Tokens.s(18)], [root.width - near, Tokens.s(13)], [near, root.height - Tokens.s(13)], [root.width - far, root.height - Tokens.s(18)]].map(c => Geom.hex(c[0], c[1], Tokens.sf(3.5)))
            }
        }
    }

    // the bar's lens, between two rows of vents: for looks
    component Vents: Row {
        spacing: Tokens.s(4)

        Repeater {
            model: 7

            Rectangle {
                width: Tokens.s(5)
                height: Tokens.s(3)
                color: Colours.crust

                Rectangle {
                    y: parent.height
                    width: parent.width
                    height: 1
                    color: Colours.edgeStrong
                }
            }
        }
    }
    Row {
        x: Math.round((root.width - width) / 2)
        y: Tokens.s(4) - Math.round(height / 2)
        spacing: Tokens.s(14)

        Vents {
            anchors.verticalCenter: parent.verticalCenter
        }
        Rectangle {
            width: Tokens.s(10)
            height: width
            radius: width / 2
            color: Colours.crust
            border.width: 1
            border.color: Colours.edgeStrong

            Rectangle {
                anchors.centerIn: parent
                width: Tokens.s(4)
                height: width
                radius: width / 2
                color: Colours.alpha(Colours.coolant, 0.8)
            }
        }
        Vents {
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
