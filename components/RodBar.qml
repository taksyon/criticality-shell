// components/RodBar.qml
import QtQuick
import qs.config
import qs.services

// A segmented bar, like the rod-withdrawal track on the boot screens.
// `value` 0..1 lights that share of the cells. With `interactive`, click or
// drag to set a value (emitted through `moved`); the wheel nudges it.
Item {
    id: root

    property real value: 0
    property int cells: 24
    property color colour: Colours.coolant
    property color offColour: Colours.surface0
    property real gap: 2
    property bool vertical: false
    property bool interactive: false
    property real step: 0.05
    // over-range (e.g. volume above 100%) lights the tail in this colour
    property color overColour: Colours.hazard
    property real overFrom: 1.0
    // a bright line across the track at the level, standing proud of it
    property bool marker: false
    property color markerColour: Colours.bright
    // cells fade on a level change; off for a value stepped by the ambient
    // tick (the charge sweep), where each step would become a run of
    // full-rate frames over the whole window
    property bool animate: true

    signal moved(real value)
    // a tick for each twentieth of the way as it is moved by hand. Not for
    // the volume or the backlight, whose own steps sound (services/Sounds)
    property bool detents: false
    // the level counts for nothing now (the volume while muted)
    property bool dormant: false
    readonly property LookSet look: Look.of(root)
    // how far in from its ends 0 and 1 are: the plain look's round knob
    // stays within the track
    readonly property real knobEnds: plainFace.item?.ends ?? 0

    function move(to: real): void {
        if (detents && Math.round(to * 20) !== Math.round(value * 20))
            Sounds.play("tick");
        moved(to);
    }
    // the wheel nudges it only while this holds (a drawer that came out
    // under a pointer that was scrolling something else holds it off)
    property bool wheelArmed: true

    implicitWidth: vertical ? Tokens.s(10) : Tokens.s(240)
    implicitHeight: vertical ? Tokens.s(120) : Tokens.s(10)

    activeFocusOnTab: look.plain && interactive
    Keys.enabled: look.plain
    Keys.onLeftPressed: move(Math.max(0, value - step))
    Keys.onRightPressed: move(Math.min(1, value + step))

    Loader {
        id: plainFace

        active: root.look.plain && !root.vertical
        anchors.fill: parent
        sourceComponent: PlainSlider {
            value: root.value
            overFrom: root.overFrom
            idle: root.dormant
            hovered: wheelArea.containsMouse
            pressed: wheelArea.pressed
            focused: root.activeFocus
        }
    }

    Repeater {
        model: plainFace.active ? 0 : root.cells

        Rectangle {
            required property int index
            readonly property real cellSize: ((root.vertical ? root.height : root.width) - root.gap * (root.cells - 1)) / root.cells
            readonly property real threshold: (index + 0.5) / root.cells
            readonly property bool on: root.value >= threshold - 0.5 / root.cells + 0.0001

            x: root.vertical ? 0 : index * (cellSize + root.gap)
            y: root.vertical ? root.height - (index + 1) * cellSize - index * root.gap : 0
            width: root.vertical ? root.width : cellSize
            height: root.vertical ? cellSize : root.height
            color: on ? (threshold > root.overFrom ? root.overColour : root.colour) : root.offColour

            Behavior on color {
                // only while shown: hidden, it would still redraw the window
                enabled: root.visible && root.animate
                CAnim {
                    duration: Tokens.anim.fast
                }
            }
        }
    }

    Rectangle {
        visible: root.marker && !plainFace.active
        readonly property real at: Math.max(0, Math.min(1, root.value))

        x: root.vertical ? -Tokens.s(3) : Math.round(at * (root.width - width))
        y: root.vertical ? Math.round((1 - at) * (root.height - height)) : -Tokens.s(3)
        width: root.vertical ? root.width + Tokens.s(3) * 2 : 2
        height: root.vertical ? 2 : root.height + Tokens.s(3) * 2
        color: root.markerColour

        // a dark keyline, so it reads over lit and unlit cells alike
        Rectangle {
            z: -1
            anchors.fill: parent
            anchors.margins: -1
            color: "transparent"
            border.color: Colours.crust
            border.width: 1
        }
    }

    MouseArea {
        id: wheelArea

        anchors.fill: parent
        // a thin track is easier to take hold of than to see
        anchors.topMargin: plainFace.active ? Math.min(0, (root.height - root.look.touch) / 2) : 0
        anchors.bottomMargin: anchors.topMargin
        hoverEnabled: plainFace.active
        enabled: root.interactive
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor

        function valueAt(m): real {
            const f = root.vertical ? 1 - m.y / root.height : (m.x - root.knobEnds) / (root.width - root.knobEnds * 2);
            return Math.max(0, Math.min(1, f));
        }

        onPressed: m => root.move(valueAt(m))
        onPositionChanged: m => {
            if (pressed)
                root.move(valueAt(m));
        }
        property real owed: 0

        onWheel: w => {
            if (!root.wheelArmed)
                return;
            const n = Scroll.notches(wheelArea, w, false);
            if (n !== 0)
                root.move(Math.max(0, Math.min(1, root.value + n * root.step)));
        }
    }
}
