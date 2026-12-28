// modules/assistant/TalkEnd.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The end of the conversation: a lit rule under the last
// message with a tag on it, END once the last reply is in
// and LIVE while one is coming, so that a scroll down
// shows plainly there is no more. Drawn once: nothing on
// it moves. (It has no `role`: what walks the rows passes
// over it.)
Item {
    id: talkEnd

    required property PaneState pane
    required property Item view

    readonly property color hue: talkEnd.pane.talk.busy ? Colours.hazard : Colours.peach

    objectName: "talkEnd"
    visible: talkEnd.view.count > 0
    x: talkEnd.view.columnX
    width: talkEnd.view.columnWidth
    height: endTag.y + endTag.height + Tokens.s(6)

    // Under the last reply, once it is in: a little room, then
    // a row of small keys for it. COPY copies Claude's
    // messages since your last one, not its UPDATE rows
    // (lastReply); RETRY sends that message again. (No thumbs: the CLI has no way to rate a
    // reply from here.)
    Row {
        id: replyActs

        objectName: "replyActs"
        visible: talkEnd.pane.lastTurn !== null
        x: Tokens.s(10)
        y: Tokens.s(12)
        spacing: Tokens.s(6)

        Key {
            id: replyCopy

            objectName: "replyCopyKey"
            height: Tokens.s(26)
            cut: Tokens.s(4)
            strong: true
            icon: replyCopied.running ? "check" : "content_copy"
            iconSize: 14
            text: replyCopied.running ? "COPIED" : "COPY"
            fontSize: Tokens.font.tiny
            onClicked: {
                const said = talkEnd.pane.lastReply();
                if (said === "")
                    return;
                Sounds.play("copy");
                Quickshell.execDetached(["wl-copy", "--", said]);
                replyCopied.restart();
                talkEnd.pane.engage();
            }

            Timer {
                id: replyCopied

                interval: 1200
            }
            SetTip {
                want: replyCopy.hovered && !replyCopy.pressed
                text: "Copy the reply: all " + Assistant.engineCalled(talkEnd.pane.talk.engine, true) + " said to your last message"
            }
        }
        Key {
            id: replyRetry

            objectName: "replyRetryKey"
            visible: (talkEnd.pane.lastTurn?.you ?? -1) >= 0
            enabled: talkEnd.pane.ready && talkEnd.pane.talk.reading.length === 0
            height: Tokens.s(26)
            cut: Tokens.s(4)
            strong: true
            icon: "refresh"
            iconSize: 14
            text: "RETRY"
            fontSize: Tokens.font.tiny
            onClicked: {
                if (talkEnd.pane.retry())
                    Sounds.play("tick");
                else
                    Sounds.play("lockout");
            }

            SetTip {
                want: replyRetry.hovered && !replyRetry.pressed
                text: "Ask again: your last message sent once more, for another reply (what was attached to it is not)"
            }
        }
    }

    // the rule either side of the tag, lit toward it
    Rectangle {
        anchors.left: parent.left
        anchors.right: endTag.left
        anchors.rightMargin: Tokens.s(8)
        anchors.verticalCenter: endTag.verticalCenter
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal

            GradientStop {
                position: 0
                color: Colours.alpha(talkEnd.hue, 0.08)
            }
            GradientStop {
                position: 1
                color: Colours.alpha(talkEnd.hue, 0.7)
            }
        }
    }
    Rectangle {
        anchors.left: endTag.right
        anchors.leftMargin: Tokens.s(8)
        anchors.right: parent.right
        anchors.verticalCenter: endTag.verticalCenter
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal

            GradientStop {
                position: 0
                color: Colours.alpha(talkEnd.hue, 0.7)
            }
            GradientStop {
                position: 1
                color: Colours.alpha(talkEnd.hue, 0.08)
            }
        }
    }
    CutBox {
        id: endTag

        anchors.horizontalCenter: parent.horizontalCenter
        y: replyActs.visible ? replyActs.y + replyActs.height + Tokens.s(10) : Tokens.s(4)
        width: endWord.implicitWidth + Tokens.s(18)
        height: endWord.implicitHeight + Tokens.s(6)
        tl: Tokens.s(4)
        br: Tokens.s(4)
        color: Colours.alpha(talkEnd.hue, 0.1)
        borderColor: Colours.alpha(talkEnd.hue, 0.6)

        Txt {
            id: endWord

            objectName: "talkEndTag"
            anchors.centerIn: parent
            text: talkEnd.pane.talk.busy ? "LIVE" : "END"
            label: true
            color: talkEnd.hue
            font.pixelSize: Tokens.font.tiny
            font.letterSpacing: Tokens.font.trackingWide
        }
    }
}
