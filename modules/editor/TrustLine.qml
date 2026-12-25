// modules/editor/TrustLine.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components

// The slim line over the text while the file's folder is not trusted
// (services/EditorTrust): its language server, or its formatter, would run
// the folder's own code, so neither is started until TRUST FOLDER is held.
// NOT NOW puts the line away for that folder until the editor is opened
// again; the file opens, edits, highlights and saves as ever, without a
// server and without formatting. "/" and the home folder are never
// trusted whole: the line says so and offers no TRUST key.
Item {
    id: line

    // the CodeBuffer with the keys
    property var buffer: null

    readonly property var doc: buffer ? buffer.doc : null
    readonly property var info: doc && doc.status === "ready" && doc.languageId !== "" ? (Procedures.servers.revision, Procedures.servers.trustFor(doc.languageId, doc.path)) : null
    readonly property bool formatHeld: !!info && info.formatter !== "" && Config.editor.formatOnSave
    readonly property bool held: !!info && !info.trusted && (info.server !== "" || formatHeld)
    readonly property bool shown: held && !EditorTrust.dismissed[info.root]
    // what the server would do with the folder, in a few words
    readonly property string why: {
        if (!info)
            return "";
        const s = info.server;
        const what = {
            "rust-analyzer": "would run this folder's own build code (build.rs, proc macros) and the toolchain its files name",
            "gopls": "would follow this folder's go.mod toolchain and settings",
            "lua-language-server": "would load the plugins this folder's .luarc.json names",
            "deno": "would read this folder's settings and run what they name",
            "clangd": "would read this folder's compile database and settings",
            "pylsp": "would load this folder's settings and plugins"
        }[s] ?? "would run in this folder and read what its files say";
        const server = s !== "" ? s + " " + what + "." : "";
        const fmt = formatHeld ? (s !== "" ? " " : "") + "Format on save leaves its files as they are: " + info.formatter + " would run here too." : "";
        return server + fmt;
    }

    implicitHeight: shown ? row.implicitHeight + Tokens.t(16) : 0
    visible: shown
    clip: true

    Rectangle {
        anchors.fill: parent
        anchors.bottomMargin: Tokens.t(4)
        color: Colours.alpha(Colours.hazard, 0.08)
        border.color: Colours.alpha(Colours.hazard, 0.6)
        border.width: 1
    }

    Row {
        id: row

        x: Tokens.t(12)
        y: Tokens.t(6)
        width: parent.width - Tokens.t(24)
        spacing: Tokens.t(12)

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            text: "gpp_maybe"
            size: Tokens.ti(24)
            color: Colours.hazard
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: row.width - x - keys.width - row.spacing
            spacing: Tokens.t(2)

            Txt {
                objectName: "editorTrustTitle"
                text: line.info && line.info.server !== "" ? "LANGUAGE SERVER HELD" : "FORMATTING HELD"
                label: true
                color: Colours.hazard
                font.pixelSize: Tokens.font.small
            }
            Txt {
                width: parent.width
                text: line.why
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            Txt {
                width: parent.width
                text: !line.info ? "" : line.info.offer ? Procedures.tilde(line.info.root) + ". Nothing has run. Trust it only if you know where it came from." : Procedures.tilde(line.info.root) + " is never trusted whole: a lone file here opens without a server or a formatter."
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                font.family: Tokens.font.fixed
                font.pixelSize: Tokens.font.small
                color: Colours.bright
            }
        }
        Row {
            id: keys

            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(10)

            Key {
                objectName: "editorTrustNotNow"
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.t(120)
                height: Tokens.t(38)
                icon: "close"
                text: "NOT NOW"
                onClicked: {
                    EditorTrust.notNow(line.info.root);
                    Procedures.pane?.focusEditor();
                }
            }
            HoldButton {
                objectName: "editorTrustKey"
                visible: !!line.info && line.info.offer
                width: visible ? Tokens.t(260) : 0
                height: Tokens.t(42)
                label: "TRUST FOLDER"
                detail: "HOLD: LET IT RUN HERE"
                icon: "verified_user"
                accent: Colours.hazard
                onActivated: EditorTrust.trust(line.info.root)
            }
        }
    }
}
