// components/Panel.qml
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
    property int padding: Tokens.s(14)
    default property alias content: body.data
    readonly property int headerHeight: Tokens.s(34)
    property bool lockable: false
    property bool locked: false

    // a key in the header (an icon's name), for what the panel offers:
    // opening its full view, closing it
    property string action
    // what it does, in words, for a pointer resting on it
    property string actionTip: "Open the whole of it in its own window"

    signal lockRequested(bool on)
    signal actionRequested

    implicitWidth: Math.max(body.childrenRect.width + padding * 2, header.implicitWidth)
    implicitHeight: headerHeight + body.childrenRect.height + padding * 2

    // the top-right cut, and the header clears it
    readonly property real cut: Tokens.s(14)
    // the plate itself, for a window drawn as this panel to take its
    // outline (AppWindow's shapePlate)
    readonly property CutBox plate: plateBox

    CutBox {
        id: plateBox

        anchors.fill: parent
        tr: root.cut
        bl: Tokens.s(8)
        color: Colours.plate
        borderColor: Colours.edge
    }

    Item {
        id: header

        width: parent.width
        height: root.headerHeight
        implicitWidth: titleText.implicitWidth + tagMetrics.advanceWidth + Tokens.s(64) + (root.lockable ? lockKey.width + Tokens.s(8) : 0) + (actionKey.visible ? actionKey.width + Tokens.s(8) : 0)
        // what the keys and the cut corner take up on the right of the tag
        readonly property real keysWidth: tagText.anchors.rightMargin + (actionKey.visible ? actionKey.width + actionKey.anchors.rightMargin : 0) + (lockKey.visible ? lockKey.width + lockKey.anchors.rightMargin : 0)

        Rectangle {
            width: Tokens.s(3)
            height: parent.height
            color: root.accent
        }
        Txt {
            id: titleText

            x: Tokens.s(16)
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
            anchors.rightMargin: actionKey.visible || lockKey.visible ? Tokens.s(8) : root.cut + Tokens.s(6)
            anchors.verticalCenter: parent.verticalCenter
            // gives way to the title where the two don't fit: it closes up
            // its tracking first, and only then elides (measured apart from
            // the text itself, whose letterSpacing this sets)
            readonly property real room: Math.max(0, parent.width - header.keysWidth - titleText.x - titleText.implicitWidth - Tokens.s(10))
            readonly property bool tight: tagMetrics.advanceWidth > room

            width: tight ? room : undefined
            elide: tight ? Text.ElideRight : Text.ElideNone
            text: root.tag
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: tight ? Math.max(0.4, Tokens.font.tracking - (tagMetrics.advanceWidth - room + 1) / Math.max(1, text.length)) : Tokens.font.tracking

            TextMetrics {
                id: tagMetrics

                text: root.tag.toUpperCase()
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.tiny
                font.weight: Font.Medium
                font.letterSpacing: Tokens.font.tracking
            }
        }
        Key {
            id: actionKey

            visible: root.action.length > 0
            anchors.right: lockKey.visible ? lockKey.left : parent.right
            anchors.rightMargin: lockKey.visible ? Tokens.s(6) : root.cut + Tokens.s(4)
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            width: Tokens.s(26)
            height: root.headerHeight - Tokens.s(10)
            cut: Tokens.s(4)
            icon: root.action
            tip: root.actionTip
            iconSize: 14
            onClicked: root.actionRequested()
        }
        // the lock: a latching key that keeps the panel out
        Key {
            id: lockKey

            visible: root.lockable
            anchors.right: parent.right
            anchors.rightMargin: root.cut + Tokens.s(4)
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            width: Tokens.s(22)
            height: root.headerHeight - Tokens.s(10)
            cut: Tokens.s(4)
            latch: true
            lit: root.locked
            icon: root.locked ? "lock" : "lock_open"
            tip: root.locked ? "Let it go away again" : "Keep it out"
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

            x: root.width - Tokens.s(9) - index * Tokens.s(9)
            y: root.height - Tokens.s(9)
            width: Tokens.s(4)
            height: Tokens.s(4)
            rotation: 45
            color: Colours.surface1
            border.color: Colours.overlay0
            border.width: 0.6
        }
    }
}
