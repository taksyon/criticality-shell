// modules/drawers/SpecialSign.qml
import QtQuick
import Quickshell.Hyprland
import qs.config
import qs.services
import qs.components

// An open special workspace with nothing on it shows the workspace under
// it, so it's easy to forget you're still in it. While one is open and
// empty, a sign in its colour hangs in the middle of the screen saying so,
// and a line in that colour runs round the inside of the frame. Clicking
// the sign puts the special workspace away. (bar.workspaces.specialSign)
Item {
    id: root

    required property HyprlandMonitor monitor
    required property real leftEdge
    required property real thickness
    // the bar's width when it stands on the right (bar.side)
    property real rightEdge: thickness
    property real topEdge: thickness
    property real bottomEdge: thickness
    property bool suppressed: false

    readonly property alias hitbox: sign

    readonly property HyprlandWorkspace special: Hypr.specialWorkspaceFor(monitor)
    readonly property string name: special ? Hypr.trimSpecial(special.name) : ""
    readonly property bool empty: !!special && special.toplevels.values.length === 0
    readonly property color tone: special ? Hypr.specialToneFor(name, special) : Colours.hazard
    readonly property bool wanted: Config.bar.workspaces.specialSign && empty && !suppressed

    // shown a moment after it's wanted, so passing through an empty special
    // (or one whose window is still opening) doesn't flash it
    property bool shown: false
    onShownChanged: if (shown)
        Sounds.play("flap")
    onWantedChanged: {
        if (wanted)
            delay.restart();
        else {
            delay.stop();
            shown = false;
        }
    }
    Timer {
        id: delay

        interval: 280
        onTriggered: root.shown = root.wanted
    }

    // the line round the inside of the frame
    Rectangle {
        x: root.leftEdge
        y: root.topEdge
        width: parent.width - root.leftEdge - root.rightEdge
        height: parent.height - root.topEdge - root.bottomEdge
        radius: Tokens.border.rounding
        color: "transparent"
        border.width: 2
        border.color: Colours.alpha(root.tone, 0.55)
        opacity: root.shown ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: Tokens.anim.normal
            }
        }
    }

    Item {
        id: sign

        // zero-sized when hidden, so the input mask lets the screen through
        readonly property bool live: root.shown
        x: Math.round((root.leftEdge + parent.width - root.rightEdge) / 2 - width / 2)
        y: Math.round((root.topEdge + parent.height - root.bottomEdge) / 2 - height / 2)
        width: live ? face.width : 0
        height: live ? face.height : 0

        Item {
            id: face

            // as big as its lines need: a long name, or large text
            width: Math.max(Tokens.s(440), lines.implicitWidth + Tokens.s(18) * 2)
            height: Math.max(Tokens.s(132), lines.implicitHeight + Tokens.s(24) * 2)
            opacity: root.shown ? 1 : 0
            scale: root.shown ? 1 : 0.96
            visible: opacity > 0

            Behavior on opacity {
                NumberAnimation {
                    duration: Tokens.anim.normal
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: Tokens.anim.normal
                    easing.type: Easing.OutCubic
                }
            }

            CutBox {
                anchors.fill: parent
                tl: Tokens.s(14)
                br: Tokens.s(14)
                color: Colours.alpha(Colours.plate, 0.94)
                borderColor: mouse.containsMouse ? root.tone : Colours.alpha(root.tone, 0.6)
                borderWidth: 1.5
            }

            HazardStripes {
                x: Tokens.s(18)
                y: 1.5
                width: parent.width - Tokens.s(18) * 2
                height: Tokens.s(5)
                colour: root.tone
                stripe: Tokens.s(6)
            }

            Column {
                id: lines

                anchors.centerIn: parent
                spacing: Tokens.s(8)

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Tokens.s(14)

                    Txt {
                        anchors.baseline: big.baseline
                        text: "SPECIAL WORKSPACE"
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.small
                        font.letterSpacing: Tokens.font.trackingWide
                    }
                    Txt {
                        id: big

                        text: root.name.toUpperCase()
                        color: root.tone
                        font.pixelSize: Tokens.font.huge
                        font.weight: Font.Bold
                        font.letterSpacing: 2
                    }
                }
                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    readonly property string under: root.monitor?.activeWorkspace?.name ?? ""
                    text: under ? "EMPTY  ·  WORKSPACE " + under.toUpperCase() + " SHOWS THROUGH" : "EMPTY"
                    label: true
                    color: Colours.text
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "CLICK TO PUT IT AWAY"
                    label: true
                    color: mouse.containsMouse ? root.tone : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }

            MouseArea {
                id: mouse

                anchors.fill: parent
                enabled: root.shown
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Hypr.toggleSpecial(root.name)
            }
        }
    }
}
