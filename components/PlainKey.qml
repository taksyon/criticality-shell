// components/PlainKey.qml
import QtQuick
import qs.config
import qs.services

// Key in the plain look: a flat rounded button, filled with the active
// colour while it is lit. Only drawn: Key takes the click.
Rectangle {
    id: root

    property string icon
    property string text
    property int iconSize: 20
    property bool lit: false
    property bool alarm: false
    property bool hovered: false
    property bool pressed: false
    property bool focused: false
    property real rightRoom: 0
    readonly property color fill: alarm ? Look.alarm : hovered ? Look.activeHover : Look.active
    readonly property color ink: lit ? Look.ink : Look.text

    radius: Math.min(height / 2, Look.keyRadius)
    color: lit ? fill : pressed ? Look.keyDown : hovered ? Look.keyHover : Look.key
    // pressed, it gives a little
    scale: pressed ? 0.96 : 1

    Behavior on color {
        enabled: root.visible
        CAnim {
            duration: Tokens.anim.fast
        }
    }
    Behavior on scale {
        enabled: root.visible
        Anim {
            duration: Tokens.anim.fast
            easing.bezierCurve: Look.plain.curve
        }
    }

    PlainRing {
        on: root.focused
        round: root.radius
    }
    Row {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: -root.rightRoom / 2
        spacing: Tokens.s(6)

        Icon {
            id: glyph

            anchors.verticalCenter: parent.verticalCenter
            visible: root.icon !== ""
            text: root.icon
            size: root.iconSize
            fill: root.lit ? 1 : 0
            color: root.ink
        }
        Txt {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.text !== ""
            width: Math.min(implicitWidth, Math.max(0, root.width - Tokens.s(8) - root.rightRoom - (glyph.visible ? glyph.width + Tokens.s(6) : 0)))
            elide: Text.ElideRight
            text: root.text
            color: root.ink
            font.pixelSize: Look.plain.legend
        }
    }
}
