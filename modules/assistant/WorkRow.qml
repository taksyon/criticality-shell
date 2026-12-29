// modules/assistant/WorkRow.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// A line of the assistant desk's right column (WorkColumn), by its `kind`:
// a heading, a workflow at work (its name, its stage, a rod of how far it
// has got, its tokens and time left), an agent (what for, how it goes, and
// a key to the call that set it going) or a file that was changed.
Item {
    id: line

    required property PaneState pane
    // {kind, its, text, more}
    property var row: ({})
    // lit a moment: what the AGENTS key was pressed for
    property bool pointed: false

    readonly property string kind: row.kind ?? ""
    readonly property var its: row.its ?? ({})
    readonly property bool flow: kind === "flow"
    readonly property bool agent: kind === "agent"
    readonly property bool file: kind === "file"
    readonly property bool lit: flow || (agent && !!its.lit)
    readonly property string link: file ? line.pane.fileUrl(its.path) : ""

    objectName: kind === "head" ? "workHead" : "workRow"
    height: kind === "head" ? Tokens.s(30) : kind === "" ? 0 : body.height + Tokens.s(12)

    DeskHead {
        visible: line.kind === "head"
        width: parent.width
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.s(2)
        text: line.row.text ?? ""
        more: line.row.more ?? ""
    }
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: Tokens.s(6)
        color: Colours.alpha(Colours.peach, 0.28)
        opacity: line.pointed ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            enabled: line.visible

            Anim {}
        }
    }
    Rectangle {
        visible: line.lit || (line.file && area.containsMouse)
        anchors.fill: parent
        anchors.bottomMargin: 1
        color: line.lit ? Colours.alpha(Colours.hazard, 0.07) : Colours.alpha(Colours.peach, 0.07)
    }
    Rectangle {
        visible: line.lit
        width: Tokens.s(2)
        height: parent.height - 1
        color: Colours.hazard
    }
    MouseArea {
        id: area

        anchors.fill: parent
        enabled: line.file
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: line.file ? Qt.PointingHandCursor : Qt.ArrowCursor
        // (asked of now, so that it is known by the press whether the file
        // is there)
        onEntered: PathLinks.target(line.link)
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                line.pane.linkAsked(line.link, area, Qt.point(mouse.x, mouse.y));
                return;
            }
            Sounds.play(PathLinks.target(line.link).path ? "tick" : "lockout");
            Files.follow(line.link);
        }
    }
    SetTip {
        want: line.file && area.containsMouse
        text: line.file ? Assistant.tilde(line.its.path) : ""
    }

    Column {
        id: body

        visible: line.kind !== "head"
        x: Tokens.s(8)
        y: Tokens.s(6)
        width: parent.width - x - Tokens.s(6)
        spacing: Tokens.s(3)

        Item {
            width: parent.width
            height: Math.max(name.implicitHeight, Tokens.s(15))

            Icon {
                id: glyph

                anchors.verticalCenter: parent.verticalCenter
                text: line.flow ? "account_tree" : line.file ? (line.its.wrote ? "note_add" : "edit_document") : line.its.icon ?? "smart_toy"
                size: 13
                color: line.lit ? Colours.hazard : Colours.label
            }
            Txt {
                id: name

                objectName: "workName"
                x: glyph.width + Tokens.s(6)
                width: Math.max(0, (state.visible ? state.x : parent.width) - x - Tokens.s(6))
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                maximumLineCount: 1
                text: line.flow ? line.pane.workflowName(line.its) : line.file ? String(line.its.path ?? "").split("/").pop() : line.its.label ?? ""
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            Txt {
                id: state

                visible: text !== ""
                anchors.right: eye.visible ? eye.left : parent.right
                anchors.rightMargin: eye.visible ? Tokens.s(9) : 0
                anchors.verticalCenter: parent.verticalCenter
                text: line.file ? (line.its.n > 1 ? "×" + line.its.n : "") : line.agent ? (line.its.since > 0 ? line.pane.clock(line.pane.now - line.its.since) : line.its.detail ?? "") : ""
                label: true
                color: line.lit ? Colours.hazard : /^FAILED/.test(text) ? Colours.accent : Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
            Icon {
                id: eye

                objectName: "workEye"
                readonly property string ref: line.flow || line.agent ? String(line.its.ref ?? "") : ""

                visible: ref !== ""
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "visibility"
                size: 14
                color: eyeArea.containsMouse ? Colours.bright : Colours.label

                MouseArea {
                    id: eyeArea

                    anchors.fill: parent
                    anchors.margins: -Tokens.s(6)
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Sounds.play("tick");
                        line.pane.openAgent(eye.ref);
                    }
                }
                SetTip {
                    want: eyeArea.containsMouse
                    text: "Where it was set going, in the conversation"
                }
            }
        }
        RodBar {
            objectName: "workRod"
            visible: line.flow && line.its.share >= 0
            width: parent.width
            height: Tokens.s(5)
            cells: 24
            value: Math.max(0, line.its.share ?? 0)
            colour: Colours.hazard
            animate: false
        }
        Txt {
            objectName: "workNote"
            visible: text !== ""
            width: parent.width
            wrapMode: line.agent ? Text.Wrap : Text.NoWrap
            maximumLineCount: line.agent ? 2 : 1
            elide: line.file ? Text.ElideLeft : Text.ElideRight
            text: line.flow ? line.pane.workflowStage(line.its) : line.file ? Assistant.tilde(String(line.its.path ?? "").replace(/\/[^\/]*$/, "") || "/") : line.its.note ?? ""
            color: Colours.label
            font.family: line.pane.summaryFace
            font.pixelSize: line.pane.summaryPx
        }
        Item {
            visible: line.flow
            width: parent.width
            height: tokens.implicitHeight

            Txt {
                id: tokens

                text: line.flow ? line.pane.workflowTokens(line.its) : ""
                label: true
                color: Colours.label
                font.pixelSize: Tokens.font.tiny
            }
            Txt {
                anchors.right: parent.right
                text: line.flow ? line.pane.workflowWords(line.its, line.pane.now) : ""
                label: true
                color: Colours.engraving
                font.pixelSize: Tokens.font.tiny
            }
        }
    }
}
