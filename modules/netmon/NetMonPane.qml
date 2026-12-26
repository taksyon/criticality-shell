// modules/netmon/NetMonPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// THE EFFLUENT MONITOR (services/NetMon): the machine's network traffic,
// and the marks on what looks suspicious.
//   - The TABLE on the left, three ways: CONNECTIONS (each socket that
//     talks to somewhere), PORTS (each one listening) and PROGRAMS (the
//     two, totalled by process; picking one shows its connections).
//     SEARCH finds a program, an address, a host name, a port or a PID;
//     MARKED keeps only what is marked, LOCAL shows loopback traffic too.
//     Two more from the perimeter (services/Perimeter): DETECTOR, the
//     packet detector's alerts (Suricata), and REFUSED, what the firewall
//     turned away; their feeds' lamps are on the right.
//     While the pointer is on the table its order holds still.
//   - On the right: the busiest interface's traffic in and out, the rest
//     beside it, and what is picked: where it goes, every mark on it with
//     why, and what can be done (trust, copy, look the address up, the
//     program's signals).
Item {
    id: root

    // Escape with nothing of the pane's own left to back out of. No
    // window acts on it: Escape does not shut a window.
    signal dismissed

    focus: true
    Keys.onEscapePressed: root.dismissed()

    Component.onCompleted: {
        NetMon.listeners++;
        NetMon.pane = root;
    }
    Component.onDestruction: {
        NetMon.listeners--;
        if (NetMon.pane === root)
            NetMon.pane = null;
    }

    // "conns", "ports", "programs", "ids" or "refused"
    property string tab: "conns"
    readonly property bool perimeterTab: tab === "ids" || tab === "refused"
    // the alert or refused connection picked
    property string eventId: ""
    readonly property var event: !perimeterTab || !eventId ? null : (tab === "ids" ? Perimeter.alerts : Perimeter.refused).find(e => e.id === eventId) ?? null
    // "marks", "rate" or "name"
    property string sortBy: "marks"
    property string query: ""
    property bool markedOnly: false
    property bool local: false
    // a program picked in PROGRAMS: its pid ("?" for those not yours)
    property string program: ""
    property string programName: ""
    // the interface charted ("" the busiest)
    property string iface: ""

    property var frozen: null

    // what comes back with the window after a restart (AppWindow.shows)
    function leaves(): var {
        return {
            tab: tab,
            sort: sortBy,
            query: query,
            marked: markedOnly,
            local: local,
            program: program,
            programName: programName,
            iface: iface,
            event: eventId,
            picked: NetMon.picked || NetMon.wanted
        };
    }
    function takes(c: var): void {
        if (["conns", "ports", "programs", "ids", "refused"].includes(c.tab))
            tab = c.tab;
        if (["marks", "rate", "name"].includes(c.sort))
            sortBy = c.sort;
        find.text = String(c.query ?? "");
        markedOnly = c.marked === true;
        local = c.local === true;
        program = String(c.program ?? "");
        programName = String(c.programName ?? "");
        iface = String(c.iface ?? "");
        eventId = String(c.event ?? "");
        // (once it is read again, if it is still there)
        NetMon.wanted = String(c.picked ?? "");
        NetMon.pickWanted();
    }

    function worst(o: var): int {
        // an alert: by its severity; a refused one: its source bursting
        if (o.sig !== undefined)
            return o.sev <= 1 ? 2 : o.sev <= Config.netmon.ids.minSeverity ? 1 : 0;
        if (o.dport !== undefined && o.rip === undefined)
            return Perimeter.bursts.some(b => b.src === o.src) ? 1 : 0;
        // a program: its counts
        if (o.red !== undefined)
            return o.red > 0 ? 2 : o.amber > 0 ? 1 : 0;
        let w = 0;
        for (const m of o.marks ?? [])
            if (!m.trustedBy)
                w = Math.max(w, m.sev === "red" ? 2 : 1);
        return w;
    }

    function hostOf(c: var): string {
        return NetMon.names[c.rip] ?? "";
    }

    function matches(o: var, q: string): bool {
        if (!q)
            return true;
        const hay = [o.name, o.pid, o.rip, o.rport, o.lport, o.lip, hostOf(o)].join(" ").toLowerCase();
        return hay.indexOf(q) >= 0;
    }

    function compare(a: var, b: var): int {
        switch (sortBy) {
        case "rate":
            return (b.rate ?? 0) - (a.rate ?? 0) || a.name.localeCompare(b.name);
        case "name":
            return (a.name || "~").localeCompare(b.name || "~") || (a.pid ?? 0) - (b.pid ?? 0);
        default:
            return worst(b) - worst(a) || (b.red ?? 0) - (a.red ?? 0) || (b.amber ?? 0) - (a.amber ?? 0) || (b.rate ?? 0) - (a.rate ?? 0) || (a.name || "~").localeCompare(b.name || "~");
        }
    }

    readonly property var ordered: {
        const q = query.trim().toLowerCase();
        let l;
        if (tab === "ids")
            return Perimeter.alerts.filter(a => !q || [a.sig, a.cat, a.src, a.dst, a.sport, a.dport, a.proto, "sev" + a.sev].join(" ").toLowerCase().indexOf(q) >= 0);
        if (tab === "refused")
            return Perimeter.refused.filter(r => !q || [r.src, r.dst, r.dport, r.proto, r.iface].join(" ").toLowerCase().indexOf(q) >= 0);
        if (tab === "programs") {
            l = NetMon.programs.filter(p => matches(p, q) && (!markedOnly || p.red + p.amber > 0));
        } else {
            const src = tab === "ports" ? NetMon.ports : NetMon.conns;
            l = src.filter(c => {
                if (program && String(c.pid || "?") !== program)
                    return false;
                if (!local && (tab === "ports" ? c.lip === "127.0.0.1" || c.lip === "::1" || c.lip.startsWith("127.") : c.scope === "loop"))
                    return false;
                if (markedOnly && worst(c) === 0)
                    return false;
                return matches(c, q);
            });
        }
        return l.sort(compare);
    }
    readonly property var rows: {
        if (!frozen)
            return ordered;
        const key = o => o.id ?? o.key;
        const by = {};
        for (const o of ordered)
            by[key(o)] = o;
        return frozen.map(f => by[key(f)] ?? Object.assign({}, f, {
                gone: true
            }));
    }

    ListModel {
        id: slots
    }
    onRowsChanged: {
        while (slots.count < rows.length)
            slots.append({});
        if (slots.count > rows.length)
            slots.remove(rows.length, slots.count - rows.length);
    }

    // The socket picked, as the last reading had it. One that has closed
    // since is in no list any more: it is kept on show as it last was
    // (`pickedGone`, and the plate says CLOSED), so that it can still be
    // looked up, copied and trusted, until another is picked. Back in a
    // list (a connection made again), it is the live one once more.
    readonly property var pickedLive: NetMon.conns.find(c => c.id === NetMon.picked) ?? NetMon.ports.find(c => c.id === NetMon.picked) ?? null
    property var pickedKept: null
    readonly property var picked: pickedLive ?? (pickedKept?.id === NetMon.picked ? pickedKept : null)
    readonly property bool pickedGone: !pickedLive && !!picked

    onPickedLiveChanged: if (pickedLive)
        pickedKept = pickedLive

    // the table's widths go with the text: the font scale grows them
    function textWidth(s: string): real {
        return Math.ceil(fm.advanceWidth(s)) + Tokens.t(4);
    }
    FontMetrics {
        id: fm

        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.small
    }
    readonly property real wPid: textWidth("0000000")
    readonly property real wProto: textWidth("PROTO") + Tokens.t(12)
    readonly property real wState: textWidth("CLOSE-WAIT")
    readonly property real wRate: textWidth("999.9M/s")
    readonly property real wPort: textWidth("65535")
    readonly property real wCount: textWidth("HOSTS") + Tokens.t(12)
    readonly property real wTime: textWidth("00:00:00")
    readonly property real wSev: textWidth("SEV") + Tokens.t(12)

    // the table's columns: a width (over 1, in pixels) or a share of what
    // is left (1 or under)
    readonly property var columns: tab === "ids" ? [
        {
            h: "TIME",
            w: wTime
        },
        {
            h: "SEV",
            w: wSev
        },
        {
            h: "SIGNATURE",
            w: 0.6
        },
        {
            h: "REMOTE",
            w: 0.4
        }
    ] : tab === "refused" ? [
        {
            h: "TIME",
            w: wTime
        },
        {
            h: "SOURCE",
            w: 0.6
        },
        {
            h: "PORT",
            w: wPort
        },
        {
            h: "PROTO",
            w: wProto
        },
        {
            h: "IN",
            w: 0.4
        }
    ] : tab === "programs" ? [
        {
            h: "PROCESS",
            w: 1
        },
        {
            h: "PID",
            w: wPid
        },
        {
            h: "CONN",
            w: wCount,
            r: true
        },
        {
            h: "HOSTS",
            w: wCount,
            r: true
        },
        {
            h: "OPEN",
            w: wCount,
            r: true
        },
        {
            h: "RATE",
            w: wRate,
            r: true
        }
    ] : tab === "ports" ? [
        {
            h: "PORT",
            w: wPort
        },
        {
            h: "PROTO",
            w: wProto
        },
        {
            h: "ADDRESS",
            w: 0.5
        },
        {
            h: "PROCESS",
            w: 0.5
        },
        {
            h: "PID",
            w: wPid
        }
    ] : [
        {
            h: "PROCESS",
            w: 0.35
        },
        {
            h: "PROTO",
            w: wProto
        },
        {
            h: "REMOTE",
            w: 0.65
        },
        {
            h: "STATE",
            w: wState
        },
        {
            h: "RATE",
            w: wRate,
            r: true
        }
    ]

    function cells(o: var): var {
        if (!o)
            return [];
        if (tab === "ids")
            return [Perimeter.clock(o.at), o.sev, o.sig + (o.count > 1 ? ` ×${o.count}` : ""), Perimeter.addr(o.rip, o.rport)];
        if (tab === "refused")
            return [Perimeter.clock(o.at), o.src, o.dport, o.proto.toUpperCase(), o.iface];
        if (tab === "programs")
            return [o.name || "not yours", o.pid || "—", o.conns, o.hosts, o.listening, NetMon.rate(o.rate)];
        if (tab === "ports")
            return [o.lport, o.proto.toUpperCase(), o.wide ? (o.lip === "0.0.0.0" ? "every network · IPv4" : o.lip === "::" ? "every network · IPv6" : "every network") : o.lip, o.name || "not yours", o.pid || "—"];
        const host = hostOf(o);
        return [o.name || "not yours", o.proto.toUpperCase(), (host || o.rip) + ":" + o.rport, o.state, NetMon.rate(o.rate)];
    }

    function markColour(w: int): color {
        return w === 2 ? Colours.displayAccent : w === 1 ? Colours.displayHazard : "transparent";
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.base
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: Tokens.s(16)
        spacing: Tokens.s(16)

        // ---- the table ------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Tokens.s(8)

            // (a Flow: at the smallest window and a large text size the
            // keys go onto a second line)
            Flow {
                Layout.fillWidth: true
                spacing: Tokens.s(6)

                Repeater {
                    model: [
                        {
                            key: "conns",
                            text: "CONNECTIONS"
                        },
                        {
                            key: "ports",
                            text: "PORTS"
                        },
                        {
                            key: "programs",
                            text: "PROGRAMS"
                        },
                        {
                            key: "ids",
                            text: "DETECTOR"
                        },
                        {
                            key: "refused",
                            text: "REFUSED"
                        }
                    ]

                    Key {
                        required property var modelData

                        implicitHeight: Tokens.t(28)
                        text: modelData.text
                        fontSize: Tokens.font.tiny
                        latch: true
                        lit: root.tab === modelData.key
                        lamp: Colours.coolant
                        onClicked: {
                            Sounds.play("tab");
                            root.frozen = null;
                            root.tab = modelData.key;
                            if (modelData.key === "programs")
                                root.program = "";
                        }
                    }
                }
                Row {
                    visible: !root.perimeterTab
                    spacing: Tokens.s(6)

                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: Tokens.s(10)
                        text: "SORT"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                    }
                    Repeater {
                        model: [
                            {
                                key: "marks",
                                text: "MARKS"
                            },
                            {
                                key: "rate",
                                text: "RATE"
                            },
                            {
                                key: "name",
                                text: "NAME"
                            }
                        ]

                        Key {
                            required property var modelData

                            implicitHeight: Tokens.t(28)
                            text: modelData.text
                            fontSize: Tokens.font.tiny
                            latch: true
                            lit: root.sortBy === modelData.key
                            lamp: Colours.hazard
                            onClicked: {
                                root.frozen = null;
                                root.sortBy = modelData.key;
                            }
                        }
                    }
                }
            }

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
                    hint: root.tab === "ids" ? "signature, category, address or port" : root.tab === "refused" ? "address, port or interface" : "program, address, host, port or PID"
                    onTextChanged: {
                        root.frozen = null;
                        root.query = text;
                    }
                }
                Key {
                    visible: !root.perimeterTab
                    implicitHeight: Tokens.t(26)
                    text: "MARKED"
                    fontSize: Tokens.font.tiny
                    latch: true
                    lit: root.markedOnly
                    lamp: Colours.accent
                    onClicked: {
                        root.frozen = null;
                        root.markedOnly = !root.markedOnly;
                    }
                }
                Key {
                    visible: !root.perimeterTab
                    implicitHeight: Tokens.t(26)
                    text: "LOCAL"
                    fontSize: Tokens.font.tiny
                    latch: true
                    lit: root.local
                    lamp: Colours.ion
                    onClicked: {
                        root.frozen = null;
                        root.local = !root.local;
                    }
                }
            }

            // the program picked from PROGRAMS, put away by its key
            Key {
                visible: root.program !== "" && root.tab !== "programs" && !root.perimeterTab
                implicitHeight: Tokens.t(24)
                icon: "close"
                iconSize: 14
                text: "PROGRAM · " + root.programName.toUpperCase()
                fontSize: Tokens.font.tiny
                onClicked: {
                    root.frozen = null;
                    root.program = "";
                }
            }

            // column heads
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.s(8)
                Layout.rightMargin: Tokens.s(8)
                spacing: Tokens.s(8)

                Item {
                    implicitWidth: Tokens.t(8)
                }
                Repeater {
                    model: root.columns

                    Txt {
                        required property var modelData

                        Layout.preferredWidth: modelData.w > 1 ? modelData.w : 0
                        Layout.minimumWidth: modelData.w > 1 ? modelData.w : 0
                        Layout.fillWidth: modelData.w <= 1
                        Layout.horizontalStretchFactor: modelData.w <= 1 ? Math.round(modelData.w * 100) : -1
                        horizontalAlignment: modelData.r ? Text.AlignRight : Text.AlignLeft
                        text: modelData.h
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                        elide: Text.ElideRight
                    }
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
                        readonly property var o: root.rows[index] ?? null
                        readonly property bool gone: !!o?.gone
                        readonly property int worst: o ? root.worst(o) : 0
                        readonly property bool chosen: !!o && root.tab !== "programs" && o.id === (root.perimeterTab ? root.eventId : NetMon.picked)
                        readonly property var texts: root.cells(o)

                        width: view.width
                        height: Tokens.t(24)
                        color: chosen ? Colours.alpha(Colours.coolant, 0.18) : hover.hovered ? Colours.alpha(Colours.displayText, 0.06) : "transparent"

                        HoverHandler {
                            id: hover
                        }
                        TapHandler {
                            onTapped: {
                                if (!row.o)
                                    return;
                                Sounds.play("tab");
                                if (root.perimeterTab) {
                                    root.eventId = row.o.id;
                                    // the socket it is about, if there is one open
                                    const rip = row.o.rip ?? row.o.src;
                                    const c = NetMon.conns.find(x => x.rip === rip);
                                    if (c)
                                        NetMon.picked = c.id;
                                } else if (root.tab === "programs") {
                                    root.frozen = null;
                                    root.program = row.o.key;
                                    root.programName = row.o.name || "not yours";
                                    root.tab = "conns";
                                } else {
                                    NetMon.picked = row.o.id;
                                }
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Tokens.s(8)
                            anchors.rightMargin: Tokens.s(8)
                            spacing: Tokens.s(8)
                            opacity: row.gone ? 0.4 : 1

                            // the worst mark: red, amber, or none
                            Rectangle {
                                implicitWidth: Tokens.t(8)
                                implicitHeight: Tokens.t(8)
                                radius: width / 2
                                color: root.markColour(row.worst)
                                border.color: row.worst > 0 ? root.markColour(row.worst) : Colours.displayEdge
                                border.width: 1
                            }
                            Repeater {
                                model: root.columns

                                Txt {
                                    required property var modelData
                                    required property int index

                                    Layout.preferredWidth: modelData.w > 1 ? modelData.w : 0
                                    Layout.minimumWidth: modelData.w > 1 ? modelData.w : 0
                                    Layout.fillWidth: modelData.w <= 1
                                    Layout.horizontalStretchFactor: modelData.w <= 1 ? Math.round(modelData.w * 100) : -1
                                    horizontalAlignment: modelData.r ? Text.AlignRight : Text.AlignLeft
                                    text: row.texts[index] ?? ""
                                    // the program, lit when it is the user's
                                    color: root.perimeterTab ? (index === 0 ? Colours.displayLabel : Colours.displayText) : index === 0 && root.tab !== "ports" ? (row.o?.pid ? Colours.displayText : Colours.displayLabel) : modelData.h === "RATE" ? Colours.displayCoolant : Colours.displayText
                                    font.family: Tokens.font.mono
                                    font.pixelSize: Tokens.font.small
                                    font.weight: modelData.h === "RATE" ? Font.Bold : Font.Normal
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }

                Txt {
                    anchors.centerIn: parent
                    visible: root.rows.length === 0
                    text: root.tab === "ids" ? (Perimeter.idsState === "off" ? "DETECTOR OFF · netmon.ids.enabled" : Perimeter.idsState === "offline" ? "DETECTOR OFFLINE" : "NO ALERTS") : root.tab === "refused" ? (Perimeter.fwState === "off" ? "FIREWALL LOG OFF · netmon.firewall.enabled" : Perimeter.fwState === "offline" ? "FIREWALL LOG OFFLINE" : "NOTHING REFUSED") : NetMon.readAt <= 0 ? "READING…" : root.markedOnly ? "NOTHING MARKED" : "NOTHING HERE"
                    label: true
                    color: Colours.displayLabel
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.s(12)

                Txt {
                    Layout.fillWidth: true
                    text: root.tab === "ids" ? `${root.ordered.length} SHOWN · ${Perimeter.idsOpen.length} RINGING` : root.tab === "refused" ? `${root.ordered.length} SHOWN · ${Perimeter.bursts.length} BURSTING` : `${root.ordered.length} SHOWN · ${NetMon.conns.length} CONNECTIONS · ${NetMon.ports.length} LISTENING`
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    elide: Text.ElideRight
                }
                // a table the kernel wouldn't give: the list is short of it
                Txt {
                    objectName: "readError"
                    visible: NetMon.readError !== "" && !root.perimeterTab
                    Layout.maximumWidth: Tokens.s(320)
                    text: "UNREAD · " + NetMon.readError
                    label: true
                    color: Colours.hazard
                    font.pixelSize: Tokens.font.tiny
                    elide: Text.ElideRight
                }
                Txt {
                    text: `${NetMon.redCount} RED`
                    label: true
                    color: NetMon.redCount > 0 ? Colours.accent : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    text: `${NetMon.amberCount} AMBER`
                    label: true
                    color: NetMon.amberCount > 0 ? Colours.hazard : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    text: `${NetMon.trustedMarks.length} TRUSTED`
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    text: (NetMon.learning ? "LEARNING · " : "") + (NetMon.watching ? "WATCH ON" : "WATCH OFF")
                    label: true
                    color: NetMon.watching ? Colours.coolant : Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
            }
        }

        // ---- the traffic and the picked one ----------------------------
        Flickable {
            id: sideFlick

            Coast {
                target: sideFlick
            }

            Layout.preferredWidth: Tokens.t(360)
            Layout.fillHeight: true
            contentHeight: side.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: side

                width: parent.width
                spacing: Tokens.s(8)

                readonly property var shownIface: NetMon.ifaces.find(i => i.name === root.iface) ?? NetMon.ifaces[0] ?? null
                readonly property var hist: shownIface ? (NetMon.history[shownIface.name] ?? null) : null

                Txt {
                    text: "STACK FLOW" + (side.shownIface ? " · " + side.shownIface.name : "")
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Txt {
                    text: side.shownIface ? `IN ${NetMon.rate(side.shownIface.rx)}` : "NO INTERFACES"
                    color: Colours.subtext0
                    font.pixelSize: Tokens.font.tiny
                    font.family: Tokens.font.mono
                }
                StripChart {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Tokens.s(54)
                    capacity: NetMon.historyLength
                    lo: 0
                    hi: Math.max(1024, ...(side.hist?.rx ?? [])) * 1.2
                    samples: side.hist?.rx ?? []
                    filled: true
                    color: Colours.lit(Colours.coolant)
                    penColor: Colours.lit(Colours.sky)
                    gridColor: Colours.displayGrid
                    gridRows: 2
                    gridColumns: 9
                    backgroundColor: Colours.display
                    borderColor: Colours.displayEdge
                    lineWidth: 1
                }
                Txt {
                    text: side.shownIface ? `OUT ${NetMon.rate(side.shownIface.tx)}` : ""
                    visible: !!side.shownIface
                    color: Colours.subtext0
                    font.pixelSize: Tokens.font.tiny
                    font.family: Tokens.font.mono
                }
                StripChart {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Tokens.s(54)
                    visible: !!side.shownIface
                    capacity: NetMon.historyLength
                    lo: 0
                    hi: Math.max(1024, ...(side.hist?.tx ?? [])) * 1.2
                    samples: side.hist?.tx ?? []
                    filled: true
                    color: Colours.lit(Colours.hazard)
                    penColor: Colours.lit(Colours.peach)
                    gridColor: Colours.displayGrid
                    gridRows: 2
                    gridColumns: 9
                    backgroundColor: Colours.display
                    borderColor: Colours.displayEdge
                    lineWidth: 1
                }
                // every interface: pick one to chart it
                Flow {
                    Layout.fillWidth: true
                    spacing: Tokens.s(4)

                    Repeater {
                        model: NetMon.ifaces

                        Key {
                            required property var modelData

                            implicitHeight: Tokens.t(22)
                            text: modelData.name
                            asWritten: true
                            fontSize: Tokens.font.tiny
                            latch: true
                            lit: side.shownIface?.name === modelData.name
                            lamp: Colours.coolant
                            onClicked: root.iface = modelData.name
                        }
                    }
                }

                // the perimeter's feeds: a lamp apiece, and why one is out
                Txt {
                    Layout.topMargin: Tokens.s(6)
                    text: "PERIMETER"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Repeater {
                    model: [
                        {
                            name: "DETECTOR",
                            state: Perimeter.idsState,
                            why: Perimeter.idsWhy,
                            count: `${Perimeter.alerts.length} ALERTS`,
                            tab: "ids"
                        },
                        {
                            name: "FIREWALL LOG",
                            state: Perimeter.fwState,
                            why: Perimeter.fwWhy,
                            count: `${Perimeter.refused.length} REFUSED`,
                            tab: "refused"
                        }
                    ]

                    ColumnLayout {
                        id: feed

                        required property var modelData
                        readonly property color tone: modelData.state === "live" ? Colours.coolant : modelData.state === "offline" ? Colours.hazard : Colours.engraving

                        Layout.fillWidth: true
                        spacing: Tokens.s(2)

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.s(6)

                            Rectangle {
                                implicitWidth: Tokens.t(10)
                                implicitHeight: Tokens.t(10)
                                radius: width / 2
                                color: feed.modelData.state === "off" ? "transparent" : Colours.lit(feed.tone)
                                border.color: feed.tone
                                border.width: 1
                            }
                            Txt {
                                Layout.fillWidth: true
                                text: `${feed.modelData.name} · ${feed.modelData.state.toUpperCase()}` + (feed.modelData.state === "off" ? "" : " · " + feed.modelData.count)
                                label: true
                                color: feed.modelData.state === "off" ? Colours.engraving : feed.tone
                                font.pixelSize: Tokens.font.tiny
                                elide: Text.ElideRight

                                TapHandler {
                                    onTapped: {
                                        Sounds.play("tab");
                                        root.frozen = null;
                                        root.tab = feed.modelData.tab;
                                    }
                                }
                            }
                        }
                        Txt {
                            Layout.fillWidth: true
                            Layout.leftMargin: Tokens.t(16)
                            visible: feed.modelData.why !== ""
                            text: feed.modelData.why
                            color: Colours.subtext0
                            font.pixelSize: Tokens.font.tiny
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                Divider {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.s(6)
                }

                // the alert or refused connection picked
                ColumnLayout {
                    id: ev

                    Layout.fillWidth: true
                    visible: root.perimeterTab
                    spacing: Tokens.s(6)

                    readonly property var e: root.event
                    readonly property bool alert: e?.sig !== undefined
                    readonly property var burst: e && !alert ? Perimeter.bursts.find(b => b.src === e.src) ?? null : null
                    readonly property string far: e ? (alert ? e.rip : e.src) : ""

                    Txt {
                        Layout.fillWidth: true
                        text: !ev.e ? (root.tab === "ids" ? "NO ALERT PICKED" : "NOTHING PICKED") : ev.alert ? ev.e.sig : `REFUSED FROM ${ev.e.src}`
                        label: !ev.e || !ev.alert
                        color: ev.e ? (ev.alert && ev.e.sev <= 1 ? Colours.accent : Colours.text) : Colours.engraving
                        font.pixelSize: ev.e ? Tokens.font.body : Tokens.font.small
                        font.weight: Font.Bold
                        wrapMode: Text.WordWrap
                    }
                    Txt {
                        Layout.fillWidth: true
                        visible: !!ev.e
                        text: !ev.e ? "" : ev.alert ? `SEVERITY ${ev.e.sev}` + (ev.e.cat ? ` · ${ev.e.cat.toUpperCase()}` : "") + (ev.e.sid ? ` · SID ${ev.e.sid}` : "") + (ev.e.action ? ` · ${ev.e.action.toUpperCase()}` : "") : `${ev.e.proto.toUpperCase()} · PORT ${ev.e.dport}` + (ev.e.iface ? ` · ON ${ev.e.iface}` : "")
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.tiny
                        wrapMode: Text.WordWrap
                    }
                    Txt {
                        Layout.fillWidth: true
                        visible: !!ev.e
                        text: !ev.e ? "" : `${Perimeter.addr(ev.e.src, ev.e.sport)}\n→ ${Perimeter.addr(ev.e.dst, ev.e.dport)}` + `\n  at ${Perimeter.clock(ev.e.at)}` + (ev.alert && ev.e.count > 1 ? `, ${ev.e.count} times` : "")
                        color: Colours.text
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.WrapAnywhere
                    }
                    Txt {
                        Layout.fillWidth: true
                        visible: !!ev.burst
                        text: ev.burst ? ev.burst.line : ""
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.small
                        wrapMode: Text.WordWrap
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !!ev.e
                        spacing: Tokens.s(6)

                        Key {
                            Layout.fillWidth: true
                            implicitHeight: Tokens.t(28)
                            icon: "content_copy"
                            iconSize: 16
                            text: "COPY"
                            fontSize: Tokens.font.tiny
                            onClicked: NetMon.copy(ev.far)
                        }
                        Key {
                            Layout.fillWidth: true
                            implicitHeight: Tokens.t(28)
                            visible: NetMon.scope(ev.far) === "net"
                            icon: "travel_explore"
                            iconSize: 16
                            text: "LOOKUP"
                            fontSize: Tokens.font.tiny
                            onClicked: NetMon.lookup(ev.far)
                        }
                    }
                    Divider {
                        Layout.fillWidth: true
                        Layout.topMargin: Tokens.s(6)
                        visible: !!root.picked
                    }
                }

                // what is picked
                Txt {
                    objectName: "pickedName"
                    Layout.fillWidth: true
                    visible: !root.perimeterTab || !!root.picked
                    text: root.picked ? (root.picked.name || "NOT YOURS") : "NOTHING PICKED"
                    label: !root.picked || !root.picked.name
                    color: root.picked ? Colours.text : Colours.engraving
                    font.pixelSize: root.picked?.name ? Tokens.font.large : Tokens.font.small
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }
                Txt {
                    Layout.fillWidth: true
                    visible: !!root.picked
                    text: !root.picked ? "" : root.picked.pid ? `PID ${root.picked.pid} · ${root.picked.proto.toUpperCase()}` : root.picked.state === "TIME-WAIT" ? `${root.picked.proto.toUpperCase()} · CLOSED, WAITING OUT STRAY PACKETS` : `${root.picked.proto.toUpperCase()} · ANOTHER USER'S, OR THE KERNEL'S`
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    wrapMode: Text.WordWrap
                }
                // gone from the lists: what is shown is how it last was
                Txt {
                    objectName: "pickedGone"
                    Layout.fillWidth: true
                    visible: root.pickedGone
                    text: "CLOSED · SHOWN AS IT LAST WAS"
                    label: true
                    color: Colours.hazard
                    font.pixelSize: Tokens.font.tiny
                    wrapMode: Text.WordWrap
                }
                Txt {
                    Layout.fillWidth: true
                    visible: !!root.picked?.pid && !!NetMon.exes[root.picked.pid]
                    text: root.picked?.pid ? (NetMon.exes[root.picked.pid] ?? "") : ""
                    color: Colours.subtext0
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.tiny
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
                Txt {
                    Layout.fillWidth: true
                    visible: !!root.picked
                    text: !root.picked ? "" : root.picked.rip !== undefined ? `${root.picked.lip}:${root.picked.lport}\n→ ${root.picked.rip}:${root.picked.rport}` + (root.hostOf(root.picked) ? `\n  ${root.hostOf(root.picked)}` : "") : `LISTENING ON ${root.picked.wide ? "EVERY NETWORK" : root.picked.lip} · PORT ${root.picked.lport}`
                    color: Colours.text
                    font.family: Tokens.font.mono
                    font.pixelSize: Tokens.font.small
                    wrapMode: Text.WrapAnywhere
                }
                Txt {
                    Layout.fillWidth: true
                    visible: root.picked?.rip !== undefined
                    text: root.picked?.rip === undefined ? "" : `${root.picked.scope === "net" ? "INTERNET" : root.picked.scope === "lan" ? "LOCAL NETWORK" : "THIS MACHINE"} · ${root.picked.state} · ${NetMon.rate(root.picked.rate)}`
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    wrapMode: Text.WordWrap
                }

                // every mark on it, with why
                Txt {
                    visible: !!root.picked
                    Layout.topMargin: Tokens.s(4)
                    text: (root.picked?.marks.length ?? 0) > 0 ? "MARKS" : "NO MARKS"
                    label: true
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                }
                Repeater {
                    model: root.picked?.marks ?? []

                    Rectangle {
                        id: markRow

                        required property var modelData
                        readonly property bool quiet: modelData.trustedBy !== ""
                        readonly property color tone: modelData.sev === "red" ? Colours.accent : Colours.hazard

                        Layout.fillWidth: true
                        implicitHeight: markCol.implicitHeight + Tokens.s(12)
                        color: Colours.alpha(quiet ? Colours.engraving : tone, 0.1)
                        border.color: quiet ? Colours.edge : tone
                        border.width: 1

                        ColumnLayout {
                            id: markCol

                            anchors.fill: parent
                            anchors.margins: Tokens.s(6)
                            spacing: Tokens.s(4)

                            Txt {
                                Layout.fillWidth: true
                                text: (markRow.quiet ? "TRUSTED · " : markRow.modelData.sev === "red" ? "RED · " : "AMBER · ") + markRow.modelData.rule
                                label: true
                                color: markRow.quiet ? Colours.engraving : markRow.tone
                                font.pixelSize: Tokens.font.tiny
                            }
                            Txt {
                                Layout.fillWidth: true
                                text: markRow.modelData.reason
                                color: markRow.quiet ? Colours.subtext0 : Colours.text
                                font.pixelSize: Tokens.font.small
                                wrapMode: Text.WordWrap
                            }
                            Key {
                                implicitHeight: Tokens.t(24)
                                text: markRow.quiet ? "UNTRUST" : "TRUST THIS"
                                fontSize: Tokens.font.tiny
                                onClicked: {
                                    Sounds.play("tab");
                                    if (markRow.quiet)
                                        NetMon.untrust(markRow.modelData.trustedBy);
                                    else
                                        NetMon.trust(markRow.modelData.trust);
                                }
                            }
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.s(4)
                    visible: !!root.picked
                    columns: 2
                    columnSpacing: Tokens.s(6)
                    rowSpacing: Tokens.s(6)

                    readonly property bool remote: root.picked?.rip !== undefined && root.picked?.scope !== "loop"
                    readonly property string rkey: root.picked?.rip ? "r:" + root.picked.rip : ""
                    readonly property string akey: root.picked?.name ? "a:" + root.picked.name : ""

                    Key {
                        Layout.fillWidth: true
                        implicitHeight: Tokens.t(28)
                        visible: parent.remote
                        icon: "content_copy"
                        iconSize: 16
                        text: "COPY"
                        fontSize: Tokens.font.tiny
                        onClicked: NetMon.copy(root.picked.rip.indexOf(":") >= 0 ? `[${root.picked.rip}]:${root.picked.rport}` : `${root.picked.rip}:${root.picked.rport}`)
                    }
                    Key {
                        Layout.fillWidth: true
                        implicitHeight: Tokens.t(28)
                        visible: parent.remote && root.picked?.scope === "net"
                        icon: "travel_explore"
                        iconSize: 16
                        text: "LOOKUP"
                        fontSize: Tokens.font.tiny
                        onClicked: NetMon.lookup(root.picked.rip)
                    }
                    Key {
                        Layout.fillWidth: true
                        implicitHeight: Tokens.t(28)
                        visible: parent.remote
                        latch: true
                        lit: !!NetMon.known[parent.rkey]
                        lamp: Colours.coolant
                        text: "TRUST HOST"
                        fontSize: Tokens.font.tiny
                        onClicked: lit ? NetMon.untrust(parent.rkey) : NetMon.trust(parent.rkey)
                    }
                    Key {
                        Layout.fillWidth: true
                        implicitHeight: Tokens.t(28)
                        visible: !!root.picked?.name
                        latch: true
                        lit: !!NetMon.known[parent.akey]
                        lamp: Colours.coolant
                        text: "TRUST PROGRAM"
                        fontSize: Tokens.font.tiny
                        onClicked: lit ? NetMon.untrust(parent.akey) : NetMon.trust(parent.akey)
                    }
                    Key {
                        Layout.fillWidth: true
                        implicitHeight: Tokens.t(28)
                        visible: NetMon.canSignal(root.picked?.pid ?? 0)
                        icon: "memory"
                        iconSize: 16
                        text: "SIGNALS"
                        fontSize: Tokens.font.tiny
                        onClicked: NetMon.signals(root.picked.pid)
                    }
                }
                HoldButton {
                    Layout.fillWidth: true
                    implicitHeight: Tokens.t(40)
                    visible: NetMon.canSignal(root.picked?.pid ?? 0)
                    label: "TERMINATE"
                    detail: "SIGTERM · HOLD"
                    icon: "block"
                    accent: Colours.accent
                    onActivated: NetMon.terminate(root.picked.pid, root.picked.name)
                }
                Txt {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.s(6)
                    text: root.perimeterTab ? "The detector and the firewall report what they saw: an alert is worth a look, not a verdict." : "Marks are rules of thumb, not proof: a red one is worth a look, not a verdict."
                    color: Colours.engraving
                    font.pixelSize: Tokens.font.tiny
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
