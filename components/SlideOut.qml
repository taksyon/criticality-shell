// components/SlideOut.qml
import QtQuick
import qs.config

// What slides out of a key: a clip that opens sideways, with what is in it
// travelling with the edge that opens, so that its far end comes out first
// and it is at rest once the clip is open. It is never uncovered. Whoever
// uses it gives the height and the place: the side by the key stays put.
//
//   SlideOut {
//       x: key.x + key.width
//       height: key.height
//       out: root.menuOut
//       full: menuBar.implicitWidth
//       SetMenuBar { id: menuBar }
//   }
Item {
    id: root

    property bool out: false
    // how wide it is out
    property real full: 0
    // it opens to the left, out of a key at its right (anchor that side)
    property bool leftward: false
    // off, a change of width is there at once (a window that is not up)
    property bool slides: true
    // (a curve and not an easing type: the servo's is a spline, and a
    // spline with points is one whatever type is given after it)
    property var curve: Tokens.anim.servo
    default property alias words: sled.data
    // what travels, `held` wide
    property alias sled: sled

    // how wide it is on its way to be
    readonly property real goal: out ? Math.max(0, full) : 0
    // how wide it is out, kept while it goes back in
    property real held: goal
    onGoalChanged: if (goal > 0)
        held = goal

    width: goal
    clip: true
    visible: goal > 0 || width > 0

    Behavior on width {
        enabled: root.slides

        Anim {
            easing.bezierCurve: root.curve
        }
    }

    Item {
        id: sled

        // (opening to the left, the edge that opens is where x starts)
        x: root.leftward ? 0 : Math.min(0, root.width - root.held)
        width: root.held
        height: root.height
    }
}
