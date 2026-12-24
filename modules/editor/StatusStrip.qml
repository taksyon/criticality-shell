// modules/editor/StatusStrip.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The strip under the text: on the left the fault on the cursor's line (or
// what is wrong with the file: read only, changed on disk, gone; or with
// its language server: why it failed, or what it can't do here); on the
// right where the cursor is, the language, the indentation, the line
// endings and encoding, the language server's lamp, and the faults
// counted. A click on the server's lamp starts a failed or stopped one
// again, and for any other says what it is doing and where (a toast); a
// right click starts a running one afresh. On the counts, the fault list.
// With editor.vim the mode leads on the left (NORMAL, INSERT, VISUAL,
// V-LINE, REPLACE), with the keys of a command being typed and a q
// recording, and Vim's messages take the left's text.
Item {
    id: strip

    // the CodeBuffer shown, or null
    property var buffer: null
    signal faultsClicked

    readonly property var doc: buffer ? buffer.doc : null
    // the language server, as the pool sees it for this file
    readonly property var server: doc && doc.languageId !== "" ? (Procedures.servers.clients, Procedures.servers.revision, Procedures.servers.statusFor(doc.languageId, doc.path)) : null
    readonly property string progress: {
        if (!server)
            return "";
        const c = Procedures.servers.clients.find(x => x.languageId === doc?.languageId && x.root === server.root);
        return c?.progress ?? "";
    }
    // the fault on the cursor's line, first of them
    readonly property string fault: {
        if (!buffer)
            return "";
        const line = buffer.line;
        const d = buffer.assist.diagnostics.find(x => line >= x.line && line <= x.endLine);
        return d ? (d.severity === 1 ? "✕ " : d.severity === 2 ? "⚠ " : "• ") + d.message.split("\n")[0] : "";
    }
    // the server's own trouble, when the cursor's line has none: why it
    // failed, or the errors left out as the fallout of a missing header
    // (CodeAssist.hidden) and what would bring the header back
    readonly property string hiddenLine: {
        const n = buffer?.assist.hidden ?? 0;
        if (n === 0)
            return "";
        const first = buffer.assist.hiddenWhy + ": " + n + (n === 1 ? " more error follows" : " more errors follow") + " from it and " + (n === 1 ? "is" : "are") + " not shown.";
        return first + (strip.server?.note ? " " + strip.server.note : "");
    }
    readonly property string trouble: {
        const s = strip.server;
        if (!s || !Config.editor.lsp)
            return "";
        const name = s.serverName || (s.command ?? "").split(" ")[0];
        if (s.state === "failed")
            return "✕ " + name + ": " + s.error;
        if (hiddenLine !== "")
            return "⚠ " + hiddenLine;
        return "";
    }
    // the lamp's click on a server that runs (or isn't there): what it is,
    // where, and what it lacks
    function describe(): void {
        const s = strip.server;
        if (!s)
            return;
        const name = s.serverName || (s.command ?? "").split(" ")[0] || "server";
        const lines = [];
        if (s.state === "missing")
            lines.push(s.error + ". Install it, or name another server for " + doc.languageId + " in editor.servers.");
        else
            lines.push((s.state === "idle" ? "Not started yet" : s.state.charAt(0).toUpperCase() + s.state.slice(1)) + " in " + Procedures.tilde(s.root) + (s.detail ? " (" + s.detail + ")" : "") + ".");
        if (hiddenLine !== "")
            lines.push(hiddenLine);
        else if (s.note)
            lines.push(s.note + ".");
        if (s.state === "ready" || s.state === "starting")
            lines.push("Right-click the lamp to start it afresh.");
        Toasts.show(name, lines.join("\n"), "dns", s.note || s.state === "missing" ? "warn" : "info", 9000, Procedures.toastFrom);
    }
    readonly property var flags: {
        if (!doc)
            return [];
        const out = [];
        if (doc.missing)
            out.push(["GONE FROM DISK", Colours.accent]);
        if (doc.changedOnDisk)
            out.push(["CHANGED ON DISK", Colours.hazard]);
        if (doc.recovered)
            out.push(["RECOVERED", Colours.hazard]);
        if (doc.readOnly)
            out.push(["READ ONLY", Colours.hazard]);
        if (doc.status === "empty" && buffer.path !== "")
            out.push(["NEW FILE", Colours.coolant]);
        if (doc.status === "ready" && !doc.highlighting && doc.language !== "" && Config.editor.highlight)
            out.push(["NO COLOURS: LARGE", Colours.label]);
        return out;
    }

    implicitHeight: Math.max(Tokens.t(24), probe.implicitHeight + Tokens.t(8))
    clip: true

    // Where it is narrow (the bench on a small screen), the readouts on
    // the right go, least needed first: the encoding, the line endings, the
    // indentation, the language, the server's lamp. How many go: the
    // fewest that leave the rest room, and the left a little.
    readonly property int shed: {
        // the server's trouble is a sentence: it gets up to 45% of the strip
        const said = trouble !== "" ? Math.min(width * 0.45, troubleProbe.implicitWidth) : Tokens.t(60);
        const room = width - Tokens.t(16) - (left.width > 0 ? left.width + Tokens.t(12) : 0) - Tokens.t(16) - said;
        const parts = right.children.filter(c => c.rank !== undefined && c.want);
        for (let n = 0; n < 5; n++) {
            const on = parts.filter(c => c.rank > n);
            const w = on.reduce((a, c) => a + c.width, 0) + right.spacing * Math.max(0, on.length - 1);
            if (w <= room)
                return n;
        }
        return 5;
    }

    Txt {
        id: probe

        visible: false
        text: "Ag"
        font.pixelSize: Tokens.font.tiny
    }
    Txt {
        id: troubleProbe

        visible: false
        text: strip.trouble
        font.pixelSize: Tokens.font.tiny
    }
    Rectangle {
        anchors.fill: parent
        color: Colours.surface0
    }

    component Readout: Txt {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        label: true
        font.pixelSize: Tokens.font.tiny
        font.letterSpacing: 1.2
        color: Colours.label
    }
    component Dot: Txt {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        text: "·"
        color: Colours.edgeStrong
        font.pixelSize: Tokens.font.tiny
    }

    // the vim keys' mode and what is being typed
    readonly property var vim: buffer?.vim ? buffer.vimState : null

    Row {
        id: left

        x: Tokens.t(8)
        height: parent.height
        spacing: Tokens.t(10)

        Readout {
            objectName: "vimMode"
            visible: !!strip.vim
            text: strip.vim ? strip.vim.mode : ""
            font.weight: Font.Bold
            color: !strip.vim ? Colours.label : strip.vim.mode === "INSERT" ? Colours.uranium : strip.vim.mode === "REPLACE" ? Colours.accent : strip.vim.mode.startsWith("V") ? Colours.peach : Colours.coolant
        }
        Txt {
            objectName: "vimPending"
            anchors.verticalCenter: parent.verticalCenter
            visible: !!strip.vim && (strip.vim.pending !== "" || strip.vim.recording !== "")
            text: !strip.vim ? "" : [strip.vim.pending, strip.vim.recording].filter(x => x !== "").join("  ")
            color: Colours.hazard
            font.pixelSize: Tokens.font.tiny
        }
        Repeater {
            model: strip.flags

            Readout {
                required property var modelData

                text: modelData[0]
                color: modelData[1]
                font.weight: Font.Bold
            }
        }
    }
    Txt {
        anchors.left: left.right
        anchors.leftMargin: left.width > 0 ? Tokens.t(12) : 0
        anchors.right: right.left
        anchors.rightMargin: Tokens.t(16)
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        elide: Text.ElideRight
        font.pixelSize: Tokens.font.tiny
        objectName: "say"
        readonly property string said: strip.vim?.message ?? ""
        readonly property string say: said !== "" ? said : strip.fault !== "" ? strip.fault : strip.trouble

        text: say !== "" ? say : strip.buffer ? Procedures.tilde(strip.buffer.path) : ""
        color: said !== "" ? (strip.vim.bad ? Colours.accent : Colours.text) : say.startsWith("✕") ? Colours.accent : say.startsWith("⚠") ? Colours.hazard : say !== "" ? Colours.blue : Colours.label
    }

    Row {
        id: right

        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(8)
        height: parent.height
        spacing: Tokens.t(8)
        visible: !!strip.doc

        Readout {
            readonly property int rank: 100
            readonly property bool want: true

            text: strip.buffer ? "LN " + (strip.buffer.line + 1) + ", COL " + (strip.buffer.column + 1) : ""
            color: Colours.text
        }
        Dot {
            readonly property int rank: 4
            readonly property bool want: true

            visible: rank > strip.shed
        }
        Readout {
            readonly property int rank: 4
            readonly property bool want: true

            visible: rank > strip.shed
            text: strip.doc && strip.doc.language !== "" ? strip.doc.language : "PLAIN TEXT"
        }
        Dot {
            readonly property int rank: 3
            readonly property bool want: true

            visible: rank > strip.shed
        }
        Readout {
            readonly property int rank: 3
            readonly property bool want: true

            visible: rank > strip.shed
            text: !strip.doc ? "" : strip.doc.indentUnit === "\t" ? "TABS " + strip.doc.tabWidth : "SPACES " + strip.doc.indentUnit.length
        }
        Dot {
            readonly property int rank: 2
            readonly property bool want: true

            visible: rank > strip.shed
        }
        Readout {
            readonly property int rank: 2
            readonly property bool want: true

            visible: rank > strip.shed
            text: strip.doc ? strip.doc.lineEnding : ""
        }
        Dot {
            readonly property int rank: 1
            readonly property bool want: true

            visible: rank > strip.shed
        }
        Readout {
            readonly property int rank: 1
            readonly property bool want: true

            visible: rank > strip.shed
            text: strip.doc ? strip.doc.encoding + (strip.doc.bom ? " BOM" : "") : ""
        }

        // the language server
        Dot {
            readonly property int rank: 5
            readonly property bool want: server.want

            visible: want && rank > strip.shed
        }
        Item {
            id: server

            readonly property string state: strip.server?.state ?? "none"
            // it runs, but errors are being left out for want of headers
            readonly property bool limited: state === "ready" && strip.hiddenLine !== ""
            readonly property color lamp: limited ? Colours.hazard : state === "ready" ? Colours.coolant : state === "starting" || state === "stopping" ? Colours.hazard : state === "failed" ? Colours.accent : Colours.overlay0
            readonly property int rank: 5
            readonly property bool want: Config.editor.lsp ? state !== "none" : !!strip.doc

            visible: want && rank > strip.shed
            width: serverRow.width
            height: parent.height

            Row {
                id: serverRow

                height: parent.height
                spacing: Tokens.t(5)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Tokens.t(7)
                    height: width
                    radius: width / 2
                    color: server.lamp
                    opacity: server.state === "missing" || server.state === "off" ? 0.5 : 1
                }
                Readout {
                    color: server.state === "failed" ? Colours.accent : server.state === "ready" ? Colours.text : Colours.label
                    text: {
                        const s = strip.server;
                        if (!Config.editor.lsp)
                            return "LSP OFF";
                        if (!s)
                            return "";
                        const name = (s.serverName || (s.command ?? "").split(" ")[0] || "server").toUpperCase();
                        switch (s.state) {
                        case "ready":
                            return name + (strip.progress !== "" ? " · " + strip.progress : server.limited ? " LIMITED" : " READY");
                        case "starting":
                            return name + " STARTING";
                        case "failed":
                            return name + " FAILED · CLICK TO RETRY";
                        case "missing":
                            return name + " NOT INSTALLED";
                        case "off":
                            return "LSP OFF";
                        default:
                            return name + " " + s.state.toUpperCase();
                        }
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                enabled: Config.editor.lsp && !!strip.server
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: mouse => {
                    Sounds.play("tick");
                    const down = server.state === "failed" || server.state === "stopped";
                    if (down || (mouse.button === Qt.RightButton && server.state !== "missing" && server.state !== "off"))
                        Procedures.servers.restart(strip.doc.languageId);
                    else
                        strip.describe();
                }
            }
        }

        // the faults, counted
        Dot {
            readonly property int rank: 100
            readonly property bool want: faults.want

            visible: want
        }
        Item {
            id: faults

            readonly property int rank: 100
            readonly property bool want: !!strip.buffer && strip.buffer.assist.connected

            visible: want
            width: faultRow.width
            height: parent.height

            Row {
                id: faultRow

                height: parent.height
                spacing: Tokens.t(8)

                Readout {
                    text: "✕ " + (strip.buffer?.assist.errors ?? 0) + ((strip.buffer?.assist.hidden ?? 0) > 0 ? " +" + strip.buffer.assist.hidden : "")
                    color: (strip.buffer?.assist.errors ?? 0) > 0 ? Colours.accent : Colours.label
                }
                Readout {
                    text: "⚠ " + (strip.buffer?.assist.warnings ?? 0)
                    color: (strip.buffer?.assist.warnings ?? 0) > 0 ? Colours.hazard : Colours.label
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("tick");
                    strip.faultsClicked();
                }
            }
        }
    }
}
