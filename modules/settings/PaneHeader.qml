// modules/settings/PaneHeader.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The header an app window of menus wears (the editor's and the file
// manager's are this one): the core and the menu key at the top left, the
// menu bar sliding out to the right of the key, and at the right the
// window's name over a line on how things stand, with a bar beside them in
// the tone of it. The name gives way to the menus.
//
//   PaneHeader {
//       title: "PROCEDURES"
//       line: "~/Projects"
//       SetMenuBar { ... }
//   }
Item {
    id: root

    property string title: ""
    // the line under the name, and its colour; the bar's is `tone`
    property string line: ""
    property color tone: Colours.coolant
    property color lineTone: tone
    // the menu bar is out
    property bool menuOut: false
    // what the menu key is found by (the rig's checks)
    property string keyName: ""
    // how far a job is, 0 to 1, in a line along the foot; under 0, no line
    property real progress: -1
    // keys of the moment (a job's), after the menu bar. In a window too
    // narrow for both they step aside until the bar goes in
    property alias keys: keyRow.data
    readonly property bool crowded: menuOut && keyRow.implicitWidth > 0 && bar.x - slot.x - keyRow.implicitWidth - Tokens.t(140) < (menuBar?.implicitWidth ?? 0)
    readonly property real keysRoom: !crowded && keyRow.implicitWidth > 0 ? keyRow.implicitWidth + Tokens.t(10) : 0
    // the menu bar: the one item put in here
    default property alias menus: sled.data
    readonly property Item menuBar: sled.children[0] ?? null

    implicitHeight: Math.max(Tokens.t(44), words.implicitHeight)

    CoreView {
        id: core

        width: Tokens.t(40)
        height: width
        anchors.verticalCenter: parent.verticalCenter
        activity: Plant.activity
        scram: Plant.overTemp
        showGlow: false
    }
    Key {
        id: menuKey

        objectName: root.keyName
        x: core.width + Tokens.t(10)
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.t(34)
        icon: "menu"
        tip: root.menuOut ? "Put the menus away" : "The menus"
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
    // (the name gives way to it, down to t(120))
    Item {
        id: slot

        x: menuKey.x + menuKey.width + Tokens.t(6)
        anchors.verticalCenter: parent.verticalCenter
        // how wide it is out, kept while it goes back in
        readonly property real goal: root.menuOut ? Math.max(0, Math.min(root.menuBar?.implicitWidth ?? 0, bar.x - x - root.keysRoom - Tokens.t(130))) : 0
        property real held: goal
        onGoalChanged: if (goal > 0)
            held = goal

        width: goal
        height: root.menuBar?.implicitHeight ?? 0
        clip: true
        visible: width > 0

        Behavior on width {
            NumberAnimation {
                duration: Tokens.anim.normal
                easing.type: Easing.OutCubic
            }
        }

        // (the words come out of the key with the edge that opens, last
        // one first; they are not uncovered)
        Item {
            id: sled

            objectName: "menuSled"
            x: Math.min(0, slot.width - slot.held)
            width: childrenRect.width
            height: parent.height
        }
    }
    Row {
        id: keyRow

        x: slot.x + slot.width + Tokens.t(10)
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.crowded
        spacing: Tokens.t(6)
    }
    Column {
        id: words

        x: Math.max(slot.x + slot.width + root.keysRoom + Tokens.t(10), bar.x - Tokens.t(10) - Math.max(name.implicitWidth, status.implicitWidth))
        width: bar.x - Tokens.t(10) - x
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.t(3)

        Txt {
            id: name

            width: parent.width
            horizontalAlignment: Text.AlignRight
            text: root.title
            elide: Text.ElideLeft
            color: Colours.bright
            font.pixelSize: Tokens.font.large
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.trackingWide
        }
        Txt {
            id: status

            width: parent.width
            horizontalAlignment: Text.AlignRight
            text: root.line
            elide: Text.ElideMiddle
            color: root.lineTone
            font.pixelSize: Tokens.font.tiny
        }
    }
    Rectangle {
        id: bar

        x: parent.width - width
        width: Tokens.t(4)
        height: parent.height
        color: root.tone
    }
    Rectangle {
        visible: root.progress >= 0
        anchors.bottom: parent.bottom
        anchors.bottomMargin: -Tokens.t(6)
        width: bar.x - Tokens.t(10)
        height: Tokens.t(2)
        color: Colours.alpha(root.tone, 0.25)

        Rectangle {
            height: parent.height
            width: parent.width * Math.max(0, Math.min(1, root.progress))
            color: root.tone
        }
    }
}
