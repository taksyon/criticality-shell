// modules/bar/Scram.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components

// The SCRAM button, as on the SDDM board (GuardedScram): a red mushroom
// button on a hazard-striped plate under a hinged clear guard, sized to the
// bar. A click lifts the guard and opens the plant power panel; closing the
// panel drops it again. With the guard up, holding the button down (a ring
// fills round it) asks "are you sure?", and YES trips the plant: a short
// alarm, the containment doors, then the machine goes down (Session.scram).
// Along the top or bottom of the screen (`horizontal`) it is sized to the
// bar's height instead, guard room and all.
//
// It takes only the plate's room in the bar, centred as the other entries
// are: the guard lifts out over the gap above it (and over the edge of the
// entry before it, up a side), see-through as it is. Along the top or
// bottom the plate is kept small enough that the lifted guard stays
// within the bar's height.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: "session"
    readonly property bool shown: true
    readonly property bool hot: area.containsMouse || open
    // the guard is up
    property bool open: false
    // the guard speaks for the panel that hangs from it, out and back
    // (Popouts.drive)
    readonly property bool speaks: open
    // the confirm plate is up
    property bool confirming: false
    // the hold on the button, 0 to 1
    property real progress: 0
    readonly property int holdMs: 1000

    // The bar's length left for it (set by the bar). The button keeps its
    // shape: on a bar out of length (large text, a wide bar on a short
    // screen) it is drawn smaller, and never past the bottom of the screen.
    property real maxLength: Infinity
    property bool horizontal: false
    // the bar's size across its edge: its own bar's, since a screen can
    // have a bar of a size of its own (the bar hands it over)
    property int across: Tokens.bar.widthOf(horizontal)
    readonly property int inner: across - Tokens.s(6) * 2
    readonly property real looseHeight: root.inner
    // (lying along the bar its length is only its width: the height is what
    // holds it, with room left above the plate, once centred, for the
    // lifted guard: it reaches about 0.12 w over the plate's top edge)
    // (it takes the bar's whole height, past the plates' margins, as the
    // core does)
    readonly property real w: horizontal ? Math.max(Tokens.s(20), Math.min(Math.floor((root.across - Tokens.s(4)) / 1.28), maxLength)) : Math.max(Tokens.s(28), Math.min(root.inner, Math.floor(maxLength)))

    implicitWidth: w
    implicitHeight: w

    function lift(): void {
        if (!open) {
            open = true;
            Sounds.lead(Sounds.pick("scram-guard-open", "lift"));
        }
    }
    function drop(): void {
        if (open && !confirming) {
            open = false;
            if (fill.running)
                Sounds.stop("hold-charge");
            fill.stop();
            progress = 0;
            Sounds.lead(Sounds.pick("scram-guard-close", "drop"));
        }
    }

    // the guard follows the panel down
    Connections {
        target: root.popouts

        function onCurrentChanged(): void {
            if (root.popouts.current !== root.popoutName)
                root.drop();
        }
    }

    // the hazard-striped mounting plate
    Item {
        id: plate

        width: root.w
        height: root.w

        HazardStripes {
            anchors.fill: parent
            frameWidth: Math.max(Tokens.s(3), Math.round(root.w * 0.1))
            stripe: Math.max(Tokens.s(3), Math.round(root.w * 0.08))
            colour: root.hot ? Colours.hazard : Colours.alpha(Colours.hazard, 0.6)
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: Math.max(Tokens.s(3), Math.round(root.w * 0.1))
            color: Colours.crust
            border.color: Colours.edgeStrong
            border.width: 1
        }
    }

    // the clicks: the plate lifts the guard or (with it up) drops it and
    // the panel; the button has its own, below
    MouseArea {
        id: area

        anchors.fill: plate
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (root.open) {
                root.popouts.close(true);
                root.drop();
            } else {
                root.lift();
                if (root.popouts.current !== root.popoutName)
                    root.popouts.openPinned(root.popoutName, root);
            }
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen("", null)
    }

    // the red mushroom button
    Item {
        id: button

        width: Math.round(root.w * 0.62)
        height: width
        anchors.centerIn: plate
        scale: press.pressed ? 0.92 : 1

        Behavior on scale {
            Anim {
                duration: Tokens.anim.fast
            }
        }

        // armed: a pulsing ring, while the guard is up. It never stops
        // moving, so a small window of its own draws it (see Lift)
        Lift {
            anchors.fill: parent
            anchors.margins: -Math.max(2, Math.round(root.w * 0.04))
            visible: root.open
            active: root.open && root.progress === 0 && !press.pressed
            face: Component {
                Rectangle {
                    id: glow

                    property real pulse: 0.6

                    radius: width / 2
                    color: "transparent"
                    border.color: Colours.alpha(Colours.accent, pulse)
                    border.width: Math.max(1, Math.round(root.w * 0.035))

                    SequentialAnimation on pulse {
                        loops: Animation.Infinite
                        // only while the guard is actually on screen
                        running: root.open && root.progress === 0 && (glow.QsWindow.window?.visible ?? false)

                        NumberAnimation {
                            to: 0.15
                            duration: 400
                        }
                        NumberAnimation {
                            to: 0.85
                            duration: 400
                        }
                    }
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: Qt.lighter(Colours.accent, 1.45)
                }
                GradientStop {
                    position: 0.35
                    color: Colours.accent
                }
                GradientStop {
                    position: 1.0
                    color: Qt.darker(Colours.accent, 3.2)
                }
            }
            border.color: Qt.darker(Colours.accent, 4)
            border.width: Math.max(1, Math.round(root.w * 0.02))
        }
        // the hold: a disc of light growing from the middle
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * root.progress
            height: width
            radius: width / 2
            visible: root.progress > 0
            color: Colours.alpha(Colours.bright, 0.35)
        }
        // specular highlight
        Rectangle {
            x: parent.width * 0.22
            y: parent.height * 0.1
            width: parent.width * 0.45
            height: parent.height * 0.22
            radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.22)
        }
        Txt {
            id: legend

            anchors.centerIn: parent
            visible: font.pixelSize >= Tokens.s(7)
            text: "SCRAM"
            color: Qt.darker(Colours.accent, 4)
            font.pixelSize: Math.round(button.width * 0.2)
            font.weight: Font.ExtraBold
            font.letterSpacing: 1
        }
        Icon {
            anchors.centerIn: parent
            visible: !legend.visible
            text: "power_settings_new"
            size: 14
            fill: 1
            color: Qt.darker(Colours.accent, 4)
        }

        NumberAnimation {
            id: fill

            target: root
            property: "progress"
            to: 1
            duration: root.holdMs * (1 - root.progress)
            onFinished: if (root.progress >= 1) {
                Sounds.stop("hold-charge");
                Sounds.play("hold-fire");
                root.progress = 0;
                root.confirming = true;
            }
        }
        NumberAnimation {
            id: drain

            target: root
            property: "progress"
            to: 0
            duration: 260
            easing.type: Easing.OutCubic
        }

        MouseArea {
            id: press

            anchors.fill: parent
            enabled: root.open && !root.confirming
            cursorShape: Qt.PointingHandCursor
            onPressed: {
                Sounds.prime();
                Sounds.charge();
                drain.stop();
                fill.restart();
            }
            onReleased: if (root.progress < 1) {
                if (fill.running)
                    Sounds.letGo(root.progress);
                fill.stop();
                drain.start();
            }
            onCanceled: {
                if (fill.running)
                    Sounds.letGo(root.progress);
                fill.stop();
                drain.start();
            }
        }
    }

    // the hinged clear guard, hinge along its top edge
    Item {
        id: guard

        width: Math.round(root.w * 0.8)
        height: width
        x: (root.w - width) / 2
        y: plate.y + (plate.height - height) / 2
        // up, it lets the clicks through to the button
        enabled: !root.open

        transform: Rotation {
            origin.x: guard.width / 2
            origin.y: 0
            axis {
                x: 1
                y: 0
                z: 0
            }
            angle: root.open ? 106 : 0

            Behavior on angle {
                NumberAnimation {
                    duration: Tokens.anim.slow
                    easing.type: Easing.OutBack
                    easing.overshoot: 1.2
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Math.round(root.w * 0.06)
            color: Colours.alpha(Colours.coolant, root.hot ? 0.16 : 0.1)
            border.color: Colours.alpha(Colours.coolant, 0.55)
            border.width: 1
        }
        // glare strip
        Rectangle {
            x: parent.width * 0.1
            y: parent.height * 0.08
            width: parent.width * 0.55
            height: Math.max(1, Math.round(root.w * 0.03))
            radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.18)
        }
        // hinge barrel
        Rectangle {
            width: parent.width * 0.7
            height: Math.max(2, Math.round(root.w * 0.05))
            radius: height / 2
            anchors.horizontalCenter: parent.horizontalCenter
            y: -height / 2
            color: Colours.edgeStrong
        }
    }

    // "are you sure?": only made while asked
    LazyLoader {
        active: root.confirming

        ScramConfirm {
            screen: root.QsWindow.window?.screen ?? null
            onAnswered: yes => {
                if (yes) {
                    // closed while still confirming, so drop() stays out
                    root.popouts.close(true);
                    root.confirming = false;
                    Session.scram(false);
                } else {
                    root.confirming = false;
                    root.popouts.close(true);
                    root.drop();
                }
            }
        }
    }
}
