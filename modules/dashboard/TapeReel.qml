// modules/dashboard/TapeReel.qml
import QtQuick
import qs.config
import qs.services

// One reel of a tape deck: a hex hub, three spoke windows cut in the flange,
// and the pack of tape wound on it. `fill` (0..1) is how much tape it holds.
// It turns at constant tape speed, as a real transport does: the emptier
// reel spins faster.
Item {
    id: root

    property real fill: 0.5
    property bool running: false
    // tape speed in px a second
    property real tapeSpeed: Tokens.sf(36)
    property real angle: 0
    readonly property real hubR: width * 0.16
    readonly property real packR: hubR + (width * 0.47 - hubR) * Math.max(0, Math.min(1, fill))

    implicitWidth: Tokens.s(120)
    implicitHeight: Tokens.s(120)

    FrameAnimation {
        running: root.running && root.visible
        // tape speed v = w * r: degrees a second at this pack radius.
        // Counter-clockwise: the tape runs left to right off the bottom of
        // the packs, so both reels turn that way, the supply paying out and
        // the take-up winding on
        onTriggered: root.angle = (root.angle - frameTime * root.tapeSpeed / Math.max(root.hubR, root.packR) * 180 / Math.PI) % 360
    }

    // the wound tape
    Canvas {
        id: pack

        anchors.fill: parent
        property real r: root.packR
        onRChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const c = width / 2;
            ctx.fillStyle = "#1a1410";
            ctx.beginPath();
            ctx.arc(c, c, r, 0, Math.PI * 2);
            ctx.fill();
            // winding striations
            ctx.strokeStyle = "rgba(255, 181, 71, 0.07)";
            ctx.lineWidth = 1;
            const pitch = Tokens.sf(3);
            for (let rr = root.hubR + pitch; rr < r; rr += pitch) {
                ctx.beginPath();
                ctx.arc(c, c, rr, 0, Math.PI * 2);
                ctx.stroke();
            }
        }
    }

    // flange with spoke windows, and the hub; this part turns
    Canvas {
        anchors.fill: parent
        rotation: root.angle
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const c = width / 2, R = width * 0.49;
            ctx.strokeStyle = Colours.edgeStrong;
            ctx.lineWidth = 1.5;
            ctx.beginPath();
            ctx.arc(c, c, R, 0, Math.PI * 2);
            ctx.stroke();

            // three trapezoid windows through the flange
            ctx.strokeStyle = Colours.alpha(Colours.text, 0.25);
            ctx.lineWidth = 1;
            for (let i = 0; i < 3; i++) {
                const a = i * Math.PI * 2 / 3;
                const a0 = a - 0.42, a1 = a + 0.42;
                const r0 = root.hubR + Tokens.sf(8), r1 = R - Tokens.sf(6);
                ctx.beginPath();
                ctx.moveTo(c + r0 * Math.cos(a0 + 0.12), c + r0 * Math.sin(a0 + 0.12));
                ctx.lineTo(c + r1 * Math.cos(a0), c + r1 * Math.sin(a0));
                ctx.lineTo(c + r1 * Math.cos(a1), c + r1 * Math.sin(a1));
                ctx.lineTo(c + r0 * Math.cos(a1 - 0.12), c + r0 * Math.sin(a1 - 0.12));
                ctx.closePath();
                ctx.stroke();
            }

            // hex hub with drive dogs
            ctx.fillStyle = Colours.surface1;
            ctx.strokeStyle = Colours.overlay0;
            ctx.beginPath();
            for (let i = 0; i < 6; i++) {
                const a = Math.PI / 3 * i;
                const x = c + root.hubR * Math.cos(a), y = c + root.hubR * Math.sin(a);
                if (i === 0)
                    ctx.moveTo(x, y);
                else
                    ctx.lineTo(x, y);
            }
            ctx.closePath();
            ctx.fill();
            ctx.stroke();
            ctx.fillStyle = Colours.crust;
            ctx.fillRect(c - Tokens.sf(3), c - root.hubR * 0.7, Tokens.sf(6), root.hubR * 1.4);
            ctx.fillStyle = Colours.hazard;
            ctx.fillRect(c - Tokens.sf(1.5), c - root.hubR + 2, Tokens.sf(3), Tokens.sf(4));
        }
    }
}
