pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The event log: a tall plate driven out of the right side of the frame
// with every notification on record, newest first, a SILENCE key that holds
// the popups back (critical ones still come) and CLEAR ALL. Opening it marks
// everything read. Opened with criticality:sidebar, `ipc call notifs
// toggle` or the bar's notification lamp; Escape or a click elsewhere puts
// it away.
Item {
    id: root

    required property real thickness

    property bool isOpen: false
    readonly property alias hitbox: clipper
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

            // hides the frame's hairline where the plate joins it
            Rectangle {
                x: root.bodyWidth - 0.25
                width: 1.5
                height: parent.height
                color: Colours.frame
            }
            // and keeps the frame's own column the frame's colour while the
            // plate moves: its knock at the end stop would otherwise push
            // the plate's edge into the frame for an instant (a grey strip)
            Rectangle {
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
