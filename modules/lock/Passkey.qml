// modules/lock/Passkey.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The passkey field from the greeter: every character loads one fuel rod.
// It only draws; the keys go to Auth (see LockSurface). The polkit plate
// hands it services/Polkit.qml in place of an Auth: anything with buffer,
// phase, fault, busy, scanning, looking and a `rejected` signal will do.
Item {
    id: root

    required property QtObject auth
    // the keyboard is on this screen: show the blinking slot
    property bool focused: true
    // 1 on the console, smaller on the other screens
    property real u: 1
    // its lengths: that, at the UI scale (the text goes by u alone, as
    // font.px has the font scale in it)
    readonly property real k: u * Tokens.ui
    readonly property int maxRods: 22
    readonly property int count: auth.buffer.length
    readonly property color lip: auth.fault ? Colours.accent : auth.phase === "granted" ? Colours.uranium : auth.phase === "checking" ? Colours.coolant : Colours.hazard

    function shake(): void {
        shakeAnim.restart();
    }

    implicitWidth: 520 * k
    implicitHeight: 64 * k

    Connections {
        target: root.auth

        function onRejected(): void {
            root.shake();
        }
    }

    Item {
        id: body

        width: parent.width
        height: parent.height

        Rectangle {
            anchors.fill: parent
            color: Colours.crust
            border.color: root.auth.fault ? Colours.accent : root.focused ? Colours.edgeStrong : Colours.edge
            border.width: 1

            Behavior on border.color {
                CAnim {
                    duration: Tokens.anim.fast
                }
            }
        }
        Rectangle {
            width: 5 * root.k
            height: parent.height
            color: root.lip

            Behavior on color {
                CAnim {
                    duration: Tokens.anim.fast
                }
            }
        }

        Txt {
            id: legend

            x: 24 * root.k
            anchors.verticalCenter: parent.verticalCenter
            text: root.auth.phase === "prompt" ? "RESPONSE" : "PASSKEY"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.px(12) * root.u
            font.letterSpacing: 3.4 * root.u
        }
        Rectangle {
            id: sep

            x: 128 * root.k
            width: 1
            height: parent.height * 0.6
            anchors.verticalCenter: parent.verticalCenter
            color: Colours.edgeStrong
        }

        Row {
            id: rods

            x: sep.x + 20 * root.k
            anchors.verticalCenter: parent.verticalCenter
            spacing: -4 * root.k
            // dimmed while the passkey is with PAM, pulsing
            opacity: root.auth.phase === "checking" ? checkPulse.value : 1

            // A rod per channel, made once: each shows while there's a
            // character for it. (A model of the count itself rebuilt every
            // rod on each key, and they all faded in again: a flicker.)
            Repeater {
                model: root.maxRods

                Image {
                    id: rod

                    required property int index
                    readonly property bool loaded: index < root.count

                    width: 18 * root.k
                    height: 30 * root.k
                    source: Assets.url("rod.png")
                    sourceSize: Qt.size(30, 50)
                    smooth: true
                    mipmap: true
                    // out of the row while empty, so the open channel
                    // follows the last rod
                    visible: loaded
                    // only the newest rod drops into its channel
                    onLoadedChanged: if (loaded)
                        dropIn.restart()

                    NumberAnimation {
                        id: dropIn

                        target: rod
                        property: "opacity"
                        from: 0
                        to: 1
                        duration: Tokens.anim.fast
                    }
                }
            }

            // the empty channel where the next rod goes
            Rectangle {
                visible: root.focused && !root.auth.busy && root.count < root.maxRods
                width: 7 * root.k
                height: 20 * root.k
                anchors.verticalCenter: parent.verticalCenter
                color: "transparent"
                border.color: Colours.hazard
                border.width: 1

                SequentialAnimation on opacity {
                    loops: Animation.Infinite
                    running: parent.visible
                    NumberAnimation {
                        to: 0.15
                        duration: 500
                    }
                    NumberAnimation {
                        to: 1
                        duration: 500
                    }
                }
            }
        }

        QtObject {
            id: checkPulse

            property real value: 1

            SequentialAnimation on value {
                loops: Animation.Infinite
                running: root.auth.phase === "checking"
                NumberAnimation {
                    to: 0.35
                    duration: 380
                    easing.type: Easing.InOutSine
                }
                NumberAnimation {
                    to: 1
                    duration: 380
                    easing.type: Easing.InOutSine
                }
            }
        }

        Txt {
            anchors.right: parent.right
            anchors.rightMargin: 16 * root.k
            anchors.verticalCenter: parent.verticalCenter
            visible: root.count > root.maxRods
            text: "+" + (root.count - root.maxRods)
            color: Colours.hazard
            font.pixelSize: Tokens.font.px(13) * root.u
            font.weight: Font.Bold
        }

        // what the field says when it's empty
        Txt {
            x: rods.x + 18 * root.k
            anchors.verticalCenter: parent.verticalCenter
            visible: root.count === 0
            text: ({
                    checking: "VERIFYING",
                    granted: "ACCESS GRANTED",
                    rejected: "PASSKEY REJECTED",
                    lockout: "OPERATOR LOCKED OUT",
                    error: "AUTH SYSTEM FAULT",
                    prompt: "AWAITING RESPONSE"
                })[root.auth.phase] ?? (root.auth.scanning && root.auth.looking ? "PASSKEY, FINGER OR FACE" : root.auth.scanning ? "LOAD PASSKEY OR FINGER" : root.auth.looking ? "LOAD PASSKEY OR FACE" : "LOAD PASSKEY")
            color: root.auth.fault ? Colours.accent : root.auth.phase === "granted" ? Colours.uranium : root.auth.phase === "checking" ? Colours.coolant : Colours.edgeStrong
            font.pixelSize: Tokens.font.px(13) * root.u
            font.letterSpacing: 3.4 * root.u
        }
    }

    SequentialAnimation {
        id: shakeAnim

        NumberAnimation {
            target: body
            property: "x"
            to: -14 * root.u
            duration: 50
        }
        NumberAnimation {
            target: body
            property: "x"
            to: 12 * root.u
            duration: 60
        }
        NumberAnimation {
            target: body
            property: "x"
            to: -8 * root.u
            duration: 60
        }
        NumberAnimation {
            target: body
            property: "x"
            to: 5 * root.u
            duration: 60
        }
        NumberAnimation {
            target: body
            property: "x"
            to: 0
            duration: 60
        }
    }
}
