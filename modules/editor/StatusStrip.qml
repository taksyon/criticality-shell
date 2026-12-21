// modules/editor/StatusStrip.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The strip under the text: on the left the fault on the cursor's line (or
// what is wrong with the file: read only, changed on disk, gone); on the
// right where the cursor is, the language, the indentation, the line
// endings and encoding, the language server's lamp, and the faults
// counted. A click on a failed server's lamp starts it again; on the
// counts, the fault list.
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

    Txt {
        id: probe

        visible: false
        text: "Ag"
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

    Row {
        id: left

        x: Tokens.t(8)
        height: parent.height
        spacing: Tokens.t(10)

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
        anchors.leftMargin: strip.flags.length > 0 ? Tokens.t(12) : 0
        anchors.right: right.left
        anchors.rightMargin: Tokens.t(16)
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        elide: Text.ElideRight
        font.pixelSize: Tokens.font.tiny
        text: strip.fault !== "" ? strip.fault : strip.buffer ? Procedures.tilde(strip.buffer.path) : ""
        color: strip.fault.startsWith("✕") ? Colours.accent : strip.fault.startsWith("⚠") ? Colours.hazard : strip.fault !== "" ? Colours.blue : Colours.label
    }

    Row {
        id: right

        anchors.right: parent.right
        anchors.rightMargin: Tokens.t(8)
        height: parent.height
        spacing: Tokens.t(8)
        visible: !!strip.doc

        Readout {
            text: strip.buffer ? "LN " + (strip.buffer.line + 1) + ", COL " + (strip.buffer.column + 1) : ""
            color: Colours.text
        }
        Dot {}
        Readout {
            text: strip.doc && strip.doc.language !== "" ? strip.doc.language : "PLAIN TEXT"
        }
        Dot {}
        Readout {
            text: !strip.doc ? "" : strip.doc.indentUnit === "\t" ? "TABS " + strip.doc.tabWidth : "SPACES " + strip.doc.indentUnit.length
        }
        Dot {}
        Readout {
            text: strip.doc ? strip.doc.lineEnding : ""
        }
        Dot {}
        Readout {
            text: strip.doc ? strip.doc.encoding + (strip.doc.bom ? " BOM" : "") : ""
        }

        // the language server
        Dot {
            visible: server.visible
        }
        Item {
            id: server

            readonly property string state: strip.server?.state ?? "none"
            readonly property color lamp: state === "ready" ? Colours.coolant : state === "starting" || state === "stopping" ? Colours.hazard : state === "failed" ? Colours.accent : Colours.overlay0

            visible: Config.editor.lsp ? state !== "none" : !!strip.doc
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
                            return name + (strip.progress !== "" ? " · " + strip.progress : " READY");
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
                enabled: server.state === "failed" || server.state === "stopped"
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: Procedures.servers.restart(strip.doc.languageId)
            }
        }

        // the faults, counted
        Dot {
            visible: faults.visible
        }
        Item {
            id: faults

            visible: !!strip.buffer && strip.buffer.assist.connected
            width: faultRow.width
            height: parent.height

            Row {
                id: faultRow

                height: parent.height
                spacing: Tokens.t(8)

                Readout {
                    text: "✕ " + (strip.buffer?.assist.errors ?? 0)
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
                onClicked: strip.faultsClicked()
            }
        }
    }
}
