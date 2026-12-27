// modules/notifications/Card.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.services
import qs.components

// One notification as an annunciator card: a lamp strip down the left in
// the urgency's colour (critical: red, under a band of hazard striping),
// the app and when, the summary and body, the app's picture, and its
// actions as keys. Click it for the app's default action; the cross, a
// right-click or a two-finger swipe to the right dismisses it (the card
// follows the fingers, and springs back if let go short). In a popup
// (`popup`) a rod along the bottom runs down until it goes, and the pointer
// on it holds it.
Item {
    id: root

    // (null once destroyed: a card the log's list keeps aside to hand on
    // still holds the entry it showed, so every read here allows for that)
    required property QtObject entry
    property bool popup: false
    // the time "now" for the age (ticked by whoever shows it)
    property real now: Date.now()

    readonly property color lamp: entry?.critical ? Colours.accent : entry?.low ? Colours.overlay1 : Colours.coolant
    readonly property string iconSource: Notifs.iconSource(entry?.appIcon ?? "")
    readonly property string imageSource: Notifs.iconSource(entry?.image ?? "")

    implicitHeight: body.y + body.height + Tokens.s(12)

    // how far a two-finger swipe has pushed it right
    property real travel: 0
    property bool swiping: false
    property bool gone: false

    transform: Translate {
        x: root.travel
    }
    opacity: 1 - 0.6 * Math.min(1, root.travel / Math.max(1, root.width))

    Behavior on travel {
        enabled: !root.swiping
        Anim {
            duration: Tokens.anim.normal
        }
    }

    // A horizontal two-finger scroll (natural scrolling: fingers right is a
    // positive delta). A third of the card's width dismisses it.
    function swipe(w): void {
        // (one swipe dismisses one: Notifs.swipeSpent)
        if (Notifs.swipeIsSpent() || gone)
            return;
        const d = w.pixelDelta.x !== 0 ? w.pixelDelta.x : w.angleDelta.x / 8;
        swiping = true;
        settle.restart();
        travel = Math.max(0, travel + d);
        if (travel > width / 3) {
            gone = true;
            Notifs.swipeDone();
            swiping = false;
            travel = width;
            Sounds.play("dismiss");
            Notifs.dismiss(entry);
        }
    }

    // back in place and whole (a delegate handed on to another entry), and
    // as tall as this one asks for now: a Column is laid out only as the
    // frame is drawn, and until then the log put the card in its place by
    // the height of the one it was before
    function reset(): void {
        texts.forceLayout();
        settle.stop();
        swiping = true;
        travel = 0;
        gone = false;
        swiping = false;
    }

    Timer {
        id: settle

        interval: 160
        onTriggered: {
            root.swiping = false;
            if (!root.gone)
                root.travel = 0;
        }
    }

    function age(t: real): string {
        const s = Math.max(0, Math.floor((now - t) / 1000));
        if (s < 60)
            return "NOW";
        if (s < 3600)
            return Math.floor(s / 60) + "M AGO";
        if (s < 86400)
            return Math.floor(s / 3600) + "H AGO";
        return Qt.formatDateTime(new Date(t), "dd MMM").toUpperCase();
    }

    HoverHandler {
        id: hover

        onHoveredChanged: if (root.popup && root.entry)
            root.entry.held = hovered
    }

    CutBox {
        anchors.fill: parent
        tl: Tokens.s(10)
        br: Tokens.s(10)
        color: hover.hovered ? Colours.plateRaised : Colours.plate
        borderColor: root.entry?.critical ? Colours.alpha(Colours.accent, 0.7) : hover.hovered ? Colours.overlay0 : Colours.edgeStrong
    }

    // the lamp strip
    Rectangle {
        x: 1
        y: Tokens.s(12)
        width: Tokens.s(3)
        height: parent.height - Tokens.s(12) * 2
        color: root.lamp
        opacity: root.entry?.read && !root.popup ? 0.45 : 1
    }

    HazardStripes {
        visible: root.entry?.critical ?? false
        x: Tokens.s(12)
        y: 1
        width: parent.width - Tokens.s(12) * 2
        height: Tokens.s(4)
        colour: Colours.accent
        stripe: Tokens.s(5)
    }

    // whole card: the default action, or right-click to dismiss. It stays
    // where the card started while a swipe slides the card away, so the
    // pointer doesn't drop off it partway and end the swipe.
    MouseArea {
        x: -root.travel
        width: parent.width
        height: parent.height
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: Qt.PointingHandCursor
        onClicked: m => {
            if (m.button === Qt.LeftButton)
                root.entry?.activate();
            else {
                Sounds.play("dismiss");
                Notifs.dismiss(root.entry);
            }
        }
        // sideways is a swipe; up and down scroll the log under it
        onWheel: w => {
            if (Math.abs(w.angleDelta.x) <= Math.abs(w.angleDelta.y)) {
                w.accepted = false;
                return;
            }
            root.swipe(w);
        }
    }

    // APP NAME ................................ 5M AGO  ×
    Item {
        id: head

        x: Tokens.s(14)
        y: Tokens.s(10)
        width: parent.width - Tokens.s(14) - Tokens.s(12)
        height: Math.max(Tokens.s(18), when.implicitHeight)

        Item {
            id: appIcon

            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.s(16)
            height: Tokens.s(16)

            IconImage {
                anchors.fill: parent
                visible: root.iconSource.length > 0 && status !== Image.Error
                source: root.iconSource
                // (a file the sender named is read off the shell's own
                // thread; a theme icon is looked up at once, as before)
                asynchronous: root.iconSource.startsWith("file:")
            }
            Icon {
                anchors.centerIn: parent
                visible: root.iconSource.length === 0
                text: root.entry?.critical ? "warning" : "notifications"
                size: 15
                fill: 1
                color: root.lamp
            }
        }
        Txt {
            anchors.left: appIcon.right
            anchors.leftMargin: Tokens.s(8)
            anchors.right: when.left
            anchors.rightMargin: Tokens.s(8)
            anchors.verticalCenter: parent.verticalCenter
            text: root.entry?.appName || "UNKNOWN SOURCE"
            label: true
            elide: Text.ElideRight
            color: root.entry?.critical ? Colours.accent : Colours.label
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            id: when

            anchors.right: cross.left
            anchors.rightMargin: Tokens.s(6)
            anchors.verticalCenter: parent.verticalCenter
            text: root.age(root.entry?.time ?? 0)
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Icon {
            id: cross

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "close"
            size: 16
            color: crossMouse.containsMouse ? Colours.accent : Colours.engraving

            MouseArea {
                id: crossMouse

                anchors.fill: parent
                anchors.margins: -Tokens.s(4)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("dismiss");
                    Notifs.dismiss(root.entry);
                }
            }
        }
    }

    Item {
        id: body

        x: Tokens.s(14)
        y: head.y + head.height + Tokens.s(6)
        width: parent.width - Tokens.s(14) - Tokens.s(12)
        height: Math.max(texts.height, picture.visible ? picture.height : 0) + (keys.visible ? keys.height + Tokens.s(10) : 0)

        Rectangle {
            id: picture

            visible: root.imageSource.length > 0 && img.status !== Image.Error
            width: Tokens.s(48)
            height: Tokens.s(48)
            color: Colours.crust
            border.color: Colours.edgeStrong
            border.width: 1

            Image {
                id: img

                anchors.fill: parent
                anchors.margins: 1
                source: root.imageSource
                fillMode: Image.PreserveAspectCrop
                // (the sender's file, of any size: never read on the
                // shell's own thread)
                asynchronous: true
                sourceSize.width: 96
                sourceSize.height: 96
            }
        }

        Column {
            id: texts

            x: picture.visible ? picture.width + Tokens.s(12) : 0
            width: parent.width - x
            spacing: Tokens.s(4)

            Text {
                width: parent.width
                visible: text.length > 0
                text: root.entry?.summary ?? ""
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
                color: Colours.bright
                font.family: Tokens.font.sans
                font.pixelSize: Tokens.font.body
                font.weight: Font.DemiBold
                renderType: Text.NativeRendering
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: Notifs.bodyText(root.entry?.body ?? "")
                wrapMode: Text.Wrap
                maximumLineCount: root.popup ? 4 : 6
                elide: Text.ElideRight
                textFormat: Text.StyledText
                color: Colours.text
                linkColor: Colours.coolant
                font.family: Tokens.font.sans
                font.pixelSize: Tokens.font.small
                renderType: Text.NativeRendering
                onLinkActivated: link => Notifs.openLink(link)
            }
        }

        // the app's actions
        Row {
            id: keys

            readonly property int n: root.entry?.actions?.length ?? 0

            visible: n > 0
            anchors.bottom: parent.bottom
            width: parent.width
            height: Tokens.s(30)
            spacing: Tokens.s(6)

            Repeater {
                model: root.entry?.actions ?? []

                Key {
                    required property var modelData

                    width: (keys.width - keys.spacing * (keys.n - 1)) / keys.n
                    height: Tokens.s(30)
                    text: modelData?.text ?? ""
                    fontSize: Tokens.font.tiny
                    onClicked: root.entry?.invoke(modelData)
                }
            }
        }
    }

    // a popup's time running down
    Rectangle {
        visible: root.popup && !root.entry?.critical
        x: Tokens.s(12)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.s(3)
        width: (parent.width - Tokens.s(12) * 2) * (root.entry?.left ?? 0)
        height: 2
        color: Colours.alpha(root.lamp, root.entry?.held ? 0.35 : 0.8)
    }
}
