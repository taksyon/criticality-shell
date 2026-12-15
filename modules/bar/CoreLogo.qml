import QtQuick
import qs.config
import qs.services
import qs.components

// The reactor, live: rings spin faster as CPU load rises, and the core
// SCRAMs (dims, red trefoil) if the CPU runs past the temperature limit.
// Hover for the core monitor; click to pin it.
Item {
    id: root

    required property Item popouts
    readonly property string popoutName: "core"
    readonly property bool shown: true

    // the fuel channels open where the core monitor does
    function anchorFor(name: string): Item {
        return name === "channels" ? root : null;
    }

    implicitWidth: Tokens.bar.width - 4
    implicitHeight: implicitWidth

    CoreView {
        anchors.fill: parent
        anchors.margins: -1
        activity: Plant.activity
        scram: Plant.overTemp
        showGlow: true
    }

    HoverHandler {
        onHoveredChanged: if (hovered)
            root.popouts.hoverOpen(root.popoutName, root)
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.popouts.openPinned(root.popoutName, root)
    }
}
