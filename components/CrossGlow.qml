// components/CrossGlow.qml
import QtQuick
import QtQuick.Shapes
import qs.config
import qs.services

// The red light of a ✕: the mark of a key that shuts, removes or dismisses
// glows alarm red while the pointer is on its key. It lies behind its
// glyph (`mark`, the Icon it is written in, whose text is "close") and
// reaches a little past it, a radial fade in `tone`; `on` is the pointer on
// the key. At rest it is not drawn at all, and it fades in and out on
// Tokens.anim.fast, only while its glyph is shown. `Cross` is a ✕ with one;
// the keys that take their glyph by name (Key, SetButton, SetToolButton,
// HoldButton) lay one behind theirs when the name is "close".
Item {
    id: root

    property Item mark: parent
    property bool on: false
    property color tone: Colours.accent
    // how lit it is, 0 to 1
    property real lit: on ? 1 : 0

    objectName: "crossGlow"
    x: Math.round(((mark?.width ?? 0) - width) / 2)
    y: Math.round(((mark?.height ?? 0) - height) / 2)
    z: -1
    width: Math.round(Math.max(mark?.width ?? 0, mark?.height ?? 0) * 2.4)
    height: width
    visible: lit > 0
    opacity: lit

    Behavior on lit {
        // only while shown: hidden, it would still redraw the window
        enabled: root.mark?.visible ?? false
        NumberAnimation {
            duration: Tokens.anim.fast
        }
    }

    Shape {
        id: light

        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: light.width / 2
                centerY: light.height / 2
                centerRadius: light.width / 2
                focalX: centerX
                focalY: centerY

                GradientStop {
                    position: 0
                    color: Colours.alpha(root.tone, 0.6)
                }
                GradientStop {
                    position: 0.45
                    color: Colours.alpha(root.tone, 0.2)
                }
                GradientStop {
                    position: 1
                    color: "transparent"
                }
            }

            PathRectangle {
                width: light.width
                height: light.height
            }
        }
    }
}
