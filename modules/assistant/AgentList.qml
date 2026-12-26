// modules/assistant/AgentList.qml
import QtQuick

// The agents Claude has set going in this conversation, those at work first,
// each with what it is doing and how long it has taken: the list on the
// agents' plate (AgentPlate) and on a page of the low pane's menu (LowMenu).
// Its rows are only to read, but for the eye key, which goes to the call
// that set the agent going.
Sheet {
    id: agents

    // on show (the rows are made only then)
    property bool live: false

    title: "AGENTS · THIS CONVERSATION"
    empty: "NO AGENTS SET GOING YET"
    pickable: false
    items: agents.live ? agents.pane.agentRows(agents.pane.talk.agents) : []
    onActed: index => agents.pane.openAgent(String(agents.shown[index]?.ref ?? ""))
}
