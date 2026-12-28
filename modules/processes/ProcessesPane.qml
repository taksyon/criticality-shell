// modules/processes/ProcessesPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// EVERY PROCESS (services/Processes): the fuel channels' list in full.
//   - The LIST on the left: every process, sorted by CPU, memory, name or
//     PID, filtered by what is typed in SEARCH (a name or a PID). TREE puts
//     each under its parent, indented; a search then keeps the parents of
//     what it finds, so each can be seen where it sits. While the pointer
//     is on the list the order holds still, so a row can't move out from
//     under it.
//   - The picked one on the right: its command line, its CPU and memory
//     since it was picked, and the signals to send it. Only the user's own
//     processes take a signal (the lamp by each says whose it is); KILL
//     has to be held.
Item {
    id: root

    // Escape with nothing of the pane's own left to back out of. No
    // window acts on it: Escape does not shut a window.
    signal dismissed

    focus: true
    Keys.onEscapePressed: root.dismissed()

    Component.onCompleted: {
        Processes.listeners++;
        if (onScreen && !counted) {
            counted = true;
            Processes.viewers++;
        }
    }
    Component.onDestruction: {
        Processes.listeners--;
        if (counted)
            Processes.viewers--;
    }

    // read only while the window is on screen: hidden or minimised, the
    // list holds what it had and catches up the moment it shows again
    readonly property bool onScreen: visible && (Window.window?.visible ?? false)
    property bool counted: false
    onOnScreenChanged: {
        if (onScreen === counted)
            return;
        counted = onScreen;
        Processes.viewers += onScreen ? 1 : -1;
    }

    // "cpu", "mem", "name" or "pid"
    property string sortBy: "cpu"
    property bool tree: false
    property string query: ""
    property string sig: "TERM"

    // pids in the order they were when the pointer came onto the list
    property var frozen: null

    // what comes back with the window after a restart (AppWindow.shows):
    // the process picked is picked again once the list has been read
    property int wanted: -1
    function leaves(): var {
        return {
            sort: sortBy,
            tree: tree,
            query: query,
            picked: wanted > 0 ? wanted : Processes.picked
        };
    }
    function takes(c: var): void {
        if (["cpu", "mem", "name", "pid"].includes(c.sort))
            sortBy = c.sort;
        tree = c.tree === true;
        find.text = String(c.query ?? "");
        wanted = Number(c.picked) || -1;
        repick();
    }
    function repick(): void {
        if (wanted <= 0 || Processes.total === 0)
            return;
        if (Processes.byPid[wanted])
            Processes.pick(wanted);
        wanted = -1;
    }
    Connections {
        target: root.wanted > 0 ? Processes : null

        function onByPidChanged(): void {
            Qt.callLater(root.repick);
        }
    }

    function compare(a: var, b: var): int {
        switch (sortBy) {
        case "mem":
            return b.mem - a.mem || a.pid - b.pid;
        case "name":
            return a.name.localeCompare(b.name) || a.pid - b.pid;
        case "pid":
            return a.pid - b.pid;
        default:
            return b.cpu - a.cpu || b.mem - a.mem;
        }
    }

    function matches(p: var, q: string): bool {
        return p.name.toLowerCase().indexOf(q) >= 0 || String(p.pid) === q;
    }

    // {p, depth} in the order shown
    readonly property var ordered: {
        const all = Processes.list;
        const q = query.trim().toLowerCase();
        if (!tree) {
            const l = (q ? all.filter(p => matches(p, q)) : all.slice()).sort(compare);
            return l.map(p => ({
                        p: p,
                        depth: 0
                    }));
        }
        const by = Processes.byPid;
        // with a search: what it finds and every parent above it
        let keep = null;
        if (q) {
            keep = {};
            for (const p of all) {
                if (!matches(p, q))
                    continue;
                for (let c = p; c && !keep[c.pid]; c = by[c.ppid])
                    keep[c.pid] = true;
            }
        }
        const kids = {};
        const roots = [];
        for (const p of all) {
            if (keep && !keep[p.pid])
                continue;
            if (by[p.ppid] && (!keep || keep[p.ppid]))
                (kids[p.ppid] = kids[p.ppid] ?? []).push(p);
            else
                roots.push(p);
        }
        const out = [];
        const walk = (list, depth) => {
            list.sort(compare);
            for (const p of list) {
                out.push({
                    p: p,
                    depth: depth
                });
                if (kids[p.pid])
                    walk(kids[p.pid], depth + 1);
            }
        };
        walk(roots, 0);
        return out;
    }
    readonly property var rows: {
        if (!frozen)
            return ordered;
        const by = {};
        for (const r of ordered)
            by[r.p.pid] = r;
        return frozen.map(f => by[f.p.pid] ?? Object.assign({}, f, {
                gone: true
            }));
    }

    // rows the list holds: grown and shrunk at the end only, so a refresh
    // doesn't rebuild the list or lose its place
    ListModel {
        id: slots
    }
    onRowsChanged: {
        while (slots.count < rows.length)
            slots.append({});
        if (slots.count > rows.length)
            slots.remove(rows.length, slots.count - rows.length);
    }

    readonly property var picked: Processes.pickedProc
    readonly property bool canSignal: Processes.canSignal(picked)

    readonly property real pidWidth: Math.ceil(digits.advanceWidth)
    TextMetrics {
        id: digits

        text: "0000000"
        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.small
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.base
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: Tokens.s(16)
        spacing: Tokens.s(16)

        // ---- the list -------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Tokens.s(8)

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.s(6)

                Txt {
                    text: "SEARCH"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                SetField {
                    id: find

                    Layout.fillWidth: true
                    scratch: true
                    hint: "name or PID"
                    onTextChanged: {
                        root.frozen = null;
                        root.query = text;
                    }
                }
                Key {
                    implicitWidth: Tokens.s(64)
                    implicitHeight: Tokens.s(26)
                    text: "TREE"
                    fontSize: Tokens.font.tiny
                    latch: true
                    lit: root.tree
                    lamp: Colours.ion
                    onClicked: {
                        root.frozen = null;
                        root.tree = !root.tree;
                    }
                }
                Txt {
                    Layout.leftMargin: Tokens.s(6)
                    text: "SORT"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Repeater {
                    model: [
                        {
                            key: "cpu",
                            text: "POWER"
                        },
                        {
                            key: "mem",
                            text: "MASS"
                        },
                        {
                            key: "name",
                            text: "NAME"
                        },
                        {
                            key: "pid",
                            text: "PID"
                        }
                    ]

                    Key {
                        required property var modelData

                        implicitWidth: Tokens.s(60)
                        implicitHeight: Tokens.s(26)
                        text: modelData.text
                        fontSize: Tokens.font.tiny
                        latch: true
                        lit: root.sortBy === modelData.key
                        lamp: Colours.coolant
                        onClicked: {
                            root.frozen = null;
                            root.sortBy = modelData.key;
                        }
                    }
                }
            }

            // column heads
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.s(8)
                Layout.rightMargin: Tokens.s(8)
                spacing: Tokens.s(8)

                Item {
                    implicitWidth: Tokens.s(8)
                }
                Txt {
                    Layout.preferredWidth: root.pidWidth
                    text: "PID"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    Layout.fillWidth: true
                    text: "PROCESS"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    Layout.preferredWidth: Tokens.s(20)
                    text: "ST"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    Layout.preferredWidth: Tokens.s(56)
                    horizontalAlignment: Text.AlignRight
                    text: "CPU"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    Layout.preferredWidth: Tokens.s(56)
                    horizontalAlignment: Text.AlignRight
                    text: "RSS"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: Colours.display
                border.color: Colours.displayEdge
                border.width: 1

                ListView {
                    id: view

                    Coast {
                        target: view
                    }

                    anchors.fill: parent
                    anchors.margins: 1
                    clip: true
                    model: slots
                    boundsBehavior: Flickable.StopAtBounds
                    reuseItems: true

                    HoverHandler {
                        onHoveredChanged: root.frozen = hovered ? root.ordered.slice() : null
                    }

                    delegate: Rectangle {
                        id: row

                        required property int index
                        readonly property var entry: root.rows[index] ?? null
                        readonly property var p: entry?.p ?? null
                        readonly property bool gone: !!entry?.gone
                        readonly property bool chosen: !!p && p.pid === Processes.picked

                        width: view.width
                        height: Tokens.s(24)
                        color: chosen ? Colours.alpha(Colours.coolant, 0.18) : hover.hovered ? Colours.alpha(Colours.displayText, 0.06) : "transparent"

                        HoverHandler {
                            id: hover
                        }
                        TapHandler {
                            onTapped: if (row.p) {
                                Sounds.play("tab");
                                Processes.pick(row.p.pid);
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Tokens.s(8)
                            anchors.rightMargin: Tokens.s(8)
                            spacing: Tokens.s(8)
                            opacity: row.gone ? 0.4 : 1

                            // whose it is: lit for the user's own
                            Rectangle {
                                implicitWidth: Tokens.s(8)
                                implicitHeight: Tokens.s(8)
                                radius: width / 2
                                color: row.p?.own ? Colours.lit(Colours.coolant) : "transparent"
                                border.color: row.p?.own ? Colours.coolant : Colours.displayEdge
                                border.width: 1
                            }
                            Txt {
                                Layout.preferredWidth: root.pidWidth
                                text: row.p?.pid ?? ""
                                color: Colours.displayLabel
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                            }
                            Txt {
                                Layout.fillWidth: true
                                leftPadding: (row.entry?.depth ?? 0) * Tokens.s(14)
                                text: ((row.entry?.depth ?? 0) > 0 ? "└ " : "") + (row.p?.name ?? "")
                                color: row.p?.own ? Colours.displayText : Colours.displayLabel
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                                elide: Text.ElideRight
                            }
                            Txt {
                                Layout.preferredWidth: Tokens.s(20)
                                text: row.p?.state ?? ""
                                color: row.p?.state === "T" ? Colours.displayHazard : row.p?.state === "Z" ? Colours.displayAccent : Colours.displayLabel
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                            }
                            Txt {
                                Layout.preferredWidth: Tokens.s(56)
                                horizontalAlignment: Text.AlignRight
                                text: row.gone ? "—" : (row.p?.cpu ?? 0).toFixed(1) + "%"
                                color: (row.p?.cpu ?? 0) >= 50 ? Colours.displayHazard : Colours.displayText
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                                font.weight: Font.Bold
                            }
                            Txt {
                                Layout.preferredWidth: Tokens.s(56)
                                horizontalAlignment: Text.AlignRight
                                text: row.p ? Processes.bytes(row.p.mem) : ""
                                color: Colours.displayText
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                            }
                        }
                    }
                }
            }

            Txt {
                text: `${root.ordered.length} OF ${Processes.total} PROCESSES · LIT: YOURS`
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }

        // ---- the picked one -------------------------------------------
        ColumnLayout {
            Layout.preferredWidth: Tokens.s(340)
            Layout.fillHeight: true
            spacing: Tokens.s(10)

            Txt {
                Layout.fillWidth: true
                text: root.picked ? root.picked.name : "NO PROCESS PICKED"
                label: !root.picked
                color: root.picked ? Colours.text : Colours.engraving
                font.pixelSize: root.picked ? Tokens.font.large : Tokens.font.small
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            Txt {
                Layout.fillWidth: true
                visible: !!root.picked
                text: root.picked ? `PID ${root.picked.pid} · PARENT ${root.picked.ppid} · UID ${root.picked.uid} · ${root.picked.state}` : ""
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                Layout.fillWidth: true
                visible: !!root.picked && Processes.pickedCommand !== ""
                text: Processes.pickedCommand
                color: Colours.subtext0
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.tiny
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 4
                elide: Text.ElideRight
            }

            Txt {
                text: "POWER" + (root.picked ? " · " + Processes.pickedCpu.toFixed(1) + "%" : "")
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            StripChart {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(70)
                capacity: Processes.historyLength
                lo: 0
                hi: Math.max(100, ...Processes.cpuHistory)
                samples: Processes.cpuHistory
                filled: true
                color: Colours.lit(Colours.coolant)
                penColor: Colours.lit(Colours.sky)
                gridColor: Colours.displayGrid
                gridRows: 2
                // (ten seconds each)
                gridColumns: 6
                backgroundColor: Colours.display
                borderColor: Colours.displayEdge
                lineWidth: 1
            }
            Txt {
                text: "MASS" + (root.picked ? " · " + Processes.bytes(Processes.pickedMem) : "")
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            StripChart {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.s(70)
                capacity: Processes.historyLength
                lo: 0
                hi: Math.max(1024 * 1024, ...Processes.memHistory) * 1.25
                samples: Processes.memHistory
                filled: true
                color: Colours.lit(Colours.ion)
                penColor: Colours.lit(Colours.mauve)
                gridColor: Colours.displayGrid
                gridRows: 2
                // (ten seconds each)
                gridColumns: 6
                backgroundColor: Colours.display
                borderColor: Colours.displayEdge
                lineWidth: 1
            }

            Item {
                Layout.fillHeight: true
            }

            Txt {
                text: "SIGNAL"
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                Layout.fillWidth: true
                visible: !!root.picked && !root.canSignal
                text: root.picked?.pid === Processes.shellPid ? "THE SHELL ITSELF · NOT SIGNALLED FROM HERE" : "NOT YOURS · ONLY YOUR OWN PROCESSES TAKE A SIGNAL"
                label: true
                color: Colours.hazard
                font.pixelSize: Tokens.font.tiny
                wrapMode: Text.WordWrap
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: Tokens.s(6)
                rowSpacing: Tokens.s(6)
                enabled: root.canSignal

                Repeater {
                    model: Processes.signalNames

                    Key {
                        required property string modelData

                        Layout.fillWidth: true
                        implicitHeight: Tokens.s(28)
                        text: modelData
                        fontSize: Tokens.font.tiny
                        latch: true
                        lit: root.sig === modelData
                        lamp: modelData === "KILL" ? Colours.accent : Colours.hazard
                        onClicked: root.sig = modelData
                    }
                }
            }
            // KILL can't be caught: it has to be held
            Key {
                Layout.fillWidth: true
                implicitHeight: Tokens.s(40)
                visible: root.sig !== "KILL"
                enabled: root.canSignal
                icon: "bolt"
                text: "SEND SIG" + root.sig
                onClicked: Processes.send(root.picked.pid, root.sig)
            }
            HoldButton {
                Layout.fillWidth: true
                implicitHeight: Tokens.s(40)
                visible: root.sig === "KILL"
                enabled: root.canSignal
                opacity: enabled ? 1 : 0.4
                label: "SCRAM"
                detail: "SIGKILL · HOLD"
                icon: "vertical_align_bottom"
                accent: Colours.accent
                onActivated: Processes.send(root.picked.pid, "KILL")
            }
        }
    }
}
