// modules/editor/TrustLine.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components

// The slim line over the text while the file's folder is not trusted
// (services/EditorTrust), or is but files its tools would read lie in an
// untrusted folder above it: its language server, or its formatter, would
// run that code, so neither is started until TRUST FOLDER is held.
// NOT NOW puts the line away for that folder until the editor is opened
// again; the file opens, edits, highlights and saves as ever, without a
// server and without formatting. "/", home, the folders home is in and a
// folder anyone may write to are never trusted: the line says so and
// offers no TRUST key.
Item {
    id: line

    // the CodeBuffer with the keys
    property var buffer: null

    readonly property var doc: buffer ? buffer.doc : null
    readonly property var info: doc && doc.status === "ready" && doc.languageId !== "" ? (Procedures.servers.revision, Procedures.servers.trustFor(doc.languageId, doc.path)) : null
    readonly property bool formatHeld: !!info && info.formatter !== "" && Config.editor.formatOnSave
    readonly property bool held: !!info && !info.trusted && (info.server !== "" || formatHeld)
    readonly property bool shown: held && !EditorTrust.dismissed[info.root]
    // files in untrusted folders above a trusted root
    readonly property var above: info ? info.above : []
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
        if (above.length > 0)
            return "The folder is trusted, but " + (s !== "" ? s : info.formatter) + " would read these files in folders above it too: " + above.map(p => Procedures.tilde(p)).join(", ") + ". Remove them, or trust the folder they are in.";
        const server = s !== "" ? s + " " + what + "." : "";
        const fmt = formatHeld ? (s !== "" ? " " : "") + "Format on save leaves its files as they are: " + info.formatter + " would run here too." : "";
        return server + fmt;
    }

    // the folder, and what trusting it means or why it can't be
    readonly property string place: {
        if (!info)
            return "";
        const at = Procedures.tilde(info.target);
        if (!info.offer)
            return at + ({
                    "root": " is the whole disk",
                    "home": " is your home folder",
                    "above-home": " holds your home folder",
                    "shared": " is a folder anyone can write to"
                }[info.whyNot] ?? " can't be trusted") + ": it is never trusted. " + (above.length > 0 ? "The file there must go." : "A lone file here opens without a server or a formatter.");
        const lone = info.lone && above.length === 0 ? " It has no project file of its own: trusting it covers everything in it now and put into it later." : " Trusting it covers every folder in it, now and later.";
        return at + "." + lone + " Nothing has run. Trust it only if you know where it came from; a folder put in its place later asks again.";
    }

    implicitHeight: shown ? row.implicitHeight + Tokens.t(16) : 0
    visible: shown
    clip: true

    // while it shows, a file taken away above (or a folder put back) lets
    // the server start without a reopen: the pool is asked again when what
    // it would say has changed
    Timer {
        interval: 2000
        repeat: true
        running: line.shown && (line.Window.window?.visible ?? false)
        onTriggered: {
            const d = line.doc;
            if (d && JSON.stringify(Procedures.servers.trustFor(d.languageId, d.path)) !== JSON.stringify(line.info))
                Procedures.servers.recheck();
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.bottomMargin: Tokens.t(4)
        color: Colours.alpha(Colours.hazard, 0.08)
        border.color: Colours.alpha(Colours.hazard, 0.6)
        border.width: 1
    }

    Item {
        id: row

        readonly property real spacing: Tokens.t(12)
        // the room the words have with the keys beside them: too little on
        // a narrow bench, where the keys go under them
        readonly property real beside: width - words.x - keys.width - spacing
        readonly property bool stacked: beside < Tokens.t(320)

        x: Tokens.t(12)
        y: Tokens.t(6)
        width: parent.width - Tokens.t(24)
        implicitHeight: stacked ? words.height + Tokens.t(8) + keys.height : Math.max(words.height, keys.height)
        height: implicitHeight

        Icon {
            id: mark

            y: Math.round((words.height - height) / 2) + words.y
            text: "gpp_maybe"
            size: Tokens.ti(24)
            color: Colours.hazard
        }
        Column {
            id: words

            x: mark.width + row.spacing
            y: row.stacked ? 0 : Math.round((row.height - height) / 2)
            width: row.stacked ? row.width - x : row.beside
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
                text: line.place
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.family: Tokens.font.fixed
                font.pixelSize: Tokens.font.small
                color: Colours.bright
            }
        }
        Row {
            id: keys

            x: row.width - width
            y: row.stacked ? words.height + Tokens.t(8) : Math.round((row.height - height) / 2)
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
                // (only the folder the line names: one put in its place, or
                // a link, while the key was held is not it)
                onActivated: {
                    const t = line.info.target;
                    if (FolderTrust.realPath(t) === t)
                        EditorTrust.trust(t);
                }
            }
        }
    }
}
