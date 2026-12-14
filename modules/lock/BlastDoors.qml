import QtQuick
import qs.config
import qs.services
import qs.components

// Containment doors: two plates that slide in from the top and bottom and
// meet across the middle of the screen, hazard-striped along the seam.
// `shut` runs from 0 (open, the desktop shows) to 1 (sealed).
Item {
    id: root

    property real shut: 1
    readonly property real half: Math.ceil(height / 2)

    anchors.fill: parent

    component Door: Item {
        id: door

        property bool lower

        width: root.width
        height: root.half

        Rectangle {
            anchors.fill: parent
            color: Colours.crust
        }

        // panel seams and a fine survey grid, engraved into the plate
        Canvas {
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const grid = 48;
                ctx.strokeStyle = Colours.alpha(Colours.text, 0.035);
                ctx.lineWidth = 1;
                ctx.beginPath();
                for (let x = (width / 2) % grid; x < width; x += grid) {
                    ctx.moveTo(Math.round(x) + 0.5, 0);
                    ctx.lineTo(Math.round(x) + 0.5, height);
                }
                // rows count from the seam, so both doors line up across it
                for (let d = grid; d < height; d += grid) {
                    const y = door.lower ? d : height - d;
                    ctx.moveTo(0, Math.round(y) + 0.5);
                    ctx.lineTo(width, Math.round(y) + 0.5);
                }
                ctx.stroke();

                // heavier plate joints every few rows
                ctx.strokeStyle = Colours.alpha(Colours.text, 0.07);
                ctx.beginPath();
                for (let d = grid * 4; d < height; d += grid * 4) {
                    const y = door.lower ? d : height - d;
                    ctx.moveTo(0, Math.round(y) + 0.5);
                    ctx.lineTo(width, Math.round(y) + 0.5);
                }
                ctx.stroke();
            }
        }

        // the leading edge: a steel lip, then hazard striping
        Rectangle {
            y: door.lower ? 0 : parent.height - height
            width: parent.width
            height: 26
            color: Colours.surface0
        }
        HazardStripes {
            y: door.lower ? 4 : parent.height - height - 4
            width: parent.width
            height: 18
            stripe: 14
            colour: Colours.alpha(Colours.hazard, 0.85)
            gapColour: Colours.crust
        }
        Rectangle {
            y: door.lower ? 25 : parent.height - 26
            width: parent.width
            height: 1
            color: Colours.edgeStrong
        }
    }

    Door {
        y: -root.half * (1 - root.shut)
    }

    Door {
        lower: true
        y: root.height - root.half + root.half * (1 - root.shut)
    }
}
