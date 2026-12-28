// components/EnclosureRow.qml
import QtQuick
import qs.config
import qs.services

// A file put on something the shell keeps (services/Enclosures.qml): the
// icon of its kind, its name and its size. A click opens it in the program
// for its kind; the mark at its end, held, takes it off. One that is only
// on the machine it was put on says MISSING.
Item {
    id: root

    required property Enclosures store
    // as its owner keeps it, "my7at0k3x/report.pdf"
    required property string file
    // sizes as a form window's (Tokens.t) or the frame's (Tokens.s)
    property bool form: false

    readonly property real size: store.size(file)
    readonly property bool here: size >= 0

    signal takenOff

    function u(n: real): real {
        return form ? Tokens.t(n) : Tokens.s(n);
    }

    implicitHeight: Math.max(u(26), name.implicitHeight + u(8))

    Rectangle {
        anchors.fill: parent
        color: Colours.crust
        border.width: 1
        border.color: opener.containsMouse && root.here ? Colours.edgeStrong : Colours.edge
    }
    Icon {
        id: kind

        x: root.u(8)
        anchors.verticalCenter: parent.verticalCenter
        text: Files.glyph((/\.([^.]+)$/.exec(name.text)?.[1] ?? "").toLowerCase(), false, false)
        size: root.form ? Tokens.ti(14) : 14
        color: root.here ? Colours.coolant : Colours.engraving
    }
    Txt {
        id: name

        objectName: "enclosureName"
        x: kind.x + kind.width + root.u(8)
        anchors.verticalCenter: parent.verticalCenter
        width: weight.x - x - root.u(8)
        elide: Text.ElideMiddle
        text: root.store.name(root.file)
        color: root.here ? Colours.text : Colours.engraving
        font.pixelSize: Tokens.font.small
    }
    Txt {
        id: weight

        objectName: "enclosureSize"
        anchors.right: mark.left
        anchors.rightMargin: root.u(8)
        anchors.verticalCenter: parent.verticalCenter
        // (the mark's own word, while the pointer is on it)
        text: remover.containsMouse ? "HOLD TO TAKE OFF" : root.here ? Files.size(root.size) : "MISSING"
        label: true
        color: remover.containsMouse ? Colours.accent : Colours.label
        font.pixelSize: Tokens.font.tiny
    }
    MouseArea {
        id: opener

        anchors.fill: parent
        anchors.rightMargin: mark.width
        enabled: root.here
        hoverEnabled: true
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.store.open(root.file)
    }
    Item {
        id: mark

        objectName: "enclosureOff"
        anchors.right: parent.right
        width: root.u(26)
        height: parent.height

        Icon {
            anchors.centerIn: parent
            text: "close"
            size: root.form ? Tokens.ti(13) : 13
            color: remover.containsMouse ? Colours.accent : Colours.label
        }
        MouseArea {
            id: remover

            anchors.fill: parent
            hoverEnabled: true
            pressAndHoldInterval: 600
            onPressAndHold: {
                Sounds.play("lever-off");
                root.takenOff();
            }
        }
    }
}
