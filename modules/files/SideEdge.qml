// modules/files/SideEdge.qml
import QtQuick
import qs.config
import qs.services

// The edge between the places and what is beside them (the file manager's
// and the file picker's): dragged, it makes the places wider or narrower,
// and a double click puts them back to the width they come with. The width
// is kept in design px, so it follows the text size, and is held to what
// the window has room for now without forgetting what was asked for.
Item {
    id: root

    // as kept (0: never set), and as it is to be drawn
    property real kept: 0
    readonly property real usual: 190
    readonly property real least: 140
    // the most there is room for, in px
    property real room: 0
    readonly property real drawn: Math.round(Math.max(Tokens.t(least), Math.min(Tokens.t(held > 0 ? held : kept > 0 ? kept : usual), Math.max(Tokens.t(least), room))))
    // where the drag has it (0: none)
    property real held: 0

    // let go at a width to keep (0: the usual again)
    signal chosen(real width)

    Rectangle {
        anchors.centerIn: parent
        width: Tokens.t(2)
        height: Tokens.t(48)
        color: grip.pressed ? Colours.coolant : grip.containsMouse ? Colours.edgeStrong : Colours.edge
    }
    MouseArea {
        id: grip

        property real fromX: 0
        property real fromW: 0
        property bool moved: false

        // (in the pane's own px: the window's are magnified with it)
        function at(mouse: var): real {
            return mapToItem(root.parent, mouse.x, mouse.y).x;
        }

        objectName: "filesSideEdge"
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.SizeHorCursor
        onPressed: mouse => {
            Sounds.play("tick");
            fromX = at(mouse);
            fromW = root.drawn;
            moved = false;
        }
        onPositionChanged: mouse => {
            if (!pressed || (!moved && Math.abs(at(mouse) - fromX) < 3))
                return;
            moved = true;
            const w = Math.max(Tokens.t(root.least), Math.min(root.room, fromW + at(mouse) - fromX));
            root.held = w * 1000 / Tokens.t(1000);
        }
        onReleased: {
            if (moved)
                root.chosen(root.held);
            root.held = 0;
        }
        onCanceled: root.held = 0
        onDoubleClicked: root.chosen(0)
    }
}
