// modules/assistant/DeskBar.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The strip over the conversation on the assistant's desk: whose
// conversation it is and the folder it works in (a press picks another),
// and at the right the pane's own keys, each as wide as its words: focus
// mode, the editor beside it, and back onto the plate. Where the middle is
// narrow they keep only their glyphs. With the right column (WorkColumn)
// folded away, the last of them, by the edge it went to, brings it out.
Item {
    id: bar

    required property PaneState pane
    readonly property var talk: bar.pane.talk
    readonly property bool wordy: width >= Tokens.s(560)

    implicitHeight: Tokens.s(28)

    Row {
        id: name

        anchors.left: parent.left
        anchors.right: keys.left
        anchors.rightMargin: Tokens.s(10)
        height: parent.height
        spacing: Tokens.s(8)

        Rectangle {
            width: Tokens.s(3)
            height: Tokens.s(18)
            anchors.verticalCenter: parent.verticalCenter
            color: Colours.peach
        }
        Txt {
            id: title

            objectName: "deskTitle"
            width: Math.min(implicitWidth, name.width - Tokens.s(11))
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: bar.talk.title
            color: Colours.text
            font.pixelSize: Tokens.font.small
            font.letterSpacing: Tokens.font.trackingWide
        }
        Item {
            objectName: "deskFolder"
            readonly property real room: name.width - title.width - Tokens.s(19)

            visible: bar.talk.tools && room >= Tokens.s(60)
            width: Math.min(folderWord.x + folderWord.implicitWidth, room)
            height: parent.height

            Icon {
                id: folderIcon

                anchors.verticalCenter: parent.verticalCenter
                text: "folder"
                size: 13
                color: folderWord.color
            }
            Txt {
                id: folderWord

                x: folderIcon.width + Tokens.s(4)
                width: Math.max(0, parent.width - x)
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideMiddle
                text: Assistant.tilde(bar.talk.directory)
                color: folderArea.containsMouse ? Colours.bright : Assistant.folderInk(bar.talk)
                font.pixelSize: Tokens.font.tiny
            }
            MouseArea {
                id: folderArea

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("tick");
                    bar.pane.pickFolder(bar.pane.tab);
                }
            }
            SetTip {
                want: folderArea.containsMouse
                text: "Works in " + Assistant.tilde(bar.talk.directory) + (bar.talk.sharing.length > 0 ? ", as " + bar.talk.sharing.map(c => c.name).join(" and ") + (bar.talk.sharing.length === 1 ? " does" : " do") : "") + ". Pick another folder"
            }
        }
    }

    Row {
        id: keys

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.s(6)

        Key {
            id: focusKey

            objectName: "deskFocusKey"
            visible: bar.talk.tools
            width: bar.wordy ? implicitWidth : Tokens.s(32)
            height: Tokens.s(27)
            cut: Tokens.s(4)
            strong: true
            icon: "summarize"
            iconSize: 15
            text: bar.wordy ? "FOCUS" : ""
            fontSize: Tokens.font.tiny
            latch: true
            lit: Config.assistant.focus
            lamp: Colours.uranium
            onClicked: bar.pane.toggleFocus()

            SetTip {
                want: focusKey.hovered && !focusKey.pressed
                text: Config.assistant.focus ? "Focus mode: every tool call again" : "Focus mode: a summary row for each stretch of tool calls"
            }
        }
        Key {
            id: benchKey

            objectName: "benchKey"
            visible: bar.pane.benchOn
            width: bar.wordy ? implicitWidth : Tokens.s(32)
            height: Tokens.s(27)
            cut: Tokens.s(4)
            strong: true
            icon: "edit_note"
            iconSize: 17
            text: bar.wordy ? "EDITOR" : ""
            fontSize: Tokens.font.tiny
            latch: true
            lit: bar.pane.benchOut
            lamp: Colours.coolant
            onClicked: bar.pane.benchToggled()

            SetTip {
                want: benchKey.hovered && !benchKey.pressed
                text: Procedures.apart ? "PROCEDURES, the text editor, in its window" : bar.pane.benchOut ? "Put the editor away" : "PROCEDURES, the text editor, beside the conversation"
            }
        }
        Key {
            id: popKey

            objectName: "deskPopKey"
            width: bar.wordy ? implicitWidth : Tokens.s(32)
            height: Tokens.s(27)
            cut: Tokens.s(4)
            strong: true
            // (the plate comes out on the screen in front, on the side its bar leaves it)
            icon: Tokens.bar.sideOn(Hypr.focusedMonitor?.name ?? "") === "right" ? "dock_to_left" : "dock_to_right"
            iconSize: 15
            text: bar.wordy ? "PLATE" : ""
            fontSize: Tokens.font.tiny
            onClicked: bar.pane.popRequested()

            SetTip {
                want: popKey.hovered && !popKey.pressed
                text: "Back onto the plate out of the frame"
            }
        }
        // the column folded away stands here: how many agents are at work
        // in it, and its key out again
        Key {
            id: workKey

            readonly property int busy: bar.talk.agentsRunning

            objectName: "workUnfold"
            visible: bar.pane.workFolded
            width: bar.wordy || busy > 0 ? implicitWidth : Tokens.s(32)
            height: Tokens.s(27)
            cut: Tokens.s(4)
            strong: true
            icon: "right_panel_open"
            iconSize: 16
            text: [bar.wordy ? "UNDER WAY" : "", busy > 0 ? String(busy) : ""].filter(w => w !== "").join(" ")
            fontSize: Tokens.font.tiny
            led: busy > 0
            ledLit: busy > 0
            lamp: Colours.hazard
            onClicked: bar.pane.foldWork()

            SetTip {
                want: workKey.hovered && !workKey.pressed
                text: "What is under way, in its column: agents, workflows and the files changed" + (workKey.busy > 0 ? ` (${workKey.busy} at work)` : "")
            }
        }
    }
}
