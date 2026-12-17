import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services

// A control-board panel: a cut-corner plate (square at the top left, where
// the coloured tab sits), a wide-tracked title, a dim tag on the right, a
// pair of bolts, and a body that takes the children. Sizes itself to its
// content.
//
// `lockable` fits a small latching lock key in the header, as on the
// dashboard: whatever holds the panel (the popout drawer) sets `locked` and
// answers lockRequested.
Item {
    id: root

    property string title
    property string tag
    property color accent: Colours.accent
    property int padding: 14
    default property alias content: body.data
    readonly property int headerHeight: 34
    property bool lockable: false
    property bool locked: false

    // a key in the header (an icon's name), for what the panel offers:
    // opening its full view, closing it
    property string action

    signal lockRequested(bool on)
    signal actionRequested

    implicitWidth: Math.max(body.childrenRect.width + padding * 2, header.implicitWidth)
    implicitHeight: headerHeight + body.childrenRect.height + padding * 2

    // the top-right cut, and the header clears it
    readonly property real cut: 14

    CutBox {
        anchors.fill: parent
        tr: root.cut
        bl: 8
        color: Colours.plate
        borderColor: Colours.edge
    }

    Item {
        id: header

        width: parent.width
        height: root.headerHeight
        implicitWidth: titleText.implicitWidth + tagText.implicitWidth + 64 + (root.lockable ? lockKey.width + 8 : 0) + (actionKey.visible ? actionKey.width + 8 : 0)

        Rectangle {
            width: 3
            height: parent.height
            color: root.accent
        }
        Txt {
            id: titleText

            x: 16
            anchors.verticalCenter: parent.verticalCenter
            text: root.title
            color: Colours.text
            font.pixelSize: Tokens.font.body
            font.letterSpacing: Tokens.font.trackingWide
            font.capitalization: Font.AllUppercase
        }
        Txt {
            id: tagText

            anchors.right: actionKey.visible ? actionKey.left : lockKey.visible ? lockKey.left : parent.right
            anchors.rightMargin: actionKey.visible || lockKey.visible ? 8 : root.cut + 6
            anchors.verticalCenter: parent.verticalCenter
            text: root.tag
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Key {
            id: actionKey

            visible: root.action.length > 0
            anchors.right: lockKey.visible ? lockKey.left : parent.right
            anchors.rightMargin: lockKey.visible ? 6 : root.cut + 4
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            width: 26
            height: root.headerHeight - 10
            cut: 4
            icon: root.action
            iconSize: 14
            onClicked: root.actionRequested()
        }
        // the lock: a latching key that keeps the panel out
        Key {
            id: lockKey

            visible: root.lockable
            anchors.right: parent.right
            anchors.rightMargin: root.cut + 4
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            width: 22
            height: root.headerHeight - 10
            cut: 4
            latch: true
            lit: root.locked
            icon: root.locked ? "lock" : "lock_open"
            iconSize: 12
            onClicked: root.lockRequested(!root.locked)
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.edge
        }
    }

    Item {
        id: body

        x: root.padding
        y: root.headerHeight + root.padding
        width: root.width - root.padding * 2
        height: childrenRect.height
    }

    // two bolts in the bottom-right corner
    Repeater {
        model: 2

        Rectangle {
            required property int index

            x: root.width - 9 - index * 9
            y: root.height - 9
            width: 4
            height: 4
            rotation: 45
            color: Colours.surface1
            border.color: Colours.overlay0
            border.width: 0.6
        }
    }
}
