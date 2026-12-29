// components/ChipKey.qml
import QtQuick
import qs.config
import qs.services

// A chip to press: a word in a small box with its corners cut, lit while
// `on`, that only changes its light under the pointer and plays one sound.
// For what is too small, or too many in a row, for a Key or a SetButton: a
// filter, a folder, a stroke's weight. Not for a row of a list, nor a link.
Item {
    id: root

    property string text
    // the one picked, or in force
    property bool on: false
    // the sound of a press: "tick" sets something, "tab" goes somewhere
    property string sound: "tick"
    // a plain rectangle, sharp at any place on the screen
    property bool square: false
    property color color: on ? Colours.alpha(Colours.coolant, 0.25) : hovered ? Colours.surface0 : Colours.base
    property color borderColor: on ? Colours.coolant : Colours.edge
    property color ink: on ? Colours.bright : Colours.label
    // for the corners to cut (box.tl), and the word's own ways (word.label,
    // word.elide): what is not said here is CutBox's and Txt's
    property alias box: box
    property alias word: word
    property alias cursorShape: area.cursorShape
    readonly property bool hovered: area.containsMouse

    signal clicked

    implicitWidth: word.implicitWidth + Tokens.s(16)
    implicitHeight: word.implicitHeight + Tokens.s(8)

    CutBox {
        id: box

        anchors.fill: parent
        visible: !root.square
        color: root.color
        borderColor: root.borderColor
    }
    Rectangle {
        anchors.fill: parent
        visible: root.square
        color: root.color
        border.width: 1
        border.color: root.borderColor
    }
    Txt {
        id: word

        anchors.centerIn: parent
        text: root.text
        color: root.ink
        font.pixelSize: Tokens.font.tiny
    }
    MouseArea {
        id: area

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            Sounds.play(root.sound);
            root.clicked();
        }
    }
}
