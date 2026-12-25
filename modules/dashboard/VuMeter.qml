// modules/dashboard/VuMeter.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// A VU meter, drawn like the real thing but lit like the rest of the board.
// The scale is laid out as a VU meter's is: the needle swings in proportion
// to the signal's voltage, not its decibels, so -20..-7 is bunched up at the
// left and the last few dB spread wide. The pivot sits below the window,
// under the cover strip, so only the needle's tip half shows. `value` is
// the reading as a ratio of 0 VU (AudioMeter's left/right), `peak` lights
// the lamp.
Item {
    id: root

    property real value: 0
    property bool peak: false
    property string channel: "L"

    // +3 VU is the end of the scale; the needle's stop is a little past it
    readonly property real fullScale: 1.413
    readonly property real sweep: 44
    readonly property real pivotY: height + Tokens.s(20)
    // the legends sit this far outside the arc
    readonly property real legendOut: Tokens.sf(14)
    // as big as fits
    readonly property real scaleR: Math.min(pivotY - Tokens.s(20), (width / 2 - Tokens.s(8)) / Math.sin(sweep * Math.PI / 180) - legendOut)
    function angleFor(ratio: real): real {
        return -sweep + 2 * sweep * Math.min(ratio, 1.55) / fullScale;
    }
    function angleForDb(db: real): real {
        return angleFor(Math.pow(10, db / 20));
    }

    implicitWidth: Tokens.s(132)
    implicitHeight: Tokens.s(70)

    CutBox {
        anchors.fill: parent
        tl: Tokens.s(8)
        tr: Tokens.s(8)
        color: Colours.crust
        borderColor: Colours.edgeStrong
    }

    // the face: scale, red zone, legends. Static: painted only when the
    // size or the palette changes
    Item {
        anchors.fill: parent
        anchors.margins: 1
        clip: true

        // backlight: a faint warm wash from below, as a lamp behind the dial
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: "transparent"
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(Colours.hazard, root.value > 0.05 ? 0.10 : 0.04)
                }
            }
        }

        Canvas {
            id: face

            anchors.fill: parent
            property color ink: Colours.label
            property color red: Colours.accent
            // the legends' size and the marks follow the font and UI scales
            property real legendPx: Tokens.font.px(8)
            property real ui: Tokens.ui
            onLegendPxChanged: requestPaint()
            onUiChanged: requestPaint()
            onInkChanged: requestPaint()
            onRedChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const cx = width / 2, cy = root.pivotY - 1, R = root.scaleR;
                const rad = a => (a - 90) * Math.PI / 180;

                // the scale's arc, red from 0 VU up
                ctx.lineWidth = 1;
                ctx.strokeStyle = Colours.alpha(ink, 0.55);
                ctx.beginPath();
                ctx.arc(cx, cy, R, rad(root.angleForDb(-20)), rad(root.angleForDb(0)));
                ctx.stroke();
                const band = Tokens.sf(3);
                ctx.lineWidth = band;
                ctx.strokeStyle = red;
                ctx.beginPath();
                ctx.arc(cx, cy, R + band / 2 - 0.5, rad(root.angleForDb(0)), rad(root.angleForDb(3)));
                ctx.stroke();

                // ticks: long on the labelled marks
                const marks = [-20, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3];
                const labelled = [-20, -10, -5, -3, 0, 3];
                ctx.font = "bold " + legendPx + "px '" + Tokens.font.mono + "'";
                ctx.textAlign = "center";
                ctx.textBaseline = "middle";
                for (const db of marks) {
                    const a = rad(root.angleForDb(db));
                    const long = labelled.includes(db);
                    const r0 = R + 2, r1 = R + Tokens.sf(long ? 7 : 4);
                    ctx.strokeStyle = db > 0 ? red : Colours.alpha(ink, 0.8);
                    ctx.lineWidth = db === 0 ? 1.5 : 1;
                    ctx.beginPath();
                    ctx.moveTo(cx + r0 * Math.cos(a), cy + r0 * Math.sin(a));
                    ctx.lineTo(cx + r1 * Math.cos(a), cy + r1 * Math.sin(a));
                    ctx.stroke();
                    if (long) {
                        ctx.fillStyle = db > 0 ? red : ink;
                        const rl = R + root.legendOut;
                        ctx.fillText(db > 0 ? "+" + db : String(Math.abs(db)), cx + rl * Math.cos(a), cy + rl * Math.sin(a));
                    }
                }
            }
        }

        // the needle, swinging from the hidden pivot
        Rectangle {
            id: needle

            x: root.width / 2 - 1 - width / 2
            y: root.pivotY - 1 - height
            width: 1.5
            height: root.scaleR + Tokens.s(8)
            antialiasing: true
            transformOrigin: Item.Bottom
            rotation: root.angleFor(root.value)
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Colours.bright
                }
                GradientStop {
                    position: 0.45
                    color: Colours.alpha(Colours.bright, 0.9)
                }
                GradientStop {
                    position: 0.7
                    color: "transparent"
                }
            }
        }

        // cover strip over the pivot: channel, VU, peak lamp
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Tokens.s(16)
            color: Colours.plateRaised

            Rectangle {
                width: parent.width
                height: 1
                color: Colours.edgeStrong
            }
            Txt {
                anchors.left: parent.left
                anchors.leftMargin: Tokens.s(8)
                anchors.verticalCenter: parent.verticalCenter
                text: root.channel
                label: true
                color: Colours.coolant
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                anchors.centerIn: parent
                text: "VU"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            // peak lamp
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: Tokens.s(9)
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.s(6)
                height: Tokens.s(6)
                rotation: 45
                color: root.peak ? Colours.accent : Colours.surface1
                border.color: root.peak ? Colours.accent : Colours.overlay0
                border.width: 1
            }
        }
    }
}
