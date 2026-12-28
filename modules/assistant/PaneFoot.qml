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
    required property LowMenu lowMenu
    readonly property alias entry: composer.entry
    readonly property alias bank: composer.bank
    readonly property alias menuKey: composer.menuKey
    readonly property alias composer: composer

    y: parent.height - height
    width: parent.width
    spacing: foot.pane.low ? Tokens.s(5) : Tokens.s(8)

    // "Are you sure?": agents at work would be cut short (confirming)
    SureBar {
        pane: foot.pane
        tall: composer.bank.tall
    }

    // Claude Code wants to use a tool
    LeaveBar {
        pane: foot.pane
        tall: composer.bank.tall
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
            text: Assistant.dictating === "rec" ? (foot.pane.low ? "LISTENING · ^D STOPS" : "LISTENING · THE MIC KEY STOPS") : Assistant.dictating === "work" ? "WRITING IT OUT" : !Assistant.installedOf(foot.pane.talk.engine) ? "NOT INSTALLED" : !foot.pane.ready ? "NOT SIGNED IN" : foot.pane.talk.busy ? foot.pane.talk.status : foot.pane.talk.lingering ? (foot.pane.talk.ask !== null ? "WAITING FOR LEAVE" : foot.pane.talk.agentsRunning > 0 ? "AGENTS AT WORK" : "BACKGROUND TASKS AT WORK") : foot.pane.talk.reading.length > 0 ? "READING THE FILE" : Assistant.dictationNote || "READY"
            label: true
            color: foot.pane.talk.busy || foot.pane.talk.lingering || Assistant.dictating !== "" ? Colours.hazard : Colours.engraving
            font.pixelSize: Tokens.font.tiny

            Pick {
                pane: foot.pane
            }
        }
        Txt {
            id: hint

            anchors.right: modeTag.visible ? modeTag.left : parent.right
            anchors.rightMargin: modeTag.visible ? Tokens.s(8) : 0
            anchors.verticalCenter: parent.verticalCenter
            // (a low pane shows one workflow: how many more there are
            // goes here, not on a line of its own)
            text: foot.pane.low && foot.pane.workflows.length > 1 ? "+" + (foot.pane.workflows.length - 1) + " MORE · AGENTS" : foot.pane.talk.busy || foot.pane.talk.lingering ? "↵ QUEUE · ^C STOP" : "↵ SEND · ⇧↵ LINE"
            label: true
            color: Colours.surface2
            font.pixelSize: Tokens.font.tiny
        }
        // A low pane's mode key is in its menu, and Claude acting by itself
        // must be seen with that shut: the mode, unless it is manual, on a
        // lamp of its colour. A press on it opens the menu on the modes.
        Rectangle {
            id: modeTag

            readonly property color hue: foot.pane.modeHue(foot.pane.talk.mode)

            objectName: "modeTag"
            visible: foot.pane.low && foot.pane.talk.tools && foot.pane.talk.mode !== "manual"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: modeWord.implicitWidth + Tokens.s(12)
            height: modeWord.implicitHeight + Tokens.s(2)
            color: Colours.alpha(hue, modeArea.containsMouse ? 0.4 : 0.22)
            border.width: 1
            border.color: hue

            Txt {
                id: modeWord

                anchors.centerIn: parent
                text: foot.pane.talk.mode
                label: true
                color: Qt.lighter(modeTag.hue, 1.2)
                font.pixelSize: Tokens.font.tiny
                font.weight: Font.Bold
            }
            MouseArea {
                id: modeArea

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("tick");
                    foot.pane.toggleMenu("mode");
                }
            }
        }
    }

    // the workflows at work, a line each (but where the desk's column has
    // them)
    WorkflowBar {
        pane: foot.pane
        visible: foot.pane.workflows.length > 0 && !foot.pane.workShown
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

    // the attachments, the keys and the box to type in
    Composer {
        id: composer

        pane: foot.pane
        bankMenu: foot.bankMenu
        headMenu: foot.headMenu
        lowMenu: foot.lowMenu
    }
}
