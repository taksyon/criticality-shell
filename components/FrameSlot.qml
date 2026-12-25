// components/FrameSlot.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// A lit slot machined into the right frame (or, `across`, lying along the
// top frame), which brings a drawer out when clicked: a strip lit from its middle, like a lamp behind it; shining softly at rest,
// brighter under the pointer, fully lit while `lit`,
// flashing while `flashing`. Its light spreads a little along the frame.
// Dark (border.tools "dark"): unlit at rest, no more than the slot's own
// engraving; lit softly while its edge is `awake`, fully under the pointer,
// while `open` and while it wants looking at (`caution`, `flashing`).
// What is merely going on (`lit`: unread events, a running timer) lights
// nothing then.
Item {
    id: handle

    // the frame's thickness there
    required property real thickness
    // lying along a top frame rather than standing in the right one
    property bool across: false
    property bool on: true
    property color lamp: Colours.hazard
    // fully lit (what it opens is out, or wants looking at)
    property bool lit: false
    // flashing, for something urgent
    property bool flashing: false
    // what it opens is out
    property bool open: false
    // wants looking at, steadily (dark: the only steady light there is)
    property bool caution: false
    // dark: the pointer is against this edge of the frame
    property bool awake: false
    readonly property bool dark: FrameTools.dark
    readonly property real glow: {
        if (!on)
            return 0;
        if (flashing && !flash.phase)
            return dark ? 0 : 0.15;
        if (dark)
            return flashing || open || caution || grip.pressed || grip.containsMouse ? 1 : awake ? 0.6 : 0;
        return lit ? 1 : grip.pressed ? 1 : grip.containsMouse ? 0.78 : 0.5;
    }

    readonly property bool hovered: grip.containsMouse

    signal clicked

    // zero-sized when off, so the input mask lets the edge through
    width: !on ? 0 : across ? Tokens.s(56) : thickness
    height: !on ? 0 : across ? thickness : Tokens.s(56)
    // its length, and its depth into the frame
    readonly property real length: across ? width : height
    readonly property real depth: across ? height : width

    // its light, spread along the frame above and below the slot: a
    // radial fade kept inside the frame, so it never lies over the
    // windows beside it; fainter at rest, none in a flash's dark half
    Shape {
        id: glowShape

        visible: handle.on
        x: handle.width / 2 - width / 2
        y: handle.height / 2 - height / 2
        width: handle.across ? handle.width + Tokens.s(40) : handle.width
        height: handle.across ? handle.height : handle.height + Tokens.s(40)
        opacity: Math.max(0, handle.glow - 0.15) / 0.85
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: glowShape.width / 2
                centerY: glowShape.height / 2
                centerRadius: Math.max(glowShape.width, glowShape.height) / 2
                focalX: centerX
                focalY: centerY

                GradientStop {
                    position: 0
                    color: Colours.alpha(handle.lamp, 0.5)
                }
                GradientStop {
                    position: 0.4
                    color: Colours.alpha(handle.lamp, 0.16)
                }
                GradientStop {
                    position: 1
                    color: "transparent"
                }
            }

            PathRectangle {
                x: 0
                y: 0
                width: glowShape.width
                height: glowShape.height
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: 160
            }
        }
    }

    // the slot machined into the frame, and the strip lit in it
    Rectangle {
        visible: handle.on
        anchors.centerIn: parent
        width: handle.across ? parent.width - Tokens.s(20) : Math.min(Tokens.s(4), parent.width - 2)
        height: handle.across ? Math.min(Tokens.s(4), parent.height - 2) : parent.height - Tokens.s(20)
        color: Colours.surface0
        border.color: Colours.edge
        border.width: 1

        // lit from the middle: hot there, falling off to the ends
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            opacity: handle.dark ? handle.glow : 0.4 + 0.6 * handle.glow
            gradient: Gradient {
                orientation: handle.across ? Gradient.Horizontal : Gradient.Vertical

                GradientStop {
                    position: 0
                    color: Colours.alpha(handle.lamp, 0.3)
                }
                GradientStop {
                    position: 0.5
                    color: Qt.lighter(handle.lamp, 1.45)
                }
                GradientStop {
                    position: 1
                    color: Colours.alpha(handle.lamp, 0.3)
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: 160
                }
            }
        }
    }
    // end stops above and below it
    Repeater {
        model: handle.on ? 2 : 0

        Rectangle {
            required property int index

            x: handle.across ? (index === 0 ? Tokens.s(3) : handle.width - width - Tokens.s(3)) : (handle.width - width) / 2
            y: handle.across ? (handle.height - height) / 2 : index === 0 ? Tokens.s(3) : handle.height - height - Tokens.s(3)
            width: Tokens.s(4)
            height: Tokens.s(4)
            rotation: 45
            color: Colours.surface1
            border.color: Colours.overlay0
            border.width: 0.6
        }
    }

    Timer {
        id: flash

        property bool phase: true

        running: handle.on && handle.flashing
        interval: 520
        repeat: true
        onRunningChanged: phase = true
        onTriggered: phase = !phase
    }

    MouseArea {
        id: grip

        anchors.fill: parent
        enabled: handle.on
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: handle.clicked()
    }
}
