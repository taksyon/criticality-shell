// modules/assistant/Conversation.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// What has been said on the assistant pane's tab: the conversation
// (TalkView), how far down it you are, the key back down to its end, the
// menu by the words selected in it (ReplyMenu), and what stands there
// before anything is said.
Item {
    id: listBox

    required property PaneState pane
    readonly property alias view: view

    // the column held while the window is resized, and the words as
    // they were fading into them laid out again
    ReflowHold {
        id: talkHold

        objectName: "talkHold"
        z: 1
        x: view.x
        y: view.y
        width: view.width
        height: view.height
        host: listBox.pane.host
        target: view
        ground: Colours.base
        liveWidth: view.width
    }

    TalkView {
        id: view

        pane: listBox.pane
        box: listBox
        hold: talkHold
        // (the key back to the end has a lane of its own under the
        // words while it shows: over them, it would sit on a copy key)
        height: parent.height - (endKey.visible ? endKey.height + Tokens.s(6) : 0)
    }

    // how far down the conversation you are
    Rectangle {
        visible: listBox.pane.listed === "" && view.contentHeight > view.height
        x: parent.width - 2
        y: view.visibleArea.yPosition * parent.height
        width: 2
        height: Math.max(Tokens.s(12), view.visibleArea.heightRatio * parent.height)
        color: Colours.alpha(Colours.peach, 0.6)
    }
    // Scrolled up away from the end: a key back down to it, with the
    // end's word on it (LIVE, its lamp lit, while a reply comes in
    // below). Gone again at the end, where the end mark says it. It
    // sits in the middle of a lane of its own under the conversation,
    // just over the box, and the view gives that lane up while it
    // shows, so that it covers nothing (a copy key at the foot of the
    // view least of all). (Whether it shows is judged against the whole
    // box, not the view it shortens.)
    Key {
        id: endKey

        objectName: "endKey"
        visible: listBox.pane.listed === "" && view.count > 0 && !view.stick && !view.short && view.contentHeight > listBox.height
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        height: listBox.pane.low ? Tokens.s(26) : Tokens.s(32)
        cut: Tokens.s(4)
        strong: true
        icon: "keyboard_double_arrow_down"
        iconSize: 16
        text: listBox.pane.talk.busy ? "LIVE" : "END"
        fontSize: Tokens.font.tiny
        led: true
        ledLit: listBox.pane.talk.busy
        lamp: Colours.hazard
        onClicked: {
            // (a coast or a flick still going would carry it off again)
            view.coast.stop();
            view.cancelFlick();
            view.stick = true;
            view.toEnd();
            listBox.pane.engage();
        }
    }

    // Whether a button is down on the conversation: the reply menu
    // waits for it to be let go. (Over the view, so that its handler
    // sees the press before the words take it; it only looks.)
    Item {
        anchors.fill: parent
        z: 4

        PointHandler {
            acceptedButtons: Qt.LeftButton
            onActiveChanged: listBox.pane.dragging = active
        }
    }
    ReplyMenu {
        pane: listBox.pane
        view: view
        box: listBox
    }

    // nothing said yet, or nothing to say it to
    Column {
        anchors.centerIn: parent
        width: parent.width - Tokens.s(40)
        visible: listBox.pane.listed === "" && listBox.pane.talk.log.count === 0
        spacing: Tokens.s(10)

        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            text: !listBox.pane.ready ? "link_off" : listBox.pane.talk.tools ? "terminal" : "forum"
            size: 40
            color: Colours.surface2
        }
        Txt {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: !Assistant.installed ? "CLAUDE CODE IS NOT INSTALLED" : !Assistant.signedIn ? "NOT SIGNED IN" : listBox.pane.talk.title
            label: true
            font.pixelSize: Tokens.font.small
            color: Colours.engraving

            Pick {
                pane: listBox.pane
            }
        }
        Txt {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: !Assistant.installed ? `no "${Assistant.command}" command was found` : !Assistant.signedIn ? `run "${Assistant.command} auth login" in a terminal` : listBox.pane.talk.tools ? "reads files and runs commands in " + Assistant.tilde(listBox.pane.talk.directory) + ", and asks first" + (listBox.pane.talk.sharing.length > 0 ? "; " + listBox.pane.talk.sharing.map(c => c.title).join(", ") + (listBox.pane.talk.sharing.length === 1 ? " works" : " work") + (listBox.pane.talk.sharesFolder ? " there too" : " in the same repository too") : "") : "no files, no commands: only talk"
            label: true
            font.capitalization: Font.MixedCase
            font.pixelSize: Tokens.font.tiny
            color: Colours.surface2

            Pick {
                pane: listBox.pane
            }
        }
    }
}
