// modules/shiftlog/OrderShot.qml
import QtQuick
import Quickshell
import qs.components
import qs.config
import qs.services

// One picture of a work order's, small: a click opens it, and on a hanging
// card the mark in its corner, held (so a slip doesn't lose it), takes it
// off. `name` is what the order calls it; one put on at another machine and
// not here yet keeps its place and says so, and is drawn when it comes.
Item {
    id: root

    required property string name
    property bool removable: false
    readonly property string file: ShiftLog.pictures.path(name)
    readonly property bool shown: thumb.status === Image.Ready
    signal removed

    width: Tokens.t(84)
    height: Tokens.t(56)

    Rectangle {
        anchors.fill: parent
        color: Colours.crust
        border.width: 1
        border.color: opener.containsMouse ? Colours.edgeStrong : Colours.edge
    }
    Image {
        id: thumb

        anchors.fill: parent
        anchors.margins: 1
        clip: true
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        // (moved into the shared folder, it is read again from there)
        retainWhileLoading: true
        sourceSize.width: 336
        sourceSize.height: 224
        source: ShiftLog.pictures.url(root.file)
    }
    // (under the mark in the corner)
    Txt {
        objectName: "shotSays"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.t(4)
        width: parent.width - Tokens.t(6)
        visible: text !== ""
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: root.file === "" ? (!ShiftLog.pictures.listed ? "" : ShiftLog.pictures.shared !== "" ? "NOT HERE YET" : "MISSING") : thumb.status === Image.Error ? "UNREADABLE" : ""
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
    MouseArea {
        id: opener

        anchors.fill: parent
        enabled: root.file !== ""
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            Sounds.play("key-down", 0.7);
            // (asked again: it may have moved since it was drawn, and in a
            // long run over many pictures `file` is told only at its end)
            const pictures = ShiftLog.pictures;
            Quickshell.execDetached(["xdg-open", pictures.path(root.name) || pictures.find(root.name) || root.file]);
        }
    }
    Rectangle {
        visible: root.removable
        anchors.right: parent.right
        anchors.top: parent.top
        width: Tokens.t(20)
        height: Tokens.t(20)
        color: Colours.crust
        border.width: 1
        border.color: remover.pressed ? Colours.accent : Colours.edge

        Icon {
            anchors.centerIn: parent
            text: "close"
            size: 13
            color: remover.pressed ? Colours.accent : Colours.label
        }
        MouseArea {
            id: remover

            anchors.fill: parent
            pressAndHoldInterval: 600
            onPressAndHold: root.removed()
        }
    }
}
