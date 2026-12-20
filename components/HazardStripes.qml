// components/HazardStripes.qml
import QtQuick
import qs.config
import qs.services

// Diagonal hazard striping, as round the SCRAM guard. With `frameWidth`
// only a frame of that width is striped and the middle stays clear.
// `offset` slides the stripes (animate it for a "working" look).
Canvas {
    id: root

    property color colour: Colours.hazard
    property color gapColour: Colours.crust
    property real stripe: Tokens.s(6)
    property real frameWidth: 0
    property real offset: 0

    onColourChanged: requestPaint()
    onOffsetChanged: requestPaint()
    onStripeChanged: requestPaint()
    onFrameWidthChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const w = width, h = height, s = stripe;
        ctx.save();
        if (frameWidth > 0) {
            ctx.beginPath();
            ctx.rect(0, 0, w, h);
            ctx.rect(frameWidth, frameWidth, w - frameWidth * 2, h - frameWidth * 2);
            ctx.clip("evenodd");
        }
        ctx.fillStyle = gapColour;
        ctx.fillRect(0, 0, w, h);
        ctx.fillStyle = colour;
        const start = -h - s * 2 + (offset % (s * 2));
        for (let x = start; x < w + h; x += s * 2) {
            ctx.beginPath();
            ctx.moveTo(x, h);
            ctx.lineTo(x + s, h);
            ctx.lineTo(x + s + h, 0);
            ctx.lineTo(x + h, 0);
            ctx.closePath();
            ctx.fill();
        }
        ctx.restore();
    }
}
