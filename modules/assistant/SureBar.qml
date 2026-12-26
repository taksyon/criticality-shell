// modules/assistant/SureBar.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// "Are you sure?" on the assistant's pane: agents at work would be cut short
// (PaneState `confirming`).
Display {
    id: sureBar

    required property PaneState pane
    // how tall its keys are
    required property real tall

    objectName: "sureBar"
    visible: sureBar.pane.confirming !== ""
    width: parent.width
    implicitHeight: sureBody.height + padY * 2
    padX: Tokens.s(10)
    padY: Tokens.s(8)

    Column {
        id: sureBody

        width: parent.width
        spacing: Tokens.s(8)

        Txt {
            width: parent.width
            text: sureBar.pane.confirming === "close" ? "ARE YOU SURE? " + Assistant.channel(sureBar.pane.closingTab).title + " IS AT WORK" : "ARE YOU SURE? " + sureBar.pane.agentsAtWork + (sureBar.pane.agentsAtWork === 1 ? " AGENT IS" : " AGENTS ARE") + " AT WORK"
            label: true
            elide: Text.ElideRight
            color: Colours.displayHazard
            font.pixelSize: Tokens.font.tiny
        }
        Txt {
            width: parent.width
            text: sureBar.pane.confirming === "close" ? "Closing it stops it now. Its conversation goes in the history." : sureBar.pane.confirming === "ultra" ? "Turning ultracode off now changes the turn " + (sureBar.pane.agentsAtWork === 1 ? "the agent is" : "the agents are") + " working in." : "Stopping ends " + (sureBar.pane.agentsAtWork === 1 ? "it" : "them") + " now."
            wrapMode: Text.Wrap
            color: Colours.displayText
            font.pixelSize: Tokens.font.small
        }
        Row {
            id: sureKeys

            width: parent.width
            spacing: Tokens.s(6)

            Key {
                objectName: "sureYes"
                width: (sureKeys.width - sureKeys.spacing) / 2
                height: sureBar.tall
                strong: true
                text: sureBar.pane.confirming === "close" ? "STOP AND CLOSE" : sureBar.pane.confirming === "ultra" ? "TURN IT OFF" : "STOP ^C"
                fontSize: Tokens.font.tiny
                lit: true
                lamp: Colours.accent
                onClicked: {
                    sureBar.pane.confirmed(true);
                    sureBar.pane.engage();
                }
            }
            Key {
                objectName: "sureNo"
                width: (sureKeys.width - sureKeys.spacing) / 2
                height: sureBar.tall
                strong: true
                text: "KEEP WORKING ESC"
                fontSize: Tokens.font.tiny
                onClicked: {
                    sureBar.pane.confirmed(false);
                    sureBar.pane.engage();
                }
            }
        }
    }
}
