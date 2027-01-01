// components/ListRow.qml
import QtQuick
import QtQuick.Layouts
import qs.config
import qs.services

// One selectable line in a popout list (networks, devices, sinks).
// `active` marks the current one with the panel's tab-and-wash treatment.
Item {
    id: root

    property string icon
    property string text
    property string detail
    property string trailing
    // a small glyph before the trailing word, in its colour (a battery)
    property string trailingIcon
    property bool active
    property bool busy
    property color accent: Colours.coolant
    property color trailingColour: active ? accent : Colours.engraving

    signal clicked

    implicitWidth: Tokens.s(300)
    // two lines of text at a large font scale are taller than the row was
    implicitHeight: Math.max(Tokens.s(34), lines.implicitHeight + Tokens.s(2))

    Rectangle {
        anchors.fill: parent
        color: root.active ? Colours.alpha(root.accent, 0.1) : mouse.containsMouse && root.enabled ? Colours.plateRaised : "transparent"
        border.color: root.active ? Colours.alpha(root.accent, 0.45) : "transparent"
        border.width: 1
    }
    Rectangle {
        visible: root.active
        width: 2
        height: parent.height
        color: root.accent
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Tokens.s(10)
        anchors.rightMargin: Tokens.s(10)
        spacing: Tokens.s(10)

        Icon {
            visible: root.icon.length > 0
            text: root.icon
            size: 17
            fill: root.active ? 1 : 0
            color: root.active ? root.accent : root.enabled ? Colours.label : Colours.engraving
        }
        Column {
            id: lines

            Layout.fillWidth: true
            spacing: 1

            Txt {
                width: parent.width
                text: root.text
                elide: Text.ElideRight
                color: root.active ? Colours.bright : root.enabled ? Colours.text : Colours.engraving
            }
            Txt {
                visible: text.length > 0
                width: parent.width
                text: root.detail
                elide: Text.ElideRight
                label: true
                font.pixelSize: Tokens.font.tiny
                color: root.active ? root.accent : Colours.engraving
            }
        }
        Icon {
            visible: root.trailingIcon.length > 0 && !root.busy
            Layout.rightMargin: -Tokens.s(6)
            text: root.trailingIcon
            size: 14
            fill: 1
            color: root.trailingColour
        }
        Txt {
            visible: text.length > 0
            text: root.busy ? "· · ·" : root.trailing
            label: true
            font.pixelSize: Tokens.font.tiny
            color: root.trailingColour
        }
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            Sounds.play("key-down", 0.7);
            root.clicked();
        }
    }
}
