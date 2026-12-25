// modules/lock/LockSurface.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Criticality
import qs.config
import qs.services
import qs.components

// One screen of the lock. The doors shut over the desktop, then the board
// comes up on them: the operator console on the console screen, the core
// and the clock everywhere else. A good passkey reverses it.
WlSessionLockSurface {
    id: surface

    required property Lock lockScreen
    readonly property Auth auth: lockScreen.auth
    readonly property bool isConsole: screen?.name === lockScreen.consoleScreen
    // 0 open, 1 sealed
    property real shut: 0
    property bool ready: false

    color: "transparent"

    // where the doors are going
    readonly property real want: lockScreen.unsealing ? 0 : 1

    // The doors' stroke. Going to sleep they slam instead (Lock.sleeping):
    // straight shut in sleepDoorMs, gathering speed, even from part way
    // through the usual stroke (logind's Lock and its PrepareForSleep come
    // within moments of each other, in either order).
    function drive(): void {
        const slam = lockScreen.sleeping && want === 1;
        stroke.stop();
        if (shut === want)
            return;
        stroke.from = shut;
        stroke.to = want;
        stroke.duration = slam ? lockScreen.sleepDoorMs : lockScreen.doorMs;
        stroke.easing.type = slam ? Easing.InQuad : Easing.BezierSpline;
        if (!slam)
            stroke.easing.bezierCurve = Tokens.anim.actuator;
        stroke.start();
    }

    onWantChanged: if (ready)
        drive()

    NumberAnimation {
        id: stroke

        target: surface
        property: "shut"
        onFinished: if (surface.shut === 1)
            surface.lockScreen.doorsMet()
    }

    Connections {
        target: surface.lockScreen

        function onSleepingChanged(): void {
            if (!surface.lockScreen.sleeping || !surface.ready)
                return;
            if (surface.shut < 1)
                surface.drive();
            else
                surface.lockScreen.doorsMet();
        }
    }

    Component.onCompleted: {
        // a screen plugged in while locked shuts at once, with no gap, and
        // so does every screen when the shell comes back up under a lock
        // (a crash): the desktop mustn't show through the opening doors
        if (lockScreen.secure || lockScreen.recovering)
            shut = want;
        ready = true;
        drive();
    }

    Item {
        id: keys

        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()

        Keys.onPressed: event => {
            const a = surface.auth;
            if (surface.lockScreen.unsealing)
                return;
            const ctrl = event.modifiers & Qt.ControlModifier;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                a.submit();
            else if (event.key === Qt.Key_Escape || (ctrl && (event.key === Qt.Key_U || event.key === Qt.Key_Backspace)))
                a.clear();
            else if (event.key === Qt.Key_Backspace)
                a.backspace();
            else if (!ctrl && event.text.length > 0 && /^[^\x00-\x1f\x7f]+$/.test(event.text))
                a.type(event.text);
            else
                return;
            event.accepted = true;
        }

        // a click anywhere brings the keyboard here
        MouseArea {
            anchors.fill: parent
            onPressed: keys.forceActiveFocus()
        }
    }

    BlastDoors {
        shut: surface.shut
    }

    // the board: comes up once the doors have met, goes first on unseal
    Item {
        id: board

        anchors.fill: parent
        // (not while the machine goes to sleep: only the doors, and the
        // board comes up on them when it wakes)
        opacity: surface.lockScreen.unsealing || surface.lockScreen.sleeping ? 0 : Math.max(0, (surface.shut - 0.8) / 0.2)
        visible: opacity > 0

        Behavior on opacity {
            enabled: surface.lockScreen.unsealing || surface.shut >= 1
            Anim {
                duration: Tokens.anim.fast
            }
        }

        // header strip, as along the top of the greeter
        Item {
            x: Tokens.s(48)
            y: Tokens.s(32)
            width: parent.width - Tokens.s(48) * 2
            height: Tokens.s(24)

            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: "CONTAINMENT  //  " + Config.plant.unitName
                label: true
                color: Colours.text
                font.pixelSize: Tokens.font.body
                font.letterSpacing: 5
            }
            Txt {
                anchors.centerIn: parent
                text: surface.lockScreen.hostName
                label: true
                color: Colours.engraving
                font.letterSpacing: 5
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s(10)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.s(9)
                    height: Tokens.s(9)
                    radius: width / 2
                    color: status.color

                    SequentialAnimation on opacity {
                        loops: Animation.Infinite
                        running: !surface.auth.busy
                        NumberAnimation {
                            to: 0.25
                            duration: 900
                            easing.type: Easing.InOutSine
                        }
                        NumberAnimation {
                            to: 1
                            duration: 900
                            easing.type: Easing.InOutSine
                        }
                    }
                }
                Txt {
                    id: status

                    text: surface.auth.phase === "granted" ? "ACCESS GRANTED" : surface.auth.fault ? "SECURITY ALERT" : "CONTAINMENT SEALED"
                    label: true
                    color: surface.auth.phase === "granted" ? Colours.uranium : surface.auth.fault ? Colours.accent : Colours.hazard
                    font.pixelSize: Tokens.font.body
                    font.letterSpacing: 5
                }
            }
        }

        // console screen: core monitor beside the operator console (the
        // core drops out on a narrow screen)
        Row {
            visible: surface.isConsole
            anchors.centerIn: parent
            spacing: Tokens.s(28)

            CorePanel {
                visible: surface.width >= Tokens.s(1240)
                height: consoleBoard.height
            }
            Console {
                id: consoleBoard

                auth: surface.auth
                focused: keys.activeFocus
            }
        }

        // every other screen: the core, the clock, and the rods as you type
        Panel {
            visible: !surface.isConsole
            anchors.centerIn: parent
            title: "Containment Status"
            tag: surface.screen?.name ?? ""
            accent: surface.auth.fault ? Colours.accent : Colours.hazard
            padding: Tokens.s(26)

            Column {
                spacing: Tokens.s(22)

                CoreView {
                    fluid: true
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(Tokens.s(320), surface.height * 0.36)
                    height: width
                    activity: Plant.activity
                    scram: Plant.overTemp
                }
                Display {
                    anchors.horizontalCenter: parent.horizontalCenter
                    padX: Tokens.s(16)
                    padY: Tokens.s(10)
                    cut: Tokens.s(6)

                    SevenSegment {
                        height: Tokens.s(64)
                        width: implicitWidth
                        text: Time.hours + ":" + Time.minutes
                        color: Colours.displayAccent
                        glow: Tokens.s(12)
                    }
                }
                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "CONTAINMENT SEALED"
                    label: true
                    color: Colours.hazard
                    font.pixelSize: Tokens.font.body
                    font.letterSpacing: 6
                }
                Passkey {
                    anchors.horizontalCenter: parent.horizontalCenter
                    u: 0.8
                    auth: surface.auth
                    focused: keys.activeFocus
                }
            }
        }

        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.s(40)
            text: "SEALED BY  " + (Quickshell.env("USER") ?? "").toUpperCase() + "   ·   CRITICALITY CONTAINMENT SYSTEM"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: 4
        }
    }

    // asleep: black over the shut doors (Lock.dark), so the frame left on
    // the panel while the machine writes itself out is a dark one
    Rectangle {
        anchors.fill: parent
        z: 100
        color: "black"
        visible: surface.lockScreen.dark
    }
}
