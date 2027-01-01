// components/FocusEdge.qml
import QtQuick
import qs.config
import qs.services

// The light round the part of an app window that has the keys (or, where
// there are none to have, the part the pointer is in): a thin line along its
// edge and a soft one inside it, faded in and out. Last in the part, over
// what fills it; it takes no input. A part with cut corners lights its own
// CutBox's border instead. HoverFocus says when the pointer comes in.
//
// Only ever a line: nothing here is filled. And never the outermost pixel of
// the window: where the part's edge is the window's own (the editor's text
// in a window of its own reaches its right edge), the line stands one pixel
// in, over what it frames. A compositor that animates a window from one size
// to another (Hyprland, out of fullscreen) fills the room the window has not
// grown into yet by drawing its last row or column of pixels again and
// again: with the line there, that was a flash of its colour as wide as the
// room; now it is the colour of what is framed.
Item {
    id: root

    property bool on: false
    // (on a Display: Colours.displayCoolant)
    property color tone: Colours.coolant
    // how far in the line stands on each side: one window pixel where the
    // side is the window's edge (for the rig too)
    property real inLeft: 0
    property real inTop: 0
    property real inRight: 0
    property real inBottom: 0
    readonly property real windowWidth: Window.width
    readonly property real windowHeight: Window.height

    // Which sides are the window's. Asked as the part or the window changes
    // size and as the light comes on, and once more when all that moved with
    // them has been laid out; not while it is dark.
    function place(): void {
        if (!on || width <= 0 || height <= 0 || !(windowWidth > 0) || !(windowHeight > 0))
            return;
        const a = mapToItem(null, 0, 0);
        const b = mapToItem(null, width, height);
        if (!(b.x > a.x) || !(b.y > a.y))
            return;
        // one pixel of the window, in the part's own measure (the window's
        // zoom, a pinch)
        const px = width / (b.x - a.x);
        const py = height / (b.y - a.y);
        inLeft = a.x < 0.5 ? px : 0;
        inTop = a.y < 0.5 ? py : 0;
        inRight = b.x > windowWidth - 0.5 ? px : 0;
        inBottom = b.y > windowHeight - 0.5 ? py : 0;
    }
    function replace(): void {
        place();
        Qt.callLater(place);
    }

    anchors.fill: parent
    opacity: on ? 1 : 0
    visible: opacity > 0
    onOnChanged: replace()
    onWidthChanged: replace()
    onHeightChanged: replace()
    onWindowWidthChanged: replace()
    onWindowHeightChanged: replace()

    Behavior on opacity {
        enabled: root.parent?.visible ?? false
        NumberAnimation {
            duration: Tokens.anim.fast
        }
    }

    Item {
        objectName: "focusEdgeLine"
        anchors.fill: parent
        anchors.leftMargin: root.inLeft
        anchors.topMargin: root.inTop
        anchors.rightMargin: root.inRight
        anchors.bottomMargin: root.inBottom

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.color: root.tone
            border.width: 1
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            color: "transparent"
            border.color: Colours.alpha(root.tone, 0.18)
            border.width: Tokens.t(3)
        }
    }
}
