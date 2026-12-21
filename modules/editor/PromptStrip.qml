// modules/editor/PromptStrip.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The editor's questions, along its foot (Fuel handling's prompt strip):
//   rename, newfile, mkdir, saveas   a name or a path to type
//   delete                           for good, held
//   close                            unsaved: SAVE, DISCARD (held), CANCEL
//   disk                             changed on disk under unsaved edits:
//                                    RELOAD or KEEP MINE
//   recovered                        edits from before a restart: KEEP or
//                                    DISCARD
// It says what was answered with answered(what, choice, text), or
// cancelled() for Escape and CANCEL.
Item {
    id: prompt

    // what is asked ("" for nothing)
    property string what: ""
    // the paths it is about, and the file (CodeBuffer, or an engine's tab:
    // TermBuffer, whose askName says which of its files)
    property var paths: []
    property var buffer: null

    signal answered(string what, string choice, string text)
    signal cancelled

    readonly property bool typing: ["rename", "newfile", "mkdir", "saveas"].includes(what)
    readonly property string fileName: buffer ? (buffer.askName || buffer.name || "untitled") : ""

    // Where the keys leave the question (or, asking a name, the field)
    // too little room beside them (a narrow bench), the question has a
    // line of its own above them.
    readonly property bool stacked: width > 0 && (typing ? Tokens.t(150) + Tokens.t(160) + keys.width + Tokens.t(48) > width : width - keys.width - Tokens.t(36) < Math.min(question.implicitWidth, Tokens.t(260)))
    readonly property real line: Math.max(Tokens.t(44), field.implicitHeight + Tokens.t(14), hold.implicitHeight + Tokens.t(4))

    implicitHeight: what === "" ? 0 : stacked ? Tokens.t(10) + question.height + Tokens.t(4) + line : line
    visible: what !== ""
    clip: true

    // the field filled (a rename's name picked up to its ending), and the
    // keys put there
    function ready(): void {
        if (typing) {
            const p = paths[0] ?? "";
            field.text = what === "rename" ? p.slice(p.lastIndexOf("/") + 1) : what === "saveas" ? Procedures.tilde(p) : "";
            field.forceActiveFocus();
            if (what === "rename") {
                const dot = field.text.lastIndexOf(".");
                field.select(0, dot > 0 ? dot : field.text.length);
            } else
                field.selectAll();
        } else if (what === "delete" || what === "close")
            cancelKey.forceActiveFocus();
        else
            firstKey.forceActiveFocus();
    }
    function done(): void {
        const t = field.text.trim();
        if (t === "")
            cancelled();
        else
            answered(what, "", t);
    }

    Keys.onEscapePressed: cancelled()

    Rectangle {
        anchors.fill: parent
        color: Colours.surface0
    }
    Rectangle {
        width: parent.width
        height: Tokens.t(2)
        color: prompt.what === "delete" || prompt.what === "close" ? Colours.accent : prompt.what === "disk" || prompt.what === "recovered" ? Colours.hazard : Colours.coolant
    }

    Txt {
        id: question

        x: Tokens.t(12)
        y: prompt.stacked ? Tokens.t(10) : (prompt.height - height) / 2
        width: prompt.stacked ? parent.width - Tokens.t(24) : prompt.typing ? Math.max(Tokens.t(150), implicitWidth) : Math.min(implicitWidth, parent.width - keys.width - Tokens.t(36))
        elide: Text.ElideMiddle
        label: true
        color: prompt.what === "delete" || prompt.what === "close" ? Colours.accent : prompt.what === "disk" || prompt.what === "recovered" ? Colours.hazard : Colours.coolant
        text: {
            switch (prompt.what) {
            case "rename":
                return "Rename to";
            case "newfile":
                return "New file";
            case "mkdir":
                return "New folder";
            case "saveas":
                return "Save as";
            case "delete":
                return "Delete for good: " + (prompt.paths.length === 1 ? prompt.paths[0].slice(prompt.paths[0].lastIndexOf("/") + 1) : prompt.paths.length + " items, not to the trash");
            case "close":
                return prompt.fileName + " has unsaved changes";
            case "disk":
                return prompt.fileName + " changed on disk";
            case "recovered":
                return prompt.fileName + ": edits recovered from before a restart";
            default:
                return "";
            }
        }
    }
    SetField {
        id: field

        visible: prompt.typing
        x: prompt.stacked ? Tokens.t(12) : question.x + question.width + Tokens.t(12)
        width: Math.max(0, keys.x - Tokens.t(12) - x)
        y: keys.y + (keys.height - height) / 2
        scratch: true
        hint: prompt.what === "newfile" ? "A name, in " + Procedures.tilde(prompt.paths[0] ?? "") : prompt.what === "mkdir" ? "A name for it" : ""
        Keys.onReturnPressed: prompt.done()
        Keys.onEnterPressed: prompt.done()
        Keys.onEscapePressed: prompt.cancelled()
    }

    Row {
        id: keys

        x: parent.width - width - Tokens.t(12)
        // (under the question when stacked, centred in the line left)
        y: prompt.stacked ? prompt.height - prompt.line + (prompt.line - height) / 2 : (prompt.height - height) / 2
        spacing: Tokens.t(10)

        SetButton {
            id: firstKey

            visible: prompt.typing || ["close", "disk", "recovered"].includes(prompt.what)
            anchors.verticalCenter: parent.verticalCenter
            glyph: prompt.typing ? "check" : prompt.what === "close" ? "save" : prompt.what === "disk" ? "refresh" : "restore"
            text: prompt.typing ? "DONE" : prompt.what === "close" ? "SAVE" : prompt.what === "disk" ? "RELOAD" : "KEEP"
            onClicked: {
                if (prompt.typing)
                    prompt.done();
                else
                    prompt.answered(prompt.what, prompt.what === "close" ? "save" : prompt.what === "disk" ? "reload" : "keep", "");
            }
            Keys.onReturnPressed: clicked()
            Keys.onEscapePressed: prompt.cancelled()
        }
        SetButton {
            visible: prompt.what === "disk"
            anchors.verticalCenter: parent.verticalCenter
            glyph: "edit_note"
            text: "KEEP MINE"
            tone: Colours.hazard
            onClicked: prompt.answered("disk", "keep", "")
        }
        SetButton {
            visible: prompt.what === "recovered"
            anchors.verticalCenter: parent.verticalCenter
            glyph: "undo"
            text: "DISCARD"
            tone: Colours.hazard
            onClicked: prompt.answered("recovered", "discard", "")
        }
        SetButton {
            id: cancelKey

            visible: prompt.typing || prompt.what === "delete" || prompt.what === "close"
            anchors.verticalCenter: parent.verticalCenter
            text: "CANCEL"
            onClicked: prompt.cancelled()
            Keys.onReturnPressed: clicked()
            Keys.onEscapePressed: prompt.cancelled()
        }
        HoldButton {
            id: hold

            visible: prompt.what === "delete" || prompt.what === "close"
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Tokens.t(40)
            implicitWidth: Tokens.t(240)
            accent: Colours.accent
            label: prompt.what === "close" ? "DISCARD" : "DELETE"
            detail: prompt.what === "close" ? "THE EDITS · HOLD" : "FOR GOOD · HOLD"
            icon: prompt.what === "close" ? "undo" : "delete_forever"
            onActivated: prompt.answered(prompt.what, prompt.what === "close" ? "discard" : "delete", "")
        }
    }
}
