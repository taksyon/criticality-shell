// components/LevelRow.qml
import QtQuick
import qs.config
import qs.services

// A level set by hand on one line: an icon, the track and the reading (the
// control panel's volume, brightness and night warmth). Where the icon is
// a key too (`keyed`, the volume's mute) it says `struck`.
Row {
    id: root

    property string icon
    property color iconColour: Colours.label
    property bool keyed: false
    property string reading
    // the longest reading there can be: the track keeps its length as the
    // reading changes
    property string widest: reading
    readonly property real widestWidth: measure.implicitWidth
    // (less the tracking after its last letter)
    property real readingWidth: Math.max(Tokens.s(34), Math.ceil(widestWidth - measure.font.letterSpacing))
    // how wide the whole of it is
    required property real room
    property alias value: bar.value
    property alias overFrom: bar.overFrom
    property alias colour: bar.colour
    property alias detents: bar.detents
    property alias step: bar.step
    property alias dormant: bar.dormant
    readonly property LookSet look: Look.of(root)

    // what striking the icon does, in words, for a pointer resting on it
    property string tip

    signal moved(real value)
    signal struck

    spacing: Tokens.s(10)

    Item {
        id: glyph

        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(face.implicitWidth, root.look.touch)
        height: Math.max(face.implicitHeight, root.look.touch)
        activeFocusOnTab: root.look.plain && root.keyed
        Keys.enabled: root.look.plain
        Keys.onPressed: event => {
            if (Look.struck(event))
                root.struck();
        }

        // the key's own ground, in the plain look
        Rectangle {
            visible: root.look.plain && root.keyed
            anchors.fill: parent
            radius: Look.keyRadius
            color: strike.pressed ? Look.keyDown : strike.containsMouse ? Look.key : Colours.alpha(Look.key, 0)

            Behavior on color {
                enabled: root.visible
                CAnim {
                    duration: Tokens.anim.fast
                }
            }
            PlainRing {
                on: glyph.activeFocus
            }
        }
        Icon {
            id: face

            anchors.centerIn: parent
            text: root.icon
            size: 20
            color: root.iconColour
        }
        MouseArea {
            id: strike

            anchors.fill: parent
            enabled: root.keyed
            hoverEnabled: root.look.plain || root.tip !== ""
            cursorShape: root.keyed ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.struck()

            SetTip {
                want: root.tip !== "" && strike.containsMouse && !strike.pressed
                text: root.tip
            }
        }
    }
    RodBar {
        id: bar

        anchors.verticalCenter: parent.verticalCenter
        width: root.room - (root.look.touch > 0 ? glyph.width + root.spacing * 2 : Tokens.s(28) + Tokens.s(18)) - legend.width
        height: Tokens.s(14)
        cells: 30
        interactive: true
        marker: true
        onMoved: v => root.moved(v)
    }
    Txt {
        id: legend

        anchors.verticalCenter: parent.verticalCenter
        width: root.readingWidth
        horizontalAlignment: Text.AlignRight
        text: root.reading
        label: true
        color: root.look.text
        font.pixelSize: root.look.note

        Txt {
            id: measure

            visible: false
            text: root.widest
            label: true
            font.pixelSize: root.look.note
        }
    }
}
