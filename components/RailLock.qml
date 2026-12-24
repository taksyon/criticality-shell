// components/RailLock.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// The lock of a console run out on a rail (Tokens.anim.rail): as it takes
// its last step home, its leading edge strobes in the accent, a band of
// light runs off that edge into the plate and the plate dims once, as if
// the power took the load. release() is the same, much fainter, as the
// motor takes hold to run it back in. The light is drawn on the plate's
// own outline, seen through a slot at its leading edge, so it has the
// plate's cut corners and its notch and lights nothing beside them. It takes no
// input: put it last beside the plate, over the plate's body, `plate`
// being that plate (a MachinedPlate along the top or the bottom of the
// frame, under the same parent) and `fade` what dims (the whole drawer;
// with none given nothing dims).
Item {
    id: root

    required property MachinedPlate plate
    // "top" or "bottom": the edge that leads on the way out, the one
    // away from the frame
    readonly property string edge: plate.edge === "top" ? "bottom" : "top"
    // where that edge is, down this item
    readonly property real lead: plate.y - y + (edge === "bottom" ? plate.height : 0)
    property color tone: Colours.accent
    property Item fade
    // the strobe's height, how far its band reaches into the plate, and the
    // dimming at the lock
    property real lit: 0
    property real band: 0
    property real dim: 0

    function hit(): void {
        clear();
        if (Tokens.anim.speed > 0)
            lock.restart();
    }
    function release(): void {
        clear();
        if (Tokens.anim.speed > 0)
            unlock.restart();
    }
    // an interrupted flash leaves its values where they were: never a
    // plate left dimmed, or its band lit
    function clear(): void {
        lock.stop();
        unlock.stop();
        lit = 0;
        band = 0;
        dim = 0;
    }

    z: 100
    visible: lit > 0 || band > 0 || dim > 0

    // on, a flick off, back on, and it dies away; the plate dims with the
    // first strike only
    SequentialAnimation {
        id: lock

        PropertyAction {
            target: root
            property: "lit"
            value: 1
        }
        PropertyAction {
            target: root
            property: "band"
            value: 1
        }
        PropertyAction {
            target: root
            property: "dim"
            value: 0.14
        }
        PauseAnimation {
            duration: 34 * Tokens.anim.speed
        }
        PropertyAction {
            target: root
            property: "lit"
            value: 0.25
        }
        PropertyAction {
            target: root
            property: "dim"
            value: 0
        }
        PauseAnimation {
            duration: 22 * Tokens.anim.speed
        }
        PropertyAction {
            target: root
            property: "lit"
            value: 0.9
        }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "lit"
                to: 0
                duration: 260 * Tokens.anim.speed
                easing.type: Easing.InQuad
            }
            NumberAnimation {
                target: root
                property: "band"
                to: 0
                duration: 200 * Tokens.anim.speed
                easing.type: Easing.OutQuad
            }
        }
    }
    SequentialAnimation {
        id: unlock

        PropertyAction {
            target: root
            property: "lit"
            value: 0.45
        }
        NumberAnimation {
            target: root
            property: "lit"
            to: 0
            duration: 120 * Tokens.anim.speed
            easing.type: Easing.OutQuad
        }
    }

    // the power taking the load
    Binding {
        when: root.fade !== null && root.dim > 0
        target: root.fade
        property: "opacity"
        value: 1 - root.dim
        restoreMode: Binding.RestoreBindingOrValue
    }
    // how far the band of light reaches into the plate
    readonly property real reach: Tokens.s(28)
    // the plate's outline a hair inside itself, closed: the line the
    // strobe is drawn along, so that all of its width is on the plate
    readonly property var rim: {
        const o = plate.geo.outline;
        const pts = Geom.inset(o.slice(0, o.length - 1), Tokens.s(1));
        return pts.concat([pts[0]]);
    }

    // light run off the leading edge into the plate, fading as it goes
    Slot {
        deep: root.reach
        opacity: root.band * 0.22

        ShapePath {
            strokeWidth: -1
            // the outline's own way up: the frame at 0, the leading edge
            // `out` from it
            fillGradient: LinearGradient {
                x1: 0
                y1: root.plate.out
                x2: 0
                y2: root.plate.out - root.reach

                GradientStop {
                    position: 0
                    color: root.tone
                }
                GradientStop {
                    position: 1
                    color: "transparent"
                }
            }

            PathPolyline {
                path: root.plate.geo.outline
            }
        }
    }
    // the edge's strobe: a line along the leading edge, down into its
    // notch and a little way round its corners
    Slot {
        deep: Tokens.s(8)
        opacity: root.lit

        ShapePath {
            fillColor: "transparent"
            strokeColor: Qt.lighter(root.tone, 1.25)
            strokeWidth: Tokens.s(2)
            joinStyle: ShapePath.MiterJoin

            PathPolyline {
                path: root.rim
            }
        }
    }

    // The plate's outline, of which only the `deep` px next to its leading
    // edge are seen: what is put in it is drawn in the outline's own
    // coordinates (Geom.plate()), laid on the screen as the plate is.
    component Slot: Item {
        id: slot

        property real deep
        default property alias paths: shape.data

        y: root.lead - (root.edge === "bottom" ? deep : 0)
        width: root.width
        height: deep
        clip: true

        Shape {
            id: shape

            x: root.plate.x - root.x
            y: root.plate.y - root.y - slot.y
            width: root.plate.width
            height: root.plate.height
            preferredRendererType: Shape.CurveRenderer

            transform: Scale {
                origin.x: root.plate.width / 2
                origin.y: root.plate.height / 2
                xScale: root.plate.flipX
                yScale: root.plate.flipY
            }
        }
    }
}
