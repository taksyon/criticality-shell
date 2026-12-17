import QtQuick
import qs.config
import qs.services
import qs.components

// The SCRAM button: a red push-button inside a hazard-striped guard. Click
// for the plant power panel (shut down, restart, standby, lock, log out).
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: "session"
    readonly property bool shown: true
    readonly property bool hot: mouse.containsMouse || (popouts.current === "session")

    implicitWidth: Tokens.bar.inner
    implicitHeight: implicitWidth

    HazardStripes {
        anchors.fill: parent
        frameWidth: Tokens.s(4)
        stripe: Tokens.s(4)
        colour: root.hot ? Colours.hazard : Colours.alpha(Colours.hazard, 0.55)
    }

    Rectangle {
        id: button

        anchors.fill: parent
        anchors.margins: Tokens.s(6)
        color: root.hot ? Colours.alpha(Colours.accent, 0.3) : Colours.lampFill(Colours.accent)
        border.color: Colours.accent
        border.width: 1
        scale: mouse.pressed ? 0.92 : 1

        Behavior on color {
            CAnim { duration: Tokens.anim.fast }
        }
        Behavior on scale {
            Anim { duration: Tokens.anim.fast }
        }

        Icon {
            anchors.centerIn: parent
            text: "power_settings_new"
            size: 18
            fill: 1
            color: root.hot ? Colours.bright : Colours.accent
        }
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen("", null)
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.popouts.openPinned(root.popoutName, root)
    }
}
