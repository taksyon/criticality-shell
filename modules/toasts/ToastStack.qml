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
// holds one; a click puts it away.
Item {
    id: root

    required property real leftEdge
    required property real thickness
    // only the focused screen shows them
    property bool active: true
    // under a fullscreen window only the alarms come through
    property bool fullscreen: false

    readonly property alias hitbox: stack
    readonly property real toastWidth: 330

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

            x: 12
            y: parent.height - height - 12
            width: root.toastWidth
            height: Math.min(contentHeight, parent.height - 24)
            interactive: false
            spacing: 8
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

                width: root.toastWidth
                height: Math.max(52, words.implicitHeight + 22)
                transform: Translate {
                    y: toast.lift
                }

                HoverHandler {
                    id: hover

                    onHoveredChanged: toast.modelData.held = hovered
                }

                CutBox {
                    anchors.fill: parent
                    tr: 8
                    bl: 8
                    color: hover.hovered ? Colours.plateRaised : Colours.plate
                    borderColor: toast.modelData.level === "error" ? Colours.alpha(Colours.accent, 0.7) : Colours.edgeStrong
                }

                HazardStripes {
                    visible: toast.modelData.level === "error"
                    x: 10
                    y: 1
                    width: parent.width - 20
                    height: 3
                    colour: Colours.accent
                    stripe: 5
                }

                // the lamp strip
                Rectangle {
                    x: 1
                    y: 10
                    width: 3
                    height: parent.height - 20
                    color: toast.tone
                }

                Icon {
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: toast.modelData.icon
                    size: 22
                    color: toast.tone
                }

                Column {
                    id: words

                    x: 48
                    width: parent.width - x - 12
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
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        text: toast.modelData.message
                        color: Colours.label
                        font.pixelSize: Tokens.font.small
                    }
                }

                // the rod running down to when it goes
                Rectangle {
                    visible: toast.modelData.timeout > 0
                    x: 8
                    y: parent.height - 3
                    width: (parent.width - 16) * Math.max(0, toast.modelData.remaining / Math.max(1, toast.modelData.timeout))
                    height: 2
                    color: Colours.alpha(toast.tone, 0.7)
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play("dismiss");
                        Toasts.dismiss(toast.modelData);
                    }
                }
            }

            add: Transition {
                NumberAnimation {
                    property: "lift"
                    from: 90
                    to: 0
                    duration: Tokens.anim.popout
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.anim.popoutCurve
                }
            }
            remove: Transition {
                NumberAnimation {
                    property: "lift"
                    to: 90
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
