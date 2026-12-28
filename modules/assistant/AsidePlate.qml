// modules/assistant/AsidePlate.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The side question's card (/btw): what was asked beside the conversation
// and the answer, over the foot of the conversation, which goes on
// under it. Nothing waits on it: typing, scrolling and the turn under way
// carry on. Another /btw while it is up asks on; Escape or its cross puts
// it away, and /btw alone brings it back. (What is asked: AsideTalk.)
Item {
    id: card

    required property PaneState pane
    // the conversation, whose foot it stands at, and the column of words
    // over the box, whose width it has
    required property Item box
    required property Item foot
    readonly property var aside: card.pane.talk.aside
    readonly property real pad: Tokens.s(10)
    readonly property string answer: aside.asked.length > 0 ? aside.asked[aside.asked.length - 1].response : ""

    objectName: "asideCard"
    visible: card.pane.asideOut && card.pane.shown
    x: foot.x + Tokens.s(4)
    y: box.y + box.height - height
    width: foot.width - Tokens.s(8)
    height: Math.min(box.height * (card.pane.low ? 0.9 : 0.6), head.height + words.height + note.height + pad * 2 + Tokens.s(18))

    // (its own presses and wheel stop here)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: card.pane.engage()
        onWheel: wheel => wheel.accepted = true
    }
    CutBox {
        anchors.fill: parent
        tl: Tokens.s(8)
        br: Tokens.s(8)
        color: Colours.plateRaised
        borderColor: Colours.alpha(Colours.coolant, 0.55)
    }
    // the lit strip along the top
    Rectangle {
        x: Tokens.s(10)
        y: 1
        width: parent.width - Tokens.s(20)
        height: Tokens.s(2)
        color: Colours.coolant
    }

    Item {
        id: head

        x: card.pad
        y: card.pad
        width: parent.width - card.pad * 2
        height: Tokens.s(18)

        Pip {
            id: lamp

            anchors.verticalCenter: parent.verticalCenter
            blink: card.aside.waiting
            color: card.aside.waiting ? Colours.hazard : Colours.coolant
        }
        Txt {
            objectName: "asideTitle"
            anchors.verticalCenter: parent.verticalCenter
            x: lamp.width + Tokens.s(8)
            width: Math.max(0, copyKey.x - x - Tokens.s(8))
            elide: Text.ElideRight
            text: "BY THE WAY" + (card.aside.early ? " · ONE AT A TIME" : card.aside.waiting ? " · ASKING" : "")
            label: true
            color: card.aside.waiting ? Colours.hazard : Colours.text
            font.pixelSize: Tokens.font.tiny
        }
        Icon {
            id: copyKey

            objectName: "asideCopy"
            visible: card.answer !== ""
            anchors.right: closeKey.left
            anchors.rightMargin: Tokens.s(14)
            anchors.verticalCenter: parent.verticalCenter
            text: copied.running ? "check" : "content_copy"
            size: 16
            color: copyArea.containsMouse ? Colours.bright : Colours.text

            MouseArea {
                id: copyArea

                anchors.fill: parent
                anchors.margins: -Tokens.s(6)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Sounds.play("copy");
                    Quickshell.execDetached(["wl-copy", "--", card.answer]);
                    copied.restart();
                    card.pane.engage();
                }
            }
            SetTip {
                want: copyArea.containsMouse && !copyArea.pressed
                text: "Copy the answer"
            }
            Timer {
                id: copied

                interval: 1200
            }
        }
        Icon {
            id: closeKey

            objectName: "asideClose"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "close"
            size: 16
            color: closeArea.containsMouse ? Colours.bright : Colours.text

            MouseArea {
                id: closeArea

                anchors.fill: parent
                anchors.margins: -Tokens.s(6)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    card.aside.dismiss();
                    card.pane.engage();
                }
            }
            SetTip {
                want: closeArea.containsMouse && !closeArea.pressed
                text: "Put it away (Escape); /btw alone brings it back"
            }
        }
    }

    Flickable {
        id: view

        // the last question is kept in sight as its answer comes, until
        // the card is scrolled
        property bool follow: true

        function toLast(): void {
            const last = rows.count > 0 ? rows.itemAt(rows.count - 1) : null;
            if (follow && last)
                contentY = Math.max(0, Math.min(last.y, contentHeight - height));
        }

        objectName: "asideView"
        x: card.pad
        y: head.y + head.height + Tokens.s(8)
        width: parent.width - card.pad * 2
        height: Math.max(0, note.y - y - Tokens.s(6))
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: words.height
        onContentHeightChanged: Qt.callLater(toLast)
        onHeightChanged: Qt.callLater(toLast)
        onMovementStarted: follow = false

        Connections {
            target: card.aside

            function onAskedChanged(): void {
                view.follow = true;
                Qt.callLater(view.toLast);
            }
        }

        Column {
            id: words

            width: parent.width
            spacing: Tokens.s(12)

            Txt {
                width: parent.width
                visible: card.aside.asked.length === 0
                text: card.aside.has ? "Type /btw and a question: " + Assistant.engineCalled(card.pane.talk.engine, true) + " answers it here, and the conversation goes on without it." : "Not to be had with Codex: it has no way to be asked beside its conversation."
                wrapMode: Text.Wrap
                color: Colours.text
                font.pixelSize: Tokens.font.small
            }
            Repeater {
                id: rows

                model: card.aside.asked

                Column {
                    id: row

                    required property var modelData

                    width: words.width
                    spacing: Tokens.s(6)

                    Txt {
                        width: parent.width
                        text: row.modelData.question
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Colours.coolant
                        font.family: card.pane.messageFace
                        font.pixelSize: card.pane.messagePx
                    }
                    Markdown {
                        objectName: "asideAnswer"
                        width: parent.width
                        visible: row.modelData.response !== ""
                        text: row.modelData.response
                        face: card.pane.messageFace
                        px: card.pane.messagePx
                        codeFace: card.pane.codeFace
                        codePx: card.pane.codePx
                        paths: Config.assistant.fileLinks
                        folder: card.pane.talk.tools ? card.pane.talk.directory : ""
                        scroller: view
                        onTapped: said => card.pane.tapped(said)
                        onAsked: (link, said, at) => card.pane.linkAsked(link, said, at)
                        onCopied: card.pane.engage()
                        onTicked: card.pane.engage()
                    }
                    Txt {
                        width: parent.width
                        visible: row.modelData.error !== ""
                        text: "not answered: " + row.modelData.error
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Colours.hazard
                        font.pixelSize: Tokens.font.small
                    }
                }
            }
        }
    }
    Coast {
        anchors.fill: view
        target: view
    }

    Txt {
        id: note

        x: card.pad
        y: parent.height - card.pad - height
        width: parent.width - card.pad * 2
        elide: Text.ElideRight
        text: "NOT IN THE CONVERSATION" + (card.aside.has ? " · /BTW ASKS MORE" : "")
        label: true
        color: Colours.engraving
        font.pixelSize: Tokens.font.tiny
    }
}
