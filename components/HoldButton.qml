// components/HoldButton.qml
import QtQuick
import qs.config
import qs.services

// Press and hold to confirm (from the SDDM plant-power panel): a bar fills
// while held; let go early to cancel. Fires `activated` when full. With the
// keys on it (Tab reaches it), Enter or Space held does the same.
Item {
    id: root

    property string label
    property string detail
    property string icon
    property color accent: Colours.hazard
    property int holdMs: Config.session.holdMs
    property real progress: 0

    // what it sounds like when the hold completes
    property string sound: "hold-fire"

    signal activated

    implicitWidth: Tokens.s(250)
    implicitHeight: Tokens.s(52)
    activeFocusOnTab: true

    function press(): void {
        Sounds.charge();
        drain.stop();
        fill.restart();
    }
    function release(): void {
        if (progress >= 1)
            return;
        // (not over the drain of a hold that went through, or one already
        // let go)
        if (fill.running)
            Sounds.letGo(progress);
        fill.stop();
        drain.start();
    }
    Keys.onPressed: event => {
        if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space)
            return;
        if (!event.isAutoRepeat)
            press();
        event.accepted = true;
    }
    Keys.onReleased: event => {
        if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space)
            return;
        if (!event.isAutoRepeat)
            release();
        event.accepted = true;
    }
    onActiveFocusChanged: if (!activeFocus && progress > 0)
        release()
    // gone under the finger (its panel put away)
    Component.onDestruction: if (fill.running)
        Sounds.stop("hold-charge")

    NumberAnimation {
        id: fill

        target: root
        property: "progress"
        to: 1
        duration: root.holdMs * (1 - root.progress)
        onFinished: if (root.progress >= 1) {
            Sounds.stop("hold-charge");
            Sounds.play(root.sound);
            root.activated();
            drain.start();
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

    Rectangle {
        anchors.fill: parent
        color: Colours.alpha(Colours.crust, 0.6)
        border.color: mouse.containsMouse || root.progress > 0 || root.activeFocus ? root.accent : Colours.edgeStrong
        border.width: root.activeFocus ? 2 : 1

        Behavior on border.color {
            CAnim {
                duration: Tokens.anim.fast
            }
        }
    }
    Rectangle {
        x: 2
        y: 2
        height: parent.height - 4
        width: (parent.width - 4) * root.progress
        color: Colours.alpha(root.accent, 0.26)
    }
    Rectangle {
        width: Tokens.s(3)
        height: parent.height
        color: root.accent
    }

    Column {
        x: Tokens.s(18)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.s(4)

        Txt {
            text: root.label
            color: Colours.bright
            font.pixelSize: Tokens.font.body
            font.weight: Font.Bold
            font.letterSpacing: Tokens.font.tracking
        }
        Txt {
            text: root.progress > 0 && root.progress < 1 ? "HOLD…  " + Math.round(root.progress * 100) + "%" : root.detail
            label: true
            color: root.progress > 0 ? root.accent : Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
    }

    Icon {
        id: sign

        readonly property bool crossHot: root.icon === "close" && mouse.containsMouse && root.enabled

        anchors.right: parent.right
        anchors.rightMargin: Tokens.s(14)
        anchors.verticalCenter: parent.verticalCenter
        text: root.icon
        size: 20
        color: crossHot ? Colours.accent : root.progress > 0 || mouse.containsMouse ? root.accent : Colours.engraving

        // a ✕ glows red under the pointer (CrossGlow)
        Loader {
            active: root.icon === "close"
            sourceComponent: CrossGlow {
                // (`mark` in there is the glow's own: the glyph has another name)
                mark: sign
                on: sign.crossHot
            }
        }
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: root.press()
        onReleased: root.release()
        onCanceled: root.release()
    }
}
