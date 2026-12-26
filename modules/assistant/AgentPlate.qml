// modules/assistant/AgentPlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The agents' plate: the agents Claude has set going in this
// conversation, those at work first, each with what it is doing and
// how long it has taken, risen from the AGENTS key over the
// conversation, which stays on show under it. A row's eye key goes
// to the call that set the agent going. The key again, Escape or a
// press anywhere else puts it down. (In a low pane the list is a page of
// the menu, LowMenu; on a wide desk it is a part of the column at the
// right, WorkColumn.)
Item {
    id: agentPop

    required property PaneState pane
    // the AGENTS key, and the conversation, whose top it stops at
    required property Item key
    required property Item box

    objectName: "agentPop"
    // counted on once the pane is laid out another way under it
    property int laid: 0

    function settle(): void {
        laid++;
    }

    // where the key is, in the plate's space (read again as it opens, as
    // the pane changes size, and once its keys have their new places)
    readonly property point at: {
        visible;
        width;
        height;
        laid;
        return agentPop.key.mapToItem(agentPop, 0, 0);
    }
    readonly property real gap: Tokens.s(6)

    anchors.fill: parent
    visible: agentPop.pane.agentsOut && agentPop.pane.shown && !agentPop.pane.low
    z: 20

    onHeightChanged: Qt.callLater(settle)
    onWidthChanged: Qt.callLater(settle)
    Connections {
        target: agentPop.pane

        function onDeskChanged(): void {
            Qt.callLater(agentPop.settle);
        }
        function onLowChanged(): void {
            Qt.callLater(agentPop.settle);
        }
        // (the column at the right has them now)
        function onWorkShownChanged(): void {
            if (agentPop.pane.workShown)
                agentPop.pane.agentsOut = false;
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: {
            agentPop.pane.agentsOut = false;
            agentPop.pane.engage();
        }
        onWheel: wheel => wheel.accepted = true
    }
    Item {
        id: agentPlate

        objectName: "agentPlate"
        readonly property real pad: Tokens.s(8)

        width: Math.min(parent.width - Tokens.s(8), Tokens.s(460))
        height: Math.max(Tokens.s(100), Math.min(agentPop.at.y - agentPop.gap - agentPop.box.y, agentList.fullHeight + pad * 2 + Tokens.s(4)))
        x: Math.max(Tokens.s(4), Math.min(parent.width - width - Tokens.s(4), agentPop.at.x))
        y: Math.max(Tokens.s(4), agentPop.at.y - agentPop.gap - height)

        // (its own presses stop here)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }
        CutBox {
            anchors.fill: parent
            tl: Tokens.s(8)
            br: Tokens.s(8)
            color: Colours.plateRaised
            borderColor: Colours.alpha(Colours.peach, 0.55)
        }
        // the lit strip along the top, and a tick at the foot over
        // the key it rose from
        Rectangle {
            x: Tokens.s(10)
            y: 1
            width: parent.width - Tokens.s(20)
            height: Tokens.s(2)
            color: Colours.peach
        }
        Rectangle {
            x: Math.max(Tokens.s(4), Math.min(parent.width - width - Tokens.s(10), agentPop.at.x - agentPlate.x + agentPop.key.width / 2 - width / 2))
            y: parent.height - height - 1
            width: Tokens.s(18)
            height: Tokens.s(2)
            color: Colours.alpha(Colours.peach, 0.7)
        }
        AgentList {
            id: agentList

            pane: agentPop.pane
            anchors.margins: agentPlate.pad
            anchors.topMargin: agentPlate.pad + Tokens.s(4)
            own: true
            live: agentPop.visible
            onClosed: agentPop.pane.agentsOut = false
        }
    }
}
