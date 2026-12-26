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
// press anywhere else puts it down.
Item {
    id: agentPop

    required property PaneState pane
    // the AGENTS key, and the conversation, whose top it stops at
    required property Item key
    required property Item box

    objectName: "agentPop"
    // where the key is, in the plate's space (read again as it
    // opens, or as the pane changes size)
    readonly property point at: {
        visible;
        width;
        height;
        return agentPop.key.mapToItem(agentPop, 0, 0);
    }
    readonly property real gap: Tokens.s(6)

    anchors.fill: parent
    visible: agentPop.pane.agentsOut && agentPop.pane.shown
    z: 20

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
        Sheet {
            id: agentList
            pane: agentPop.pane

            anchors.margins: agentPlate.pad
            anchors.topMargin: agentPlate.pad + Tokens.s(4)
            own: true
            title: "AGENTS · THIS CONVERSATION"
            empty: "NO AGENTS SET GOING YET"
            pickable: false
            // (made only while it is up)
            items: agentPop.visible ? agentPop.agentRows(agentPop.pane.talk.agents) : []
            onClosed: agentPop.pane.agentsOut = false
            onActed: index => agentPop.pane.openAgent(String(agentList.shown[index]?.ref ?? ""))
        }
    }

    // the agents list: those at work, then those finished, latest first
    function agentRows(list: var): var {
        const at = list.filter(a => a.status === "run");
        const done = list.filter(a => a.status !== "run").reverse();
        let rows = [];
        if (at.length > 0)
            rows = rows.concat([
                {
                    head: true,
                    label: "AT WORK"
                }
            ], at.map(a => agentPop.agentRow(a)));
        if (done.length > 0)
            rows = rows.concat([
                {
                    head: true,
                    label: "FINISHED"
                }
            ], done.map(a => agentPop.agentRow(a)));
        return rows;
    }

    // an agent as a row of the agents list
    // (a running one's time ticks in the row itself, from `since`: the
    // list stays as it is from one second to the next)
    function agentRow(a: var): var {
        const took = a.status === "run" ? -1 : a.took >= 0 ? a.took : a.ended > 0 ? a.ended - a.started : -1;
        const word = ({
                run: "RUNNING",
                done: "DONE",
                failed: "FAILED",
                stopped: "STOPPED",
                ended: "ENDED"
            })[a.status] ?? a.status.toUpperCase();
        const said = [a.type + (a.kind === "workflow" ? " workflow" : "") + (a.background ? " · background" : "") + (a.depth > 1 ? " · nested" : "")];
        if (a.model !== "")
            said.push(a.model.replace(/^claude-/, ""));
        if (a.tools >= 0)
            said.push(a.tools + (a.tools === 1 ? " tool" : " tools"));
        if (a.tokens >= 0)
            said.push((a.tokens >= 1000 ? (a.tokens / 1000).toFixed(1) + "k" : a.tokens) + " tokens");
        if (a.kind === "workflow" && a.status === "run" && a.phases > 0)
            said.push("stage " + Math.max(1, a.phase) + " of " + a.phases + (a.phaseTitle ? ": " + a.phaseTitle : ""));
        if (a.kind === "workflow" && a.units > 0)
            said.push(a.unitsDone + " of " + a.units + " agents through");
        if (a.status === "run" && a.last !== "")
            said.push(a.last + (a.doing !== "" ? ": " + a.doing : ""));
        else if (a.status !== "run" && a.summary !== "")
            said.push(a.summary.replace(/\s+/g, " "));
        return {
            label: a.description || a.type || "agent",
            detail: word + (took >= 0 ? " " + agentPop.pane.clock(took) : ""),
            since: a.status === "run" ? a.started : 0,
            note: said.filter(t => t.trim() !== "").join(" · "),
            icon: a.kind === "workflow" ? "account_tree" : a.background ? "schedule" : "smart_toy",
            lit: a.status === "run",
            ref: a.ref,
            act: a.ref !== "" ? "visibility" : "",
            actTip: "Where it was set going, in the conversation"
        };
    }
}
