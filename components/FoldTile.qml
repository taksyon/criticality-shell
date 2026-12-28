// components/FoldTile.qml
import QtQuick
import qs.config
import qs.services

// A row that opens: what it is and how it stands, and under it, once it is
// clicked, the controls that set it (the control panel's keep-awake and
// night light). What it holds is one item, `room` wide.
Item {
    id: root

    property string icon
    property string label
    property string status
    property bool on: false
    property color colour: Colours.coolant
    property bool expanded: false
    default property alias body: well.data
    readonly property LookSet look: Look.of(root)
    // how wide what it holds may be
    readonly property real room: width - look.inset * 2
    // the bar that is always there; the controls hang under it
    readonly property real head: look.head
    readonly property real drop: look.plain ? 0 : Tokens.s(8)

    function flip(): void {
        Sounds.play("tab");
        expanded = !expanded;
    }

    // its height open
    readonly property real full: head + drop + well.childrenRect.height + look.inset

    height: expanded ? full : head
    clip: true
    activeFocusOnTab: look.plain
    Keys.enabled: look.plain
    Keys.onPressed: event => {
        if (Look.struck(event))
            flip();
    }
    // shut from within (a choice made): the keyboard comes back to the row,
    // and is not left on a key that is gone from sight and still works
    onExpandedChanged: {
        if (expanded || !look.plain)
            return;
        for (let i = root.Window.activeFocusItem; i; i = i.parent)
            if (i === well)
                root.forceActiveFocus(Qt.OtherFocusReason);
    }

    Behavior on height {
        Anim {
            duration: root.look.quick
            easing.bezierCurve: root.look.curve
        }
    }

    // (in the plain look the tile grows round what it holds)
    Tile {
        width: parent.width
        height: root.look.plain ? root.height : root.head
        on: root.on
        // (a click opens it: it is not the switch, and its mark says on)
        tinted: false
        hovered: mouse.containsMouse
        pressed: mouse.pressed
        colour: root.colour
        opened: root.expanded
    }
    // (inside the tile, as the row clips)
    PlainRing {
        on: root.activeFocus && root.look.plain
        anchors.margins: 2
        round: Look.tileRadius - Tokens.s(5)
    }
    TileMark {
        id: mark

        y: (root.head - height) / 2
        icon: root.icon
        on: root.on
        colour: root.colour
    }
    Txt {
        x: mark.x + mark.width + root.look.gap
        y: (root.head - height) / 2
        text: root.label
        label: true
        color: root.on && !root.look.plain ? Colours.bright : root.look.text
        font.pixelSize: root.look.legend
    }
    Row {
        anchors.right: parent.right
        anchors.rightMargin: Tokens.s(12)
        y: (root.head - height) / 2
        spacing: Tokens.s(6)

        Txt {
            anchors.verticalCenter: parent.verticalCenter
            text: root.status
            label: true
            color: root.on && !root.look.plain ? root.colour : root.look.dim
            font.pixelSize: root.look.note
        }
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            text: "expand_more"
            size: root.look.plain ? 20 : 18
            color: Colours.label
            rotation: root.expanded ? 180 : 0

            Behavior on rotation {
                Anim {
                    duration: root.look.quick
                    easing.bezierCurve: root.look.curve
                }
            }
        }
    }
    MouseArea {
        id: mouse

        width: parent.width
        height: root.head
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.flip()
    }

    // What it holds comes down out of the row with the edge that opens: it
    // slides, cut off at the row's foot, and is not uncovered.
    Item {
        id: chute

        x: root.look.inset
        y: root.head
        width: root.room
        height: Math.max(0, root.height - root.head)
        // (at rest nothing in it is cut: a key's rim may stand over an edge)
        clip: root.height < root.full

        Item {
            id: well

            // (shut, nothing in it is there for the keyboard)
            visible: root.expanded || root.height > root.head
            y: root.drop + Math.min(0, root.height - root.full)
            width: root.room
            height: childrenRect.height
        }
    }
}
