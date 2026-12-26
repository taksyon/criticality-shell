// modules/assistant/MessageBox.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The box to type to Claude in, and the key that sends it (or stops the
// reply that is coming).
Row {
    id: messageBox

    required property PaneState pane
    // the menus, which have the arrows, Enter and Escape while one is up
    required property BankMenu bankMenu
    required property HeadMenu headMenu
    readonly property alias entry: entry

    width: parent.width
    spacing: Tokens.s(8)

    Display {
        id: well

        width: parent.width - sendKey.width - parent.spacing
        implicitHeight: Math.min(messageBox.pane.low ? Tokens.s(110) : Tokens.s(150), Math.max(messageBox.pane.low ? Tokens.s(34) : Tokens.s(44), entry.contentHeight + padY * 2 + 2))
        padX: Tokens.s(10)
        padY: messageBox.pane.low ? Tokens.s(7) : Tokens.s(8)

        Flickable {
            id: entryView

            width: parent.width
            height: parent.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: entry.contentHeight

            TextEdit {
                id: entry

                Keys.forwardTo: [entryVim]

                VimField {
                    id: entryVim

                    out: messageBox.pane.shown
                    // a question, a sheet or a permission asked:
                    // Escape answers it, the first time
                    passEscape: messageBox.pane.menu !== "" || messageBox.pane.headOpen || messageBox.pane.agentsOut || messageBox.pane.confirming !== "" || messageBox.pane.sheet !== "" || messageBox.pane.talk.ask !== null
                }

                width: entryView.width
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                color: Colours.displayText
                selectionColor: Colours.alpha(Colours.peach, 0.4)
                selectedTextColor: Colours.displayText
                font.family: messageBox.pane.messageFace
                font.pixelSize: messageBox.pane.messagePx
                font.weight: Font.Medium
                focus: messageBox.pane.shown
                // keeps the cursor's line in the well
                onCursorRectangleChanged: {
                    const r = cursorRectangle;
                    if (r.y < entryView.contentY)
                        entryView.contentY = r.y;
                    else if (r.y + r.height > entryView.contentY + entryView.height)
                        entryView.contentY = r.y + r.height - entryView.height;
                }
                cursorDelegate: Rectangle {
                    width: Tokens.s(2)
                    color: Colours.displayPeach
                    visible: entry.activeFocus && messageBox.pane.engaged
                }

                // a press in the box itself: the text takes it
                // (the plate's own click, under it, never sees
                // it), so a locked plate that had let go of the
                // keyboard takes it back here
                TapHandler {
                    onPressedChanged: if (pressed)
                        messageBox.pane.engage()
                }

                Keys.onPressed: event => {
                    const ctrl = event.modifiers & Qt.ControlModifier;
                    const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
                    const asking = messageBox.pane.talk.ask !== null;
                    // an open menu has the arrows, Enter and Escape
                    if (messageBox.bankMenu.keyPressed(event) || messageBox.headMenu.keyPressed(event)) {
                        event.accepted = true;
                        return;
                    }
                    if (event.key === Qt.Key_Escape) {
                        // (locked, the last Escape only lets go of the keyboard)
                        if (messageBox.pane.lightbox !== null)
                            messageBox.pane.closeShot();
                        else if (messageBox.pane.confirming !== "")
                            messageBox.pane.confirmed(false);
                        else if (messageBox.pane.agentsOut)
                            messageBox.pane.agentsOut = false;
                        else if (messageBox.pane.sheet !== "")
                            messageBox.pane.sheet = messageBox.pane.sheet === "folder" ? "tabs" : "";
                        else if (asking)
                            messageBox.pane.talk.respond(false);
                        else if (entry.text !== "")
                            entry.clear();
                        else
                            messageBox.pane.dismissed();
                    } else if (enter && !(event.modifiers & Qt.ShiftModifier)) {
                        if (asking && entry.text.trim() === "")
                            messageBox.pane.talk.respond(true);
                        else
                            messageBox.pane.send();
                    } else if (ctrl && event.key === Qt.Key_C && entry.selectedText === "") {
                        messageBox.pane.stopAsked(true);
                    } else if (ctrl && event.key === Qt.Key_V) {
                        // a picture or files become attachments;
                        // words come back to be pasted (pasteText)
                        messageBox.pane.talk.pasteClip();
                    } else if (ctrl && event.key === Qt.Key_H) {
                        messageBox.pane.toggleSheet("history");
                    } else if (ctrl && event.key === Qt.Key_O) {
                        messageBox.pane.toggleHead();
                    } else if (ctrl && event.key === Qt.Key_D) {
                        Assistant.dictate();
                    } else if (ctrl && event.key === Qt.Key_N) {
                        messageBox.pane.sheet = "";
                        messageBox.pane.talk.reset();
                    } else if (ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
                        messageBox.pane.stepTab(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                    } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                        messageBox.pane.view.letGo();
                        const by = (event.key === Qt.Key_PageUp ? -1 : 1) * messageBox.pane.view.height * 0.8;
                        messageBox.pane.view.contentY = Math.max(messageBox.pane.view.originY, Math.min(messageBox.pane.view.originY + Math.max(0, messageBox.pane.view.contentHeight - messageBox.pane.view.height), messageBox.pane.view.contentY + by));
                    } else {
                        return;
                    }
                    event.accepted = true;
                }
            }
        }

        Txt {
            visible: entry.text === "" && entry.preeditText === ""
            text: "ASK " + messageBox.pane.talk.title
            label: true
            color: Colours.displayLabel
            opacity: 0.6
            font.pixelSize: Tokens.font.small
            height: entry.cursorRectangle.height
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.IBeamCursor
        }
    }

    // sends; while a reply is coming, stops it, unless
    // there is something typed: that is sent on, to
    // wait its turn (Assistant: queue)
    Key {
        id: sendKey

        readonly property bool filled: entry.text.trim() !== "" || messageBox.pane.talk.attachments.length > 0
        // (after the reply, while agents work on in the
        // background, it stops them)
        readonly property bool stops: (messageBox.pane.talk.busy || messageBox.pane.talk.lingering) && !sendKey.filled

        objectName: "sendKey"
        anchors.bottom: parent.bottom
        width: Tokens.s(48)
        height: messageBox.pane.low ? Tokens.s(34) : Tokens.s(44)
        strong: true
        icon: sendKey.stops ? "stop" : "arrow_upward"
        iconSize: 22
        lit: sendKey.stops
        lamp: Colours.accent
        enabled: sendKey.stops || (messageBox.pane.ready && sendKey.filled)
        onClicked: {
            if (sendKey.stops)
                messageBox.pane.stopAsked(false);
            else
                messageBox.pane.send();
            messageBox.pane.engage();
        }
    }
}
