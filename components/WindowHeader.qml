// components/WindowHeader.qml
import QtQuick
import qs.config
import qs.services

// The head of an app window: a coloured bar at the left, the window's name,
// a small line under it that says how things stand, and its keys at the
// right (whatever is written inside it, in a row). It lies at the top of the
// pane it is in, 20 in from the sides; what is under it goes from its foot.
// The line and the name are cut short with dots before they reach the keys:
// at a window's least width they ran under them.
Item {
    id: root

    objectName: "windowHeader"

    property string title
    property string line
    // the bar's colour, and the line's, where that is another
    property color tone: Colours.coolant
    property color ink: tone
    // between the words and the keys, and between one key and the next
    property real gap: Tokens.t(12)
    property alias spacing: keyRow.spacing
    // the two texts themselves, for a name to be found by or another way of
    // cutting them short
    property alias heading: headingTxt
    property alias status: statusTxt
    default property alias keys: keyRow.data

    x: Tokens.t(20)
    y: Tokens.t(16)
    width: parent.width - Tokens.t(40)
    height: Tokens.t(44)
    // (just what it holds, for a header lower than a window's)
    implicitHeight: Math.max(words.implicitHeight, keyRow.implicitHeight)

    Rectangle {
        width: Tokens.t(4)
        height: parent.height
        color: root.tone
    }
    Column {
        id: words

        x: Tokens.t(14)
        width: Math.max(0, keyRow.x - x - root.gap)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.t(3)

        Txt {
            id: headingTxt

            width: parent.width
            elide: Text.ElideRight
            text: root.title
            color: Colours.bright
            font.pixelSize: Tokens.font.large
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.trackingWide
        }
        Txt {
            id: statusTxt

            width: parent.width
            elide: Text.ElideRight
            text: root.line
            label: true
            color: root.ink
            font.pixelSize: Tokens.font.tiny
        }
    }
    Row {
        id: keyRow

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.t(8)
    }
}
