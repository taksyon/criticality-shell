// components/Key.qml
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
    // what it does, in words, once the pointer has rested on it. Every key
    // with no legend has one (check_static looks).
    property string tip
    property bool lit: false
    property bool latch: false
    property bool led: false
    // the LED alight with the key up: something to see behind it
    property bool ledLit: false
    property color lamp: Colours.hazard
    property real cut: Tokens.s(6)
    property int iconSize: 20
    property real fontSize: Tokens.font.small
    // the legend as written, not in capitals (π, xʸ, sin)
    property bool asWritten: false
    // A key to be found at a glance on a panel worked at length (the
    // assistant's): its legend in the text colour and not the label's, its
    // rim a step stronger, and dimmed less while it can't be pressed.
    property bool strong: false
    readonly property bool pressed: mouse.pressed
    readonly property bool hovered: mouse.containsMouse
    // its glyph is a ✕ (it shuts, removes or dismisses), and the pointer
    // is on it: the ✕ glows red
    readonly property bool crossed: icon === "close"
    readonly property bool crossHot: crossed && hovered && enabled && !lit
    // how far the cap stands off its skirt, and so how far it can go down
    readonly property real skirt: Tokens.s(3)
    readonly property real travel: !enabled ? 0 : pressed ? skirt : (latch && lit) ? Math.round(skirt * 2 / 3) : 0

    readonly property bool both: icon.length > 0 && text.length > 0
    readonly property real glyphGap: Tokens.s(6)
    readonly property LookSet look: Look.of(root)

    // room kept clear at the cap's right end, for a mark of the caller's
    // there (a caret): the legend and glyph are centred in the rest
    property real rightRoom: 0

    signal clicked

    // the keyboard's way to it, in the plain look
    activeFocusOnTab: look.plain && enabled
    Keys.enabled: look.plain
    Keys.onPressed: event => {
        if (Look.struck(event))
            byHand();
    }
    function byHand(): void {
        Sounds.play("key-down");
        clicked();
    }

    // a text key is as wide and tall as its legend needs, at any font scale
    implicitWidth: text.length > 0 ? Math.max(Tokens.s(48), Math.ceil(legend.implicitWidth) + Tokens.s(16) + (both ? glyph.width + glyphGap : 0)) : Tokens.s(48)
    implicitHeight: text.length > 0 ? Math.max(Tokens.s(40), Math.ceil(legend.implicitHeight) + Tokens.s(14) + skirt) : Tokens.s(40)
    opacity: enabled ? 1 : strong ? 0.5 : 0.35

    Loader {
        active: root.look.plain
        anchors.fill: parent
        sourceComponent: PlainKey {
            icon: root.icon
            text: root.text
            iconSize: root.iconSize
            lit: root.lit
            alarm: Qt.colorEqual(root.lamp, Colours.accent)
            hovered: root.hovered
            pressed: root.pressed
            focused: root.activeFocus
            rightRoom: root.rightRoom
        }
    }

    // the skirt the cap sits on
    CutBox {
        visible: !root.look.plain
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

        visible: !root.look.plain
        width: parent.width
        height: parent.height - root.skirt
        y: root.travel

        Behavior on y {
            Anim {
                duration: Tokens.anim.fast
            }
        }

        CutBox {
            // (the names: for the rig, to read what a key looks like)
            objectName: "keyFace"
            anchors.fill: parent
            tl: root.cut
            br: root.cut
            color: root.pressed ? Colours.surface0 : root.lit ? Colours.lampFill(root.lamp) : Colours.plateRaised
            borderColor: root.lit ? root.lamp : root.hovered ? (root.strong ? Colours.engraving : Colours.edgeStrong) : root.strong ? Colours.edgeStrong : Colours.edge
        }

        Rectangle {
            visible: root.led
            x: root.cut + Tokens.s(4)
            y: Tokens.s(4)
            width: parent.width - root.cut * 2 - Tokens.s(4) * 2
            height: 2
            color: root.lit || root.ledLit ? root.lamp : root.strong ? Colours.edgeStrong : Colours.surface1

            Behavior on color {
                CAnim {
                    duration: Tokens.anim.fast
                }
            }
        }

        Icon {
            id: glyph

            objectName: "keyGlyph"
            anchors.centerIn: parent
            anchors.verticalCenterOffset: root.led ? 2 : 0
            // with a legend too: the two side by side, centred together
            anchors.horizontalCenterOffset: (root.both ? -(legend.width + root.glyphGap) / 2 : 0) - root.rightRoom / 2
            visible: root.icon.length > 0
            text: root.icon
            size: root.iconSize
            fill: root.lit ? 1 : 0
            color: root.lit ? Qt.lighter(root.lamp, 1.15) : root.crossHot ? Colours.accent : root.hovered ? Colours.bright : Colours.text

            // a ✕ glows red under the pointer (CrossGlow)
            Loader {
                active: root.crossed
                sourceComponent: CrossGlow {
                    mark: glyph
                    on: root.crossHot
                }
            }
        }

        Txt {
            id: legend

            objectName: "keyLegend"
            anchors.centerIn: parent
            anchors.verticalCenterOffset: root.led ? 2 : 0
            anchors.horizontalCenterOffset: (root.both ? (glyph.width + root.glyphGap) / 2 : 0) - root.rightRoom / 2
            // a key set narrower than its legend: elided inside the cap,
            // not spilling over its edges
            width: Math.min(implicitWidth, Math.max(0, cap.width - Tokens.s(6) - root.rightRoom - (root.both ? glyph.width + root.glyphGap : 0)))
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            visible: root.text.length > 0
            text: root.text
            label: true
            font.capitalization: root.asWritten ? Font.MixedCase : Font.AllUppercase
            color: root.lit ? Qt.lighter(root.lamp, 1.2) : root.hovered ? Colours.bright : root.strong ? Colours.text : Colours.label
            font.pixelSize: root.fontSize
            font.weight: Font.Bold
        }
    }

    // (made while the pointer is on it: a tip for every key of the shell
    // would be a popup each)
    Loader {
        active: root.tip !== "" && root.hovered

        sourceComponent: SetTip {
            parent: root
            want: root.hovered && !root.pressed
            text: root.tip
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
