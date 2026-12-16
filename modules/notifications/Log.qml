pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.config
import qs.services
import qs.components

// The event log: a tall plate driven out of the right side of the frame
// with every notification on record, newest first, a SILENCE key that holds
// the popups back (critical ones still come) and CLEAR ALL. Opening it marks
// everything read. Opened with criticality:sidebar, `ipc call notifs
// toggle`, the bar's notification lamp or the lit slot in the right frame
// below the gauges; Escape or a click elsewhere puts it away.
Item {
    id: root

    required property real thickness

    property bool isOpen: false
    readonly property alias hitbox: clipper
    readonly property alias handle: handle
    // where the slot in the frame starts (the window puts it below the
    // gauges' drawer)
    property real handleY: height / 2
    readonly property real gusset: Math.max(8, Config.border.rounding)
    readonly property real gap: 14
    readonly property real margin: 20
    readonly property real frameEdge: width - thickness

    // 0 in the frame .. 1 out; driven by `Drive`, never bound
    property real reveal: 0
    readonly property real bodyWidth: 400 + gap * 2
    readonly property real bodyHeight: Math.max(200, height - thickness * 2 - gusset * 2 - margin * 2)

    property real now: Date.now()

    function open(): void {
        if (!Notifs.serving)
            return;
        now = Date.now();
        isOpen = true;
        keys.forceActiveFocus();
    }

    function close(): void {
        isOpen = false;
    }

    function toggle(): void {
        if (isOpen)
            close();
        else
            open();
    }

    onIsOpenChanged: Notifs.logOpen = isOpen

    Drive {
        target: root
        open: root.isOpen
        stroke: Tokens.anim.osdStroke
        // it opens as the bar's popouts do
        soundOut: "glitch"
        soundOutGain: 0.7
        kick: kick
        axis: "x"
        outward: -1
    }

    Timer {
        running: root.reveal > 0
        interval: 30000
        repeat: true
        onTriggered: root.now = Date.now()
    }

    Item {
        id: clipper

        x: root.frameEdge + 1 - width
        y: root.thickness + root.margin
        width: (root.bodyWidth + 2) * root.reveal
        height: root.bodyHeight + root.gusset * 2
        clip: true
        visible: root.reveal > 0

        Item {
            id: drawer

            x: root.frameEdge - root.bodyWidth * root.reveal - clipper.x
            width: root.bodyWidth
            height: parent.height

            transform: Translate {
                id: kick
            }

            // hides the frame's hairline where the plate joins it (an
            // opaque frame; a see-through one leaves a gap in the line
            // instead, where this strip would only darken the frame)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                x: root.bodyWidth - 0.25
                width: 1.5
                height: parent.height
                color: Colours.frame
            }
            // and keeps the frame's own column the frame's colour while the
            // plate moves: its knock at the end stop would otherwise push
            // the plate's edge into the frame for an instant (a grey strip)
            // (only over an opaque frame: on a see-through one it would
            // darken that column for good)
            Rectangle {
                visible: Colours.panelOpacity >= 1
                z: 10
                x: root.frameEdge - clipper.x - drawer.x - kick.x
                width: 1
                height: parent.height
                color: Colours.frame
            }

            MachinedPlate {
                edge: "right"
                along: root.bodyHeight
                out: root.bodyWidth
                gusset: root.gusset
                cutStart: 26
                cutEnd: 12
                notchAt: 0.12
                accent: Colours.hazard
            }

            Item {
                id: content

                x: root.gap
                y: root.gusset + root.gap
                width: root.bodyWidth - root.gap * 2
                height: root.bodyHeight - root.gap * 2

                // EVENT LOG ............................ 12 EVENTS
                Item {
                    id: header

                    width: parent.width
                    height: 20

                    Rectangle {
                        width: 3
                        height: parent.height
                        color: Colours.hazard
                    }
                    Txt {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "EVENT LOG"
                        color: Colours.text
                        font.pixelSize: Tokens.font.body
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: Notifs.list.length === 1 ? "1 EVENT" : Notifs.list.length + " EVENTS"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                }

                Row {
                    id: switches

                    y: header.height + 10
                    width: parent.width
                    spacing: 8

                    Key {
                        width: (parent.width - 8) / 2
                        height: 34
                        text: Notifs.silenced ? "SILENCED" : "SILENCE"
                        fontSize: Tokens.font.tiny
                        latch: true
                        led: true
                        lit: Notifs.silenced
                        lamp: Colours.hazard
                        onClicked: Notifs.setSilenced(!Notifs.silenced)
                    }
                    Key {
                        width: (parent.width - 8) / 2
                        height: 34
                        text: "CLEAR ALL"
                        fontSize: Tokens.font.tiny
                        enabled: Notifs.list.length > 0
                        onClicked: Notifs.clear()
                    }
                }

                Item {
                    id: listBox

                    y: switches.y + switches.height + 12
                    width: parent.width
                    height: parent.height - y

                    ListView {
                        id: list

                        anchors.fill: parent
                        clip: true
                        spacing: 8
                        boundsBehavior: Flickable.StopAtBounds
                        model: ScriptModel {
                            values: Notifs.list
                        }

                        delegate: Card {
                            required property QtObject modelData

                            width: list.width - 6
                            entry: modelData
                            now: root.now
                        }

                        remove: Transition {
                            NumberAnimation {
                                property: "x"
                                to: list.width
                                duration: Tokens.anim.retract
                                easing.type: Easing.InCubic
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

                    // how far down the log you are
                    Rectangle {
                        visible: list.contentHeight > list.height
                        x: parent.width - 2
                        y: list.visibleArea.yPosition * parent.height
                        width: 2
                        height: Math.max(12, list.visibleArea.heightRatio * parent.height)
                        color: Colours.alpha(Colours.hazard, 0.6)
                    }

                    Column {
                        anchors.centerIn: parent
                        visible: Notifs.list.length === 0
                        spacing: 10

                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Notifs.silenced ? "notifications_off" : "notifications"
                            size: 40
                            color: Colours.surface2
                        }
                        Txt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "NO EVENTS ON RECORD"
                            label: true
                            font.pixelSize: Tokens.font.small
                            color: Colours.engraving
                        }
                        Txt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "ALL SYSTEMS NOMINAL"
                            label: true
                            font.pixelSize: Tokens.font.tiny
                            color: Colours.surface2
                        }
                    }
                }
            }
        }
    }

    // the slot in the right frame that brings it out: amber while some wait
    // unread, flashing red for a critical one, dim otherwise
    Item {
        id: handle

        readonly property bool on: Config.notifications.handle && Notifs.serving && root.thickness > 2
        readonly property color lamp: Notifs.alarm ? Colours.accent : Colours.hazard
        readonly property real glow: !on ? 0 : Notifs.alarm && !flash.phase ? 0.15 : root.isOpen || Notifs.unread > 0 ? 1 : grip.pressed ? 1 : grip.containsMouse ? 0.7 : 0.3

        x: root.width - width
        y: Math.min(root.handleY, root.height - root.thickness - height - 8)
        // zero-sized when off, so the input mask lets the edge through
        width: on ? root.thickness : 0
        height: on ? 56 : 0

        // its light, spread along the frame above and below the slot: a
        // radial fade kept inside the frame, so it never lies over the
        // windows beside it; none while it's dim
        Shape {
            id: glowShape

            visible: handle.on
            x: 0
            y: handle.height / 2 - height / 2
            width: handle.width
            height: handle.height + 40
            opacity: Math.max(0, handle.glow - 0.3) / 0.7
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: -1
                fillGradient: RadialGradient {
                    centerX: glowShape.width / 2
                    centerY: glowShape.height / 2
                    centerRadius: glowShape.height / 2
                    focalX: centerX
                    focalY: centerY

                    GradientStop {
                        position: 0
                        color: Colours.alpha(handle.lamp, 0.5)
                    }
                    GradientStop {
                        position: 0.4
                        color: Colours.alpha(handle.lamp, 0.16)
                    }
                    GradientStop {
                        position: 1
                        color: "transparent"
                    }
                }

                PathRectangle {
                    x: 0
                    y: 0
                    width: glowShape.width
                    height: glowShape.height
                }
            }

            Behavior on opacity {
                NumberAnimation { duration: 160 }
            }
        }

        // the slot machined into the frame, and the strip lit in it
        Rectangle {
            visible: handle.on
            anchors.centerIn: parent
            width: Math.min(4, parent.width - 2)
            height: parent.height - 20
            color: Colours.surface0
            border.color: Colours.edge
            border.width: 1

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                color: handle.lamp
                opacity: 0.2 + 0.8 * handle.glow

                Behavior on opacity {
                    NumberAnimation { duration: 160 }
                }
            }
        }
        // end stops above and below it
        Repeater {
            model: handle.on ? 2 : 0

            Rectangle {
                required property int index

                anchors.horizontalCenter: parent.horizontalCenter
                y: index === 0 ? 3 : handle.height - 7
                width: 4
                height: 4
                rotation: 45
                color: Colours.surface1
                border.color: Colours.overlay0
                border.width: 0.6
            }
        }

        Timer {
            id: flash

            property bool phase: true

            running: handle.on && Notifs.alarm
            interval: 520
            repeat: true
            onRunningChanged: phase = true
            onTriggered: phase = !phase
        }

        MouseArea {
            id: grip

            anchors.fill: parent
            enabled: handle.on
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ShellState.logRequested(true)
        }
    }

    Item {
        id: keys

        focus: root.isOpen
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape)
                root.close();
            else if (event.key === Qt.Key_Delete && Notifs.list.length > 0)
                Notifs.clear();
            else
                return;
            event.accepted = true;
        }
    }
}
