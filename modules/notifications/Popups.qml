// modules/notifications/Popups.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services

// Notification popups: cards that slide out of the right frame edge at the
// top right of the focused screen, newest on top, and slide back into it
// when they've had their time (or are dismissed). None while the log is
// open: everything is in there.
Item {
    id: root

    required property real thickness
    // only the focused screen shows them
    property bool active: true

    readonly property alias hitbox: stack
    readonly property real cardWidth: Tokens.s(380)
    readonly property real frameEdge: width - thickness
    readonly property bool shown: active && Notifs.serving && !Notifs.logOpen

    property real now: Date.now()

    Timer {
        running: stack.count > 0
        interval: 30000
        repeat: true
        onTriggered: root.now = Date.now()
    }

    // the screen inside the frame: the cards come out from under its edge
    Item {
        x: 0
        y: root.thickness
        width: root.frameEdge
        height: root.height - root.thickness * 2
        clip: true

        ListView {
            id: stack

            x: parent.width - root.cardWidth - Tokens.s(12)
            y: Tokens.s(12)
            width: root.cardWidth
            height: Math.min(contentHeight, parent.height - Tokens.s(12) * 2)
            interactive: false
            spacing: Tokens.s(8)
            model: ScriptModel {
                values: root.shown ? Notifs.popups : []
            }

            delegate: Card {
                required property QtObject modelData

                width: root.cardWidth
                entry: modelData
                popup: true
                now: root.now
            }

            add: Transition {
                NumberAnimation {
                    property: "x"
                    from: root.cardWidth + Tokens.s(24)
                    to: 0
                    duration: Tokens.anim.popout
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.anim.popoutCurve
                }
            }
            remove: Transition {
                NumberAnimation {
                    property: "x"
                    to: root.cardWidth + Tokens.s(24)
                    duration: Tokens.anim.retract
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.anim.retractCurve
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
