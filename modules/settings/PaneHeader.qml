// modules/settings/PaneHeader.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The header an app window of menus wears (the editor's and the file
// manager's are this one), one slim row: at the left the core, which is
// the menu key (the menu bar slides out to its right, over the name), the
// window's name as a small engraved label and `context`, where it is
// working; at the right how things stand (`line`) beside a lamp in its
// tone. With nothing to say the line is empty and the lamp dark; `quiet`
// says it without the lamp (a job long done).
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
        latch: true
        lit: root.menuOut
        lamp: Colours.coolant
        onClicked: {
            root.menuOut = !root.menuOut;
            if (!root.menuOut)
                root.menuBar?.dismissAll();
        }

        CoreView {
            width: Tokens.t(22)
            height: width
            anchors.centerIn: parent
            activity: Plant.activity
            scram: Plant.overTemp
            showGlow: false
        }
    }
    // the name and where it is working: they give way to the menus
    Row {
        id: where

        x: menuKey.width + Tokens.t(12)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.t(12)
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
            objectName: "paneContext"
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ""
            width: Math.min(implicitWidth, Math.max(0, state_.x - root.keysRoom - where.x - name.implicitWidth - where.spacing - Tokens.t(16)))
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

        readonly property real most: Math.max(0, root.width * 0.45)

        x: parent.width - width
        width: lampBox.width + (status.text !== "" ? Math.min(measure.implicitWidth, most) + Tokens.t(8) : 0)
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
            width: Math.max(0, parent.width - lampBox.width - Tokens.t(8))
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

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.t(8)
            height: Tokens.t(8)
            color: lit ? root.lineTone : "transparent"
            border.width: 1
            border.color: lit ? root.lineTone : Colours.edge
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
