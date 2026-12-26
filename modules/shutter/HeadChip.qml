// modules/shutter/HeadChip.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// A small chip in the darkroom's header: a glyph and a word, lit under the
// pointer (KEYS, which only shows a card, and the key to and from
// fullscreen).
Item {
    id: root

    property string icon: ""
    property string text: ""
    readonly property bool on: hover.hovered
    signal clicked

    width: face.width + Tokens.s(14)
    height: Tokens.s(18)

    CutBox {
        anchors.fill: parent
        tl: Tokens.s(4)
        br: Tokens.s(4)
        color: root.on ? Colours.alpha(Colours.accent, 0.2) : Colours.crust
        borderColor: root.on ? Colours.accent : Colours.edge
    }
    Row {
        id: face

        anchors.centerIn: parent
        spacing: Tokens.s(5)

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            text: root.icon
            size: 12
            color: root.on ? Colours.bright : Colours.label
        }
        Txt {
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            label: true
            color: root.on ? Colours.bright : Colours.label
            font.pixelSize: Tokens.font.tiny
        }
    }
    HoverHandler {
        id: hover
    }
    TapHandler {
        onTapped: root.clicked()
    }
}
