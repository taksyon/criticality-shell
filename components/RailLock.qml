// components/RailLock.qml
import QtQuick
import qs.config
import qs.services

// The lock of a console run out on a rail (Tokens.anim.rail): as it takes
// its last step home, its leading edge strobes in the accent, a band of
// light runs off that edge into the plate and the plate dims once, as if
// the power took the load. release() is the same, much fainter, as the
// motor takes hold to run it back in. It takes no input: put it last
// inside the plate, over the plate's body, `edge` being its leading edge,
// `fade` what dims (the whole plate) and the insets the corners cut off
// that edge, left and right.
Item {
    id: root

    // "top" or "bottom": the edge that leads on the way out
    property string edge: "bottom"
    property color tone: Colours.accent
    property Item fade
    property real insetStart: 0
    property real insetEnd: 0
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
    // light run off the leading edge into the plate, fading as it goes
    Rectangle {
        width: parent.width
        height: Tokens.s(28)
        y: root.edge === "top" ? 0 : parent.height - height
        opacity: root.band * 0.22
        gradient: Gradient {
            GradientStop {
                position: 0
                color: root.edge === "top" ? root.tone : "transparent"
            }
            GradientStop {
                position: 1
                color: root.edge === "top" ? "transparent" : root.tone
            }
        }
    }
    // the edge's strobe
    Rectangle {
        x: root.insetStart
        width: parent.width - root.insetStart - root.insetEnd
        height: Tokens.s(2)
        y: root.edge === "top" ? 0 : parent.height - height
        color: Qt.lighter(root.tone, 1.25)
        opacity: root.lit
    }
}
