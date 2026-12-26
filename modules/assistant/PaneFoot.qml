// modules/assistant/PaneFoot.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// What stands under the assistant's conversation: leave asked, the status
// line, the workflows, what is queued and attached, the keys and the box
// to type in.
Column {
    id: foot

    required property PaneState pane
    // the menus over the pane, whose arrows the box hands on
    required property BankMenu bankMenu
    required property HeadMenu headMenu
    readonly property alias entry: messageBox.entry
    readonly property alias bank: bank

    y: parent.height - height
    width: parent.width
    spacing: foot.pane.low ? Tokens.s(5) : Tokens.s(8)

    // "Are you sure?": agents at work would be cut short (confirming)
    SureBar {
        pane: foot.pane
        tall: bank.tall
    }

    // Claude Code wants to use a tool
    LeaveBar {
        pane: foot.pane
        tall: bank.tall
    }

    Item {
        width: parent.width
        height: Tokens.s(14)

        Pip {
            id: busyLamp

            anchors.verticalCenter: parent.verticalCenter
            blink: foot.pane.talk.busy || foot.pane.talk.lingering || Assistant.dictating !== ""
            color: Assistant.dictating === "rec" ? Colours.accent : Assistant.dictating === "work" ? Colours.hazard : !foot.pane.talk.busy && !foot.pane.talk.lingering ? Colours.surface2 : foot.pane.talk.ask !== null ? Colours.accent : Colours.hazard
        }
        Txt {
            x: busyLamp.width + Tokens.s(8)
            width: Math.max(0, hint.x - x - Tokens.s(8))
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: Assistant.dictating === "rec" ? "LISTENING · THE MIC KEY STOPS" : Assistant.dictating === "work" ? "WRITING IT OUT" : !Assistant.installed ? "NOT INSTALLED" : !Assistant.signedIn ? "NOT SIGNED IN" : foot.pane.talk.busy ? foot.pane.talk.status : foot.pane.talk.lingering ? (foot.pane.talk.ask !== null ? "WAITING FOR LEAVE" : foot.pane.talk.agentsRunning > 0 ? "AGENTS AT WORK" : "BACKGROUND TASKS AT WORK") : foot.pane.talk.reading.length > 0 ? "READING THE FILE" : Assistant.dictationNote || "READY"
            label: true
            color: foot.pane.talk.busy || foot.pane.talk.lingering || Assistant.dictating !== "" ? Colours.hazard : Colours.engraving
            font.pixelSize: Tokens.font.tiny

            Pick {
                pane: foot.pane
            }
        }
        Txt {
            id: hint

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            // (a low pane shows one workflow: how many more there are
            // goes here, not on a line of its own)
            text: foot.pane.low && foot.pane.workflows.length > 1 ? "+" + (foot.pane.workflows.length - 1) + " MORE · AGENTS" : foot.pane.talk.busy || foot.pane.talk.lingering ? "↵ QUEUE · ^C STOP" : "↵ SEND · ⇧↵ LINE"
            label: true
            color: Colours.surface2
            font.pixelSize: Tokens.font.tiny
        }
    }

    // the workflows at work, a line each
    WorkflowBar {
        pane: foot.pane
    }

    // sent on while Claude was at work, and not read yet
    Column {
        width: parent.width
        spacing: Tokens.s(3)
        visible: queued.count > 0

        Repeater {
            id: queued

            model: foot.pane.talk.queue.concat(foot.pane.talk.later)

            Item {
                id: waiting

                required property var modelData

                width: parent.width
                height: Tokens.s(18)

                Icon {
                    id: waitingIcon

                    anchors.verticalCenter: parent.verticalCenter
                    text: "schedule"
                    size: 12
                    color: Colours.hazard
                }
                Txt {
                    x: waitingIcon.width + Tokens.s(6)
                    width: parent.width - x
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: "QUEUED · " + waiting.modelData.shown.replace(/\s+/g, " ")
                    color: Colours.label
                    font.family: foot.pane.summaryFace
                    font.pixelSize: foot.pane.summaryPx

                    Pick {
                        pane: foot.pane
                    }
                }
            }
        }
    }

    // what goes with the next message
    AttachmentChips {
        pane: foot.pane
    }

    // attach · commands · agents · model and effort · mode · dictate
    KeyBank {
        id: bank

        pane: foot.pane
    }

    MessageBox {
        id: messageBox

        pane: foot.pane
        bankMenu: foot.bankMenu
        headMenu: foot.headMenu
    }
}
