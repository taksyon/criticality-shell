// modules/assistant/LeaveBar.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// Claude Code wants to use a tool: what it asks leave for, and the keys
// that give it, for this once or from now on, or refuse it.
Display {
    id: leaveBar

    required property PaneState pane
    // how tall its keys are
    required property real tall

    visible: leaveBar.pane.talk.ask !== null
    width: parent.width
    implicitHeight: askBody.height + padY * 2
    padX: Tokens.s(10)
    padY: Tokens.s(8)

    Column {
        id: askBody

        width: parent.width
        spacing: Tokens.s(8)

        Txt {
            width: parent.width
            text: "LEAVE TO USE " + (leaveBar.pane.talk.ask?.tool ?? "")
            label: true
            elide: Text.ElideRight
            color: Colours.displayHazard
            font.pixelSize: Tokens.font.tiny

            Pick {
                pane: leaveBar.pane
                glass: true
            }
        }
        Txt {
            width: parent.width
            visible: text !== ""
            text: leaveBar.pane.talk.ask?.summary ?? ""
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 8
            elide: Text.ElideRight
            verticalAlignment: Text.AlignTop
            color: Colours.displayText
            font.family: leaveBar.pane.commandFace
            font.pixelSize: leaveBar.pane.commandPx

            Pick {
                pane: leaveBar.pane
                glass: true
            }
        }
        // why, where that is told apart (Codex's reason, and what it does not
        // say of its sandbox)
        Txt {
            objectName: "leaveWhy"
            width: parent.width
            visible: text !== ""
            text: leaveBar.pane.talk.ask?.why ?? ""
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
            color: Colours.displayLabel
            font.pixelSize: Tokens.font.small

            Pick {
                pane: leaveBar.pane
                glass: true
            }
        }
        Row {
            id: askKeys

            width: parent.width
            spacing: Tokens.s(6)

            Key {
                width: (askKeys.width - askKeys.spacing * 2) / 3
                height: leaveBar.tall
                strong: true
                text: "ALLOW ↵"
                fontSize: Tokens.font.tiny
                lit: true
                lamp: Colours.uranium
                onClicked: {
                    leaveBar.pane.talk.respond(true);
                    leaveBar.pane.engage();
                }
            }
            // and every later use of this tool, until
            // the conversation is started afresh
            Key {
                width: (askKeys.width - askKeys.spacing * 2) / 3
                height: leaveBar.tall
                strong: true
                text: "ALWAYS"
                fontSize: Tokens.font.tiny
                onClicked: {
                    leaveBar.pane.talk.respond(true, true);
                    leaveBar.pane.engage();
                }
            }
            Key {
                width: (askKeys.width - askKeys.spacing * 2) / 3
                height: leaveBar.tall
                strong: true
                text: "REFUSE ESC"
                fontSize: Tokens.font.tiny
                lamp: Colours.accent
                onClicked: {
                    leaveBar.pane.talk.respond(false);
                    leaveBar.pane.engage();
                }
            }
        }
    }
}
