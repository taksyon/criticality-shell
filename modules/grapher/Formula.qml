import QtQuick
import qs.config
import qs.services
import "Maths.js" as Maths

// A line of mathematics set as it is written on paper: fractions stacked,
// roots under their bar, powers raised. `line` is what Maths.analyse read
// (through Maths.sheet); it is laid out here and drawn on a canvas its own
// size.
Item {
    id: root

    property var line: null
    property color colour: Colours.text
    property real size: Tokens.t(19)
    readonly property string family: "DejaVu Serif"
    readonly property real pad: Math.round(size * 0.2)
    // the boxes, measured
    property var box: null

    implicitWidth: box ? Math.ceil(box.w) + pad * 2 : 0
    implicitHeight: box ? Math.ceil(box.up + box.down) + pad * 2 : 0

    function look(): var {
        return {
            family: root.family,
            mathItalic: false,
            colour: String(root.colour),
            least: Tokens.t(10),
            widthOf: (text, px, italic) => {
                metrics.font.pixelSize = px;
                metrics.font.italic = italic;
                return metrics.advanceWidth(text);
            }
        };
    }
    function lay(): void {
        let b = null;
        try {
            b = Maths.typeset(line);
            if (b)
                Maths.measure(null, b, size, look());
        } catch (e) {
            b = null;
        }
        box = b;
        canvas.requestPaint();
    }
    onLineChanged: lay()
    onSizeChanged: lay()
    onColourChanged: canvas.requestPaint()
    Component.onCompleted: lay()

    FontMetrics {
        id: metrics

        font.family: root.family
    }

    Canvas {
        id: canvas

        width: Math.max(1, root.implicitWidth)
        height: Math.max(1, root.implicitHeight)
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            if (!root.box)
                return;
            ctx.textBaseline = "alphabetic";
            ctx.lineCap = "round";
            Maths.draw(ctx, root.box, root.pad, root.pad + root.box.up, root.look());
        }
    }
}
