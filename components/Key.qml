import QtQuick
import qs.config
import qs.services

// A hardware push key: a cut-corner cap on a dark skirt, so it stands
// proud of the panel. Pressing drives it down onto the skirt; a `latch` key
// stays down while `lit`, like a latching selector. Shows an icon (Material
// Symbols) or text, and an optional LED strip along its top.
Item {
    id: root

    property string icon
    property string text
    property bool lit: false
    property bool latch: false
    property bool led: false
    property color lamp: Colours.hazard
    property real cut: Tokens.s(6)
    property int iconSize: 20
    property real fontSize: Tokens.font.small
    // the legend as written, not in capitals (π, xʸ, sin)
    property bool asWritten: false
    readonly property bool pressed: mouse.pressed
    readonly property bool hovered: mouse.containsMouse
    // how far the cap stands off its skirt, and so how far it can go down
    readonly property real skirt: Tokens.s(3)
    readonly property real travel: !enabled ? 0 : pressed ? skirt : (latch && lit) ? Math.round(skirt * 2 / 3) : 0

    signal clicked

    implicitWidth: Tokens.s(48)
    implicitHeight: Tokens.s(40)
    opacity: enabled ? 1 : 0.35

    // the skirt the cap sits on
    CutBox {
        y: root.skirt
        width: parent.width
        height: parent.height - root.skirt
        tl: root.cut
        br: root.cut
        color: Colours.crust
        borderColor: Colours.edge
    }

    Item {
        id: cap

        width: parent.width
        height: parent.height - root.skirt
        y: root.travel

        Behavior on y {
            Anim { duration: Tokens.anim.fast }
        }

        CutBox {
            anchors.fill: parent
            tl: root.cut
            br: root.cut
            metal: "cap"
            color: root.pressed ? Colours.surface0 : root.lit ? Colours.lampFill(root.lamp) : Colours.plateRaised
            borderColor: root.lit ? root.lamp : root.hovered ? Colours.edgeStrong : Colours.edge
        }

        Rectangle {
            visible: root.led
            x: root.cut + Tokens.s(4)
            y: Tokens.s(4)
            width: parent.width - root.cut * 2 - Tokens.s(4) * 2
            height: 2
            color: root.lit ? root.lamp : Colours.surface1

            Behavior on color {
                CAnim { duration: Tokens.anim.fast }
            }
        }

        Icon {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: root.led ? 2 : 0
            visible: root.icon.length > 0
            text: root.icon
            size: root.iconSize
            fill: root.lit ? 1 : 0
            color: root.lit ? Qt.lighter(root.lamp, 1.15) : root.hovered ? Colours.bright : Colours.text
        }

        Txt {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: root.led ? 2 : 0
            visible: root.text.length > 0
            text: root.text
            label: true
            font.capitalization: root.asWritten ? Font.MixedCase : Font.AllUppercase
            color: root.lit ? Qt.lighter(root.lamp, 1.2) : root.hovered ? Colours.bright : Colours.label
            font.pixelSize: root.fontSize
            font.weight: Font.Bold
        }
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        onPressed: Sounds.play("key-down")
        onReleased: Sounds.play("key-up")
        onClicked: root.clicked()
    }
}
