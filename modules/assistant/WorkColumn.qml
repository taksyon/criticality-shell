// modules/assistant/WorkColumn.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// UNDER WAY, the right column of the assistant's desk where the window is
// wide enough for it: the workflows at work on the tab with how far each has
// got, the agents set going in this conversation, those at work first, and
// the files Claude has changed in it, the last changed first. An agent's eye
// key goes to the call that set it going; a press on a file opens it, a
// right click has the menu a link in a reply has. Its fold key puts the
// column away, and a key at the end of the strip over the conversation
// (DeskBar) brings it back. The AGENTS key in the box brings it out too,
// and with it out goes to the agents in it, whose heading lights a moment
// (and says so where there are none).
// It is read again at most once a second, however fast a workflow says how
// it goes, and only while the window is where it can be seen.
Item {
    id: work

    required property PaneState pane
    readonly property real pad: Tokens.s(10)
    readonly property bool live: work.pane.workShown && work.pane.inView

    // what the lines are, top to bottom, each {kind, ...}: the view has a
    // count and each line looks its own up, so that a word changed in one
    // makes no line again
    property var rows: []

    function take(): void {
        if (!live)
            return;
        const talk = work.pane.talk;
        const out = [];
        const flows = talk.workflowsRunning;
        const rest = work.pane.agentRows(talk.agents.filter(a => !(a.kind === "workflow" && a.status === "run")));
        const files = changed(talk.log);
        if (flows.length > 0)
            out.push({
                kind: "head",
                text: "WORKFLOWS",
                more: String(flows.length)
            });
        for (const f of flows)
            out.push({
                kind: "flow",
                its: f
            });
        // (asked for, or with files under it that are no answer to where
        // the agents are)
        if (rest.length === 0 && flows.length === 0 && (files.length > 0 || pointed))
            out.push({
                kind: "head",
                text: "AGENTS",
                more: "NONE YET",
                agents: true
            });
        for (const r of rest)
            out.push(r.head ? {
                kind: "head",
                text: "AGENTS · " + r.label,
                more: "",
                agents: true
            } : {
                kind: "agent",
                its: r
            });
        if (files.length > 0)
            out.push({
                kind: "head",
                text: "FILES CHANGED",
                more: String(files.length)
            });
        for (const f of files)
            out.push({
                kind: "file",
                its: f
            });
        rows = out;
    }
    // the files Claude edited or wrote in this conversation, but for what
    // failed or was refused: {path, n (how many times), wrote (written
    // whole, the last time), at (its last row)}
    function changed(log: var): var {
        const by = ({});
        for (let i = 0; i < log.count; i++) {
            const r = log.get(i);
            if (r.role !== "tool" || !["Edit", "MultiEdit", "Write", "NotebookEdit"].includes(r.tag) || r.outcome === "denied" || r.outcome === "err" || !r.body.startsWith("/"))
                continue;
            const was = by[r.body];
            by[r.body] = {
                path: r.body,
                n: (was?.n ?? 0) + 1,
                wrote: r.tag === "Write",
                at: i
            };
        }
        return Object.values(by).sort((a, b) => b.at - a.at);
    }
    function soon(): void {
        if (live && !wait.running)
            wait.start();
    }
    // the AGENTS key: to the agents, their headings (or the workflows', which
    // are agents too) lit a moment
    property bool pointed: false
    function point(): void {
        pointed = true;
        unpoint.restart();
        take();
        const at = rows.findIndex(r => r.agents === true);
        if (at >= 0 && rows[0].text !== "WORKFLOWS")
            view.positionViewAtIndex(at, ListView.Beginning);
        else
            view.positionViewAtBeginning();
    }
    Timer {
        id: unpoint

        interval: 1600
        onTriggered: {
            work.pointed = false;
            work.take();
        }
    }

    objectName: "workColumn"
    onLiveChanged: take()
    Component.onCompleted: take()

    // (a line come or gone is there at once if nothing was a moment ago;
    // after it, what has gathered in a second)
    Timer {
        id: wait

        interval: 400
        onTriggered: work.take()
    }
    Connections {
        target: work.live ? work.pane : null

        function onAgentsAsked(): void {
            work.point();
        }
        function onNowChanged(): void {
            work.take();
        }
        function onTalkChanged(): void {
            work.take();
            view.positionViewAtBeginning();
        }
    }
    Connections {
        target: work.live ? work.pane.talk : null

        function onAgentsRunningChanged(): void {
            work.soon();
        }
    }
    Connections {
        target: work.live ? work.pane.talk.log : null

        function onCountChanged(): void {
            work.soon();
        }
    }

    CutBox {
        anchors.fill: parent
        tl: Tokens.s(12)
        br: Tokens.s(12)
        color: Colours.plate
        borderColor: Colours.edge
    }
    Rectangle {
        x: Tokens.s(16)
        y: 1
        width: Tokens.s(46)
        height: Tokens.s(2)
        color: work.pane.talk.agentsRunning > 0 ? Colours.hazard : Colours.surface2
    }
    Pip {
        id: lamp

        x: work.pad + Tokens.s(4)
        anchors.verticalCenter: title.verticalCenter
        color: work.pane.talk.agentsRunning > 0 ? Colours.hazard : Colours.surface2
    }
    Txt {
        id: title

        x: lamp.x + lamp.width + Tokens.s(9)
        y: work.pad + (Tokens.s(28) - height) / 2
        width: foldKey.x - x - Tokens.s(6)
        elide: Text.ElideRight
        text: "UNDER WAY"
        color: Colours.text
        font.pixelSize: Tokens.font.small
        font.letterSpacing: Tokens.font.trackingWide
    }
    Key {
        id: foldKey

        objectName: "workFold"
        x: parent.width - width - work.pad
        y: work.pad + Tokens.s(1)
        width: Tokens.s(30)
        height: Tokens.s(26)
        cut: Tokens.s(4)
        strong: true
        icon: "right_panel_close"
        iconSize: 16
        onClicked: work.pane.foldWork()

        SetTip {
            want: foldKey.hovered && !foldKey.pressed
            text: "Fold this column away (the UNDER WAY key over the conversation brings it back)"
        }
    }

    ListView {
        id: view

        objectName: "workView"
        x: work.pad
        y: work.pad + Tokens.s(34)
        width: parent.width - work.pad * 2
        height: Math.max(0, parent.height - y - work.pad)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        model: work.rows.length

        delegate: WorkRow {
            required property int index

            pane: work.pane
            width: view.width
            row: work.rows[index] ?? ({})
            pointed: work.pointed && (row.agents === true || row.text === "WORKFLOWS")
        }

        Coast {
            target: view
        }
    }
    Column {
        visible: work.rows.length === 0
        x: work.pad
        width: parent.width - x * 2
        y: parent.height * 0.36
        spacing: Tokens.s(8)

        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "account_tree"
            size: 28
            color: Colours.surface2
        }
        Txt {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: "NOTHING UNDER WAY"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: "agents, workflows and the files " + Assistant.engineCalled(work.pane.talk.engine, true) + " changes show here"
            color: Colours.surface2
            font.pixelSize: Tokens.font.tiny
        }
    }
}
