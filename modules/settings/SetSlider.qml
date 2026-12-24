// modules/settings/SetSlider.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A slider: a block on a slotted rail, the part behind it lit.
T.Slider {
    id: root

    property real number: 0
    property color tone: Colours.coolant
    // set only when the drag is let go, not along the way: for a setting
    // that moves this very slider as it changes (the text size)
    property bool settle: false
    signal picked(real number)

    // a detent for each twentieth of the way, moved by hand (a drag, the
    // wheel, the arrows), not as the setting changes under it
    readonly property int detent: Math.round(visualPosition * 20)
    onDetentChanged: if (pressed || activeFocus)
        Sounds.play("tick")

    function sync(): void {
        if (!pressed && Math.abs(value - number) > 1e-9)
            value = number;
    }
    onNumberChanged: sync()
    Component.onCompleted: sync()
    onPressedChanged: {
        if (!pressed && settle && Math.abs(value - number) > 1e-9)
            picked(value);
        else
            sync();
    }
    onMoved: if (!settle || !pressed)
        picked(value)

    implicitWidth: Tokens.t(200)
    implicitHeight: Tokens.t(24)
    snapMode: T.Slider.SnapAlways
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    wheelEnabled: activeFocus
    opacity: enabled ? 1 : 0.45

    background: Item {
        x: root.leftPadding
        y: root.topPadding + Math.round((root.availableHeight - height) / 2)
        width: root.availableWidth
        height: Tokens.t(8)

        Rectangle {
            anchors.fill: parent
            color: Colours.crust
            border.width: 1
            border.color: root.visualFocus ? Colours.coolant : root.hovered ? Colours.edgeStrong : Colours.edge
        }
        Rectangle {
            x: 2
            y: 2
            width: Math.max(0, root.visualPosition * (parent.width - 4))
            height: parent.height - 4
            color: root.tone
            opacity: 0.85
        }
        // a tick to a tenth of the travel
        Repeater {
            model: 11

            Rectangle {
                required property int index

                // (no parent for a moment as a slider in a list goes away)
                x: Math.round(index * ((parent?.width ?? 1) - 1) / 10)
                y: (parent?.height ?? 0) + 2
                width: 1
                height: index % 5 === 0 ? Tokens.t(4) : 2
                color: Colours.engraving
            }
        }
    }
    handle: Rectangle {
        x: root.leftPadding + Math.round(root.visualPosition * (root.availableWidth - width))
        y: root.topPadding + Math.round((root.availableHeight - height) / 2)
        width: Tokens.t(10)
        height: Tokens.t(20)
        color: root.pressed ? Colours.surface2 : Colours.surface1
        border.width: 1
        border.color: root.pressed || root.visualFocus ? root.tone : Colours.overlay0

        Rectangle {
            anchors.centerIn: parent
            width: parent.width - 4
            height: 2
            color: root.tone
        }
        FocusRing {
            on: root.visualFocus
        }
    }
}
