// modules/toasts/ToastStack.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The toasts (services/Toasts.qml): small plates that come up out of the
// bottom frame edge beside the bar, newer ones stacking above, and go back down
// when their time's up. A lamp strip in the level's colour, the icon, the
// title and the message, and a rod along the bottom running down. Hover
// holds one; a click puts it away. An annunciator window's has an ACK key at
// its right end until that window is acknowledged.
//
// A bar popout that is out down there (the battery's, the clock's) is not
// covered: the stack stands to the right of it while it is, since a toast
// over the panel hid it and took the pointer from it, which shut it.
Item {
    id: root

    required property real leftEdge
    required property real thickness
    // only the focused screen shows them
    property bool active: true
    // under a fullscreen window only the alarms come through
    property bool fullscreen: false
    // a drawer the stack keeps clear of (the bar popouts' hitbox)
    property Item avoid: null

    readonly property alias hitbox: stack
    readonly property real toastWidth: Tokens.s(330)

    function tone(level: string): color {
        return level === "error" ? Colours.accent : level === "warn" ? Colours.hazard : level === "ok" ? Colours.uranium : Colours.coolant;
    }

    // the screen inside the frame: the toasts come up from under its edge
    Item {
        x: root.leftEdge
        y: root.thickness
        width: root.width - root.leftEdge - root.thickness
        height: root.height - root.thickness * 2
        clip: true

        ListView {
            id: stack

            // in the way: the drawer is out and reaches down to the stack
            // (and starts over it: a bar on the right puts it far off)
            readonly property bool crowded: !!root.avoid && root.avoid.visible && root.avoid.width > 1 && root.avoid.y + root.avoid.height > root.thickness + y - Tokens.s(8) && root.avoid.x + root.avoid.width > root.leftEdge && root.avoid.x < root.leftEdge + Tokens.s(12) + root.toastWidth
            x: crowded ? root.avoid.x + root.avoid.width - root.leftEdge + Tokens.s(12) : Tokens.s(12)
            y: parent.height - height - Tokens.s(12)

            Behavior on x {
                Anim {}
            }
            width: root.toastWidth
            height: Math.min(contentHeight, parent.height - Tokens.s(12) * 2)
            interactive: false
            spacing: Tokens.s(8)
            verticalLayoutDirection: ListView.BottomToTop
            model: ScriptModel {
                values: !root.active ? [] : root.fullscreen ? Toasts.toasts.filter(t => t.level === "error") : Toasts.toasts
            }

            delegate: Item {
                id: toast

                required property QtObject modelData
                readonly property color tone: root.tone(modelData.level)
                // how far down it is, below the frame edge on the way in
                // and out
                property real lift: 0
                // what the ACK key takes of the right end
                readonly property real keyRoom: ackKey.visible ? ackKey.width + Tokens.s(8) : 0

                width: root.toastWidth
                height: Math.max(ackKey.visible ? ackKey.height + Tokens.s(16) : Tokens.s(52), words.implicitHeight + Tokens.s(22))
                transform: Translate {
                    y: toast.lift
                }

                HoverHandler {
                    id: hover

                    onHoveredChanged: toast.modelData.held = hovered
                }

                CutBox {
                    anchors.fill: parent
                    tr: Tokens.s(8)
                    bl: Tokens.s(8)
                    color: hover.hovered ? Colours.plateRaised : Colours.plate
                    borderColor: toast.modelData.level === "error" ? Colours.alpha(Colours.accent, 0.7) : Colours.edgeStrong
                }

                HazardStripes {
                    visible: toast.modelData.level === "error"
                    x: Tokens.s(10)
                    y: 1
                    width: parent.width - Tokens.s(10) * 2
                    height: Tokens.s(3)
                    colour: Colours.accent
                    stripe: Tokens.s(5)
                }

                // the lamp strip
                Rectangle {
                    x: 1
                    y: Tokens.s(10)
                    width: Tokens.s(3)
                    height: parent.height - Tokens.s(10) * 2
                    color: toast.tone
                }

                Icon {
                    x: Tokens.s(14)
                    anchors.verticalCenter: parent.verticalCenter
                    text: toast.modelData.icon
                    size: 22
                    color: toast.tone
                }

                Column {
                    id: words

                    x: Tokens.s(48)
                    width: parent.width - x - Tokens.s(12) - (goes.visible ? Tokens.s(14) : 0) - toast.keyRoom
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Txt {
                        width: parent.width
                        elide: Text.ElideRight
                        text: toast.modelData.title
                        label: true
                        color: Colours.bright
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Bold
                        font.letterSpacing: 1.4
                    }
                    Txt {
                        visible: text.length > 0
                        width: parent.width
                        wrapMode: Text.Wrap
                        // (narrower beside the key: a line more for it)
                        maximumLineCount: ackKey.visible ? 4 : 3
                        elide: Text.ElideRight
                        text: toast.modelData.message
                        color: Colours.label
                        font.pixelSize: Tokens.font.small
                    }
                }

                // a click opens something (what the toast came from): an
                // arrow in the corner says so
                Icon {
                    id: goes

                    objectName: "toastGoes"
                    visible: typeof toast.modelData.action === "function"
                    x: parent.width - width - Tokens.s(9) - toast.keyRoom
                    y: Tokens.s(8)
                    text: "arrow_outward"
                    size: 13
                    color: hover.hovered ? Colours.bright : Colours.label
                }

                // the rod running down to when it goes
                Rectangle {
                    visible: toast.modelData.timeout > 0
                    x: Tokens.s(8)
                    y: parent.height - Tokens.s(3)
                    width: (parent.width - Tokens.s(8) * 2) * Math.max(0, toast.modelData.remaining / Math.max(1, toast.modelData.timeout))
                    height: 2
                    color: Colours.alpha(toast.tone, 0.7)
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: m => {
                        const act = toast.modelData.action;
                        Sounds.play("dismiss");
                        Toasts.dismiss(toast.modelData);
                        if (m.button === Qt.LeftButton && typeof act === "function")
                            act();
                    }
                }

                // over the plate's own click: it answers for this window
                // alone, and is of a size for a finger
                Key {
                    id: ackKey

                    objectName: "toastAck"
                    visible: toast.modelData.canAck
                    x: parent.width - width - Tokens.s(9)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(implicitWidth, Tokens.s(56))
                    height: Math.max(implicitHeight, Tokens.s(44))
                    text: "ACK"
                    led: true
                    lit: true
                    lamp: toast.tone
                    onClicked: {
                        const up = toast.modelData;
                        // (its own from here on, no longer the window's: the
                        // plate goes down as it stood, key and all)
                        up.canAck = true;
                        Toasts.dismiss(up);
                        up.ack();
                    }
                }
            }

            add: Transition {
                NumberAnimation {
                    property: "lift"
                    from: Tokens.s(90)
                    to: 0
                    duration: Tokens.anim.popout
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.anim.popoutCurve
                }
            }
            remove: Transition {
                NumberAnimation {
                    property: "lift"
                    to: Tokens.s(90)
                    duration: Tokens.anim.retract
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.anim.retractCurve
                }
                NumberAnimation {
                    property: "opacity"
                    to: 0
                    duration: Tokens.anim.retract
                }
            }
            displaced: Transition {
                NumberAnimation {
                    property: "y"
                    duration: Tokens.anim.normal
                    easing.type: Easing.OutCubic
                }
            }
        }
    }
}
