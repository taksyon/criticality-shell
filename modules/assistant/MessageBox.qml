// modules/assistant/MessageBox.qml
pragma ComponentBehavior: Bound

import QtQuick
import Criticality
import qs.config
import qs.services
import qs.components

// The box to type to Claude in, and what its keys do. On a desk the whole
// composer is this box, with room in it over the words for what is attached
// and under them for the keys (Composer).
Display {
    id: messageBox

    required property PaneState pane
    // the menus, which have the arrows, Enter and Escape while one is up
    required property BankMenu bankMenu
    required property HeadMenu headMenu
    required property LowMenu lowMenu
    readonly property alias entry: entry

    // room kept in it over the words, and under them
    property real headRoom: 0
    property real footRoom: 0
    // the most and the least the words have
    property real most: messageBox.pane.low ? Tokens.s(110) : Tokens.s(150)
    property real least: messageBox.pane.low ? Tokens.s(34) : Tokens.s(44)

    objectName: "messageBox"
    implicitHeight: Math.min(most, Math.max(least, entry.contentHeight + padY * 2 + 2)) + headRoom + footRoom
    padX: Tokens.s(10)
    padY: messageBox.pane.low ? Tokens.s(7) : Tokens.s(8)

    Flickable {
        id: entryView

        y: messageBox.headRoom
        width: parent.width
        height: parent.height - messageBox.headRoom - messageBox.footRoom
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
                // (a picture or files on the clipboard become attachments,
                // as with Ctrl+V)
                paster: () => messageBox.pane.talk.pasteClip()
                onOpening: messageBox.pane.engage()
                // a question, a sheet or a permission asked:
                // Escape answers it, the first time
                passEscape: messageBox.pane.menu !== "" || messageBox.pane.keysUp || messageBox.pane.headOpen || messageBox.pane.agentsOut || messageBox.pane.confirming !== "" || messageBox.pane.sheet !== "" || messageBox.pane.asideOut || messageBox.pane.talk.ask !== null
            }

            // a slash command at the head of the message, lit as it is
            // known: one that can be used here, or one that only a
            // terminal's Claude Code has
            readonly property var command: messageBox.pane.slash.read(text)

            readonly property LeadInk ink: LeadInk {
                document: entry.textDocument
                start: entry.command?.start ?? 0
                length: entry.command?.length ?? 0
                colour: entry.command?.here ? Colours.displayUranium : Colours.displayAccent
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
                if (messageBox.lowMenu.keyPressed(event) || messageBox.bankMenu.keyPressed(event) || messageBox.headMenu.keyPressed(event)) {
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
                        messageBox.pane.sheet = messageBox.pane.sheet === "folder" ? messageBox.pane.folderBack : "";
                    else if (messageBox.pane.asideOut)
                        messageBox.pane.talk.aside.dismiss();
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
                    if (messageBox.pane.sideOpen)
                        messageBox.pane.searchAsked();
                    else
                        messageBox.pane.toggleSheet("history");
                } else if (ctrl && event.key === Qt.Key_B && messageBox.pane.desk) {
                    messageBox.pane.foldSide();
                } else if (ctrl && event.key === Qt.Key_M && messageBox.pane.low) {
                    messageBox.pane.toggleKeys();
                } else if (ctrl && event.key === Qt.Key_O) {
                    messageBox.pane.toggleHead();
                } else if (ctrl && event.key === Qt.Key_D) {
                    Assistant.dictate();
                } else if (ctrl && event.key === Qt.Key_N) {
                    messageBox.pane.startAfresh();
                } else if (!ctrl && event.key === Qt.Key_Tab && messageBox.suggestion !== "") {
                    // what Claude Code thinks comes next, into the box
                    entry.text = messageBox.suggestion;
                    entry.cursorPosition = entry.length;
                    Sounds.play("tick");
                } else if (ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
                    messageBox.pane.stepTab(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                    messageBox.pane.view.page(event.key === Qt.Key_PageUp ? -1 : 1);
                } else {
                    return;
                }
                event.accepted = true;
            }
        }
    }

    // What Claude Code thinks you may say next, while the box is empty: in
    // the box's own face and dim, Tab puts it in. (Not while leave is
    // asked: Enter on the empty box answers that.)
    readonly property string suggestion: entry.text === "" && entry.preeditText === "" && messageBox.pane.talk.ask === null ? messageBox.pane.talk.suggestion : ""
    Txt {
        objectName: "suggestion"
        y: messageBox.headRoom
        width: entryView.width
        visible: messageBox.suggestion !== ""
        text: messageBox.suggestion
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        color: Colours.displayLabel
        opacity: 0.55
        font.family: messageBox.pane.messageFace
        font.pixelSize: messageBox.pane.messagePx
    }
    Txt {
        objectName: "suggestionKey"
        anchors.right: parent.right
        anchors.bottom: entryView.bottom
        visible: messageBox.suggestion !== ""
        text: "TAB"
        label: true
        color: Colours.displayLabel
        opacity: 0.6
        font.pixelSize: Tokens.font.tiny
    }
    Txt {
        y: messageBox.headRoom
        visible: entry.text === "" && entry.preeditText === "" && messageBox.suggestion === ""
        text: "ASK " + messageBox.pane.talk.title
        label: true
        color: Colours.displayLabel
        opacity: 0.6
        font.pixelSize: Tokens.font.small
        height: entry.cursorRectangle.height
    }

    // (the room under the last line has the box's menu too)
    MouseArea {
        anchors.fill: entryView
        acceptedButtons: Qt.RightButton
        cursorShape: Qt.IBeamCursor
        onClicked: mouse => {
            const at = mapToItem(entry, mouse.x, mouse.y);
            entryVim.fieldMenu.open(at.x, at.y);
        }
    }
}
