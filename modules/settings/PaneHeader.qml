// modules/settings/PaneHeader.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The header an app window of menus wears (the editor's and the file
// manager's are this one), one slim row: at the left the menu key (the
// menu bar slides out to its right, over the name), the window's name as
// a small engraved label, a dot and `context`, where it is working; at
// the right how things stand (`line`) beside a lamp in its tone. With
// nothing to say there is no line and no lamp; `quiet` says it without
// the lamp (a job long done).
//
//   PaneHeader {
//       title: "PROCEDURES"
//       context: "~/Projects"
//       line: "3 UNSAVED"
//       SetMenuBar { ... }
//   }
Item {
    id: root

    property string title: ""
    // where it is working (a folder, a workspace), after the name
    property string context: ""
    // how things stand, at the right, and its colour; the progress
    // line's is `tone`
    property string line: ""
    property color tone: Colours.coolant
    property color lineTone: tone
    // said, but nothing to look at: no lamp, the words dim
    property bool quiet: false
    // the menu bar is out
    property bool menuOut: false
    // what the menu key is found by (the rig's checks)
    property string keyName: ""
    // how far a job is, 0 to 1, in a line along the foot; under 0, no line
    property real progress: -1
    // keys of the moment (a job's), left of the line. In a window too
    // narrow for them and the menu bar they step aside until it goes in
    property alias keys: keyRow.data
    readonly property real keysRoom: keyRow.implicitWidth > 0 ? keyRow.implicitWidth + Tokens.t(12) : 0
    readonly property bool crowded: menuOut && keysRoom > 0 && state_.x - slot.x - keysRoom - Tokens.t(10) < (menuBar?.implicitWidth ?? 0)
    // the menu bar: the one item put in here
    default property alias menus: slot.words
    readonly property Item menuBar: slot.sled.children[0] ?? null

    implicitHeight: Tokens.t(32)

    Key {
        id: menuKey

        objectName: root.keyName
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.t(36)
        height: Tokens.t(30)
        tip: root.menuOut ? "Put the menus away" : "The menus"
        icon: "menu"
        iconSize: 18
        latch: true
        lit: root.menuOut
        lamp: Colours.coolant
        onClicked: {
            root.menuOut = !root.menuOut;
            if (!root.menuOut)
                root.menuBar?.dismissAll();
        }
    }
    // the name and where it is working: they give way to the menus
    Row {
        id: where

        x: menuKey.width + Tokens.t(12)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.t(10)
        opacity: root.menuOut ? 0 : 1
        visible: opacity > 0

        Behavior on opacity {
            Anim {
                duration: Tokens.anim.fast
            }
        }

        Txt {
            id: name

            objectName: "paneName"
            anchors.verticalCenter: parent.verticalCenter
            label: true
            text: root.title
            color: Colours.label
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: Tokens.font.trackingWide
        }
        Txt {
            id: dot

            anchors.verticalCenter: parent.verticalCenter
            visible: root.context !== ""
            text: "·"
            color: Colours.label
            font.pixelSize: Tokens.font.small
        }
        Txt {
            objectName: "paneContext"
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ""
            width: Math.min(implicitWidth, Math.max(0, state_.x - root.keysRoom - where.x - name.implicitWidth - dot.implicitWidth - where.spacing * 2 - Tokens.t(16)))
            text: root.context
            elide: Text.ElideMiddle
            color: Colours.text
            font.pixelSize: Tokens.font.small
        }
    }
    SlideOut {
        id: slot

        x: menuKey.width + Tokens.t(6)
        anchors.verticalCenter: parent.verticalCenter
        height: root.menuBar?.implicitHeight ?? 0
        out: root.menuOut
        full: Math.min(root.menuBar?.implicitWidth ?? 0, state_.x - x - (root.crowded ? 0 : root.keysRoom) - Tokens.t(10))
        // (Easing.OutCubic, to the letter: it stops short of a rebound)
        curve: [1 / 3, 1, 2 / 3, 1, 1, 1]
        sled.objectName: "menuSled"
    }
    Row {
        id: keyRow

        x: state_.x - implicitWidth - Tokens.t(12)
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.crowded
        spacing: Tokens.t(6)
    }
    // how things stand: the words, and the lamp at the end
    Item {
        id: state_

        // (the words have up to 45% of the row, and with the menus out
        // only what those leave)
        readonly property real most: Math.max(0, Math.min(root.width * 0.45, root.menuOut ? root.width - slot.x - (root.menuBar?.implicitWidth ?? 0) - Tokens.t(10) - lampBox.room : Infinity))

        x: parent.width - width
        width: lampBox.room + (status.text !== "" ? Math.min(measure.implicitWidth, most) : 0)
        height: parent.height

        // (the line's own width is no measure of it: elided to no width,
        // a Text says its words are none wide)
        Txt {
            id: measure

            visible: false
            label: true
            text: root.line
            font.pixelSize: Tokens.font.tiny
        }

        Txt {
            id: status

            objectName: "paneLine"
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, parent.width - lampBox.room)
            horizontalAlignment: Text.AlignRight
            label: true
            text: root.line
            elide: Text.ElideMiddle
            color: root.quiet ? Colours.label : root.lineTone
            font.pixelSize: Tokens.font.tiny
        }
        Rectangle {
            id: lampBox

            objectName: "paneLamp"
            readonly property bool lit: root.line !== "" && !root.quiet
            // (dark, it is not there, and its room is the words')
            readonly property real room: lit ? width + Tokens.t(8) : 0

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.t(8)
            height: Tokens.t(8)
            visible: lit
            color: root.lineTone
        }
    }
    Rectangle {
        visible: root.progress >= 0
        anchors.bottom: parent.bottom
        anchors.bottomMargin: -Tokens.t(6)
        width: parent.width
        height: Tokens.t(2)
        color: Colours.alpha(root.tone, 0.25)

        Rectangle {
            height: parent.height
            width: parent.width * Math.max(0, Math.min(1, root.progress))
            color: root.tone
        }
    }
}
