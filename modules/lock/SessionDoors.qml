// modules/lock/SessionDoors.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

// The containment doors on the way out: shutting down or logging out
// (Session.depart), they shut over every screen, and the command runs once
// they have met. Not a lock: nothing is held, and if the session is still
// here a while after (Session's backstop), they open again.
Scope {
    id: root

    readonly property int doorMs: Tokens.anim.slow * 1.5

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win

            required property ShellScreen modelData
            // 0 open, 1 sealed
            property real shut: 0
            readonly property real want: Session.closing ? 1 : 0

            screen: modelData
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            anchors {
                left: true
                right: true
                top: true
                bottom: true
            }
            WlrLayershell.namespace: "criticality-doors"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            function drive(): void {
                stroke.stop();
                if (shut === want) {
                    settled();
                    return;
                }
                stroke.from = shut;
                stroke.to = want;
                stroke.start();
            }
            function settled(): void {
                if (shut === 1)
                    Session.doorsMet();
                else if (shut === 0 && !Session.closing)
                    Session.curtain = false;
            }
            onWantChanged: drive()
            Component.onCompleted: drive()

            NumberAnimation {
                id: stroke

                target: win
                property: "shut"
                duration: root.doorMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Tokens.anim.actuator
                onFinished: win.settled()
            }

            BlastDoors {
                shut: win.shut
            }
        }
    }
}
