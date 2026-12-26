// modules/assistant/WorkflowBar.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The workflows at work on the assistant's pane: a line each (three at
// most, one in a low pane, then how many more), its rod filling as its
// phases go by, the tokens it has spent so far and about how long it has
// left beside it (Assistant.workflowStep); a sweep along the rod for one
// that says nothing of how far it has got. The stage it is in is in a tip
// on its name, and in the agents' plate (AgentPlate).
Column {
    id: flows

    required property PaneState pane

    objectName: "workflowBar"
    width: parent.width
    spacing: Tokens.s(3)
    visible: flows.pane.workflows.length > 0

    Repeater {
        // (a count, not the rows: the rows are new with every
        // message, and lines made again would lose their sweep's
        // place and what is selected in them)
        model: Math.min(flows.pane.low ? 1 : 3, flows.pane.workflows.length)

        Item {
            id: flow

            required property int index
            readonly property var modelData: flows.pane.workflows[flow.index] ?? ({})
            readonly property bool known: flow.modelData.share >= 0
            // The name comes first: on a narrow line the tokens go when it
            // would have less than this (the agents' plate says them too),
            // and then the rod
            readonly property real least: Tokens.s(56)
            readonly property real room: width - flowName.x - flowLeft.width - Tokens.s(8)
            readonly property bool rodFits: room - Tokens.s(68) >= least
            readonly property bool tokensFit: room - Tokens.s(68) - flowTokens.width - Tokens.s(10) >= least
            // (the rod's length as the name gives way to it; fewer
            // cells when it is short)
            readonly property real rodFrom: flowName.x + flowName.width + Tokens.s(8)
            // (up to the tokens, or to the time where none are said)
            readonly property real rodTo: flowTokens.visible ? flowTokens.x : flowLeft.x
            readonly property real rodWidth: Math.max(0, rodTo - rodFrom - Tokens.s(8))
            readonly property int rodCells: rodWidth >= Tokens.s(100) ? 20 : 10

            objectName: "workflowRow"
            width: parent.width
            height: Math.max(Tokens.s(16), flowName.implicitHeight)

            Icon {
                id: flowIcon

                anchors.verticalCenter: parent.verticalCenter
                text: "account_tree"
                size: 12
                color: Colours.hazard
            }
            Txt {
                id: flowName

                objectName: "workflowName"
                x: flowIcon.width + Tokens.s(6)
                // (a third of the line, giving way to a rod of
                // s(60) at the least)
                width: flow.rodFits ? Math.max(flow.least, Math.min(Math.round((parent.width - x) * 0.34), flow.rodTo - x - Tokens.s(16) - Tokens.s(60))) : Math.max(0, flow.room)
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                maximumLineCount: 1
                text: flows.pane.workflowName(flow.modelData)
                color: Colours.label
                font.family: flows.pane.summaryFace
                font.pixelSize: flows.pane.summaryPx

                Pick {
                    pane: flows.pane
                }
                HoverHandler {
                    id: overName
                }
                // the stage it is in, which its line has no room for (and
                // the name whole, where the line cuts it short)
                SetTip {
                    objectName: "workflowTip"
                    source: overName
                    want: overName.hovered
                    text: (flowName.truncated ? flowName.text + "\n" : "") + flows.pane.workflowStage(flow.modelData)
                }
            }
            RodBar {
                objectName: "workflowRod"
                visible: flow.known && flow.rodFits
                x: flow.rodFrom
                width: flow.rodWidth
                height: Tokens.s(5)
                anchors.verticalCenter: parent.verticalCenter
                cells: flow.rodCells
                value: Math.max(0, flow.modelData.share)
                colour: Colours.hazard
                offColour: Colours.surface0
                // (stepped by the stream, not faded: a fade would be
                // a run of frames of the whole window)
                animate: false
            }
            Sweep {
                objectName: "workflowSweep"
                visible: !flow.known && flow.rodFits
                running: flows.pane.shown && flow.rodFits
                x: flow.rodFrom
                width: flow.rodWidth
                cells: flow.rodCells
                lit: flow.rodCells / 5
                height: Tokens.s(5)
                anchors.verticalCenter: parent.verticalCenter
            }
            Txt {
                id: flowTokens

                objectName: "workflowTokens"
                visible: text !== "" && flow.tokensFit
                anchors.right: flowLeft.left
                anchors.rightMargin: Tokens.s(10)
                anchors.verticalCenter: parent.verticalCenter
                // (as wide as a figure of its longest kind, so the
                // rod keeps its length as it counts up)
                width: Math.max(implicitWidth, widestTokens.width)
                horizontalAlignment: Text.AlignRight
                text: flows.pane.workflowTokens(flow.modelData)
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny

                TextMetrics {
                    id: widestTokens

                    font: flowTokens.font
                    text: "00.0K TOK"
                }
                Pick {
                    pane: flows.pane
                }
            }
            Txt {
                id: flowLeft

                objectName: "workflowLeft"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                // (as wide as its longest words, so the rod keeps
                // its length as they change)
                width: Math.max(implicitWidth, widest.width)
                horizontalAlignment: Text.AlignRight
                text: flows.pane.workflowWords(flow.modelData, flows.pane.now)
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny

                TextMetrics {
                    id: widest

                    font: flowLeft.font
                    // (the widest they come to: an hour's figure,
                    // a digit to spare, as the digits differ)
                    text: "ABOUT 00 H 00 MIN LEFT"
                }
                Pick {
                    pane: flows.pane
                }
            }
        }
    }
    Txt {
        visible: !flows.pane.low && flows.pane.workflows.length > 3
        width: parent.width
        text: "+" + (flows.pane.workflows.length - 3) + " MORE · AGENTS"
        label: true
        elide: Text.ElideRight
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
}
