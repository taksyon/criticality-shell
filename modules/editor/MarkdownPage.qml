// modules/editor/MarkdownPage.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Criticality
import qs.config
import qs.services
import qs.components

// A Markdown file laid out to be read, over its own text in the editor
// (CodeBuffer's `rendered`): the document reader's page (components/
// Markdown.qml), of what is typed and not only of what is saved. Beside the
// text in the other pane of a split it follows the typing, a moment after.
// A box of a task list pressed is ticked in the text, one undo step. It has
// the keys as the text would: the arrows, Page Up and Down, Space, Home and
// End scroll it, Escape goes back to the text, and the rest are the
// editor's own.
FocusScope {
    id: sheet

    required property Item buffer
    readonly property alias view: view
    // how far down it is, 0 to 1
    readonly property real share: view.contentHeight > view.height ? view.contentY / (view.contentHeight - view.height) : 0

    property string text: ""
    function read(): void {
        text = buffer.edit.text;
    }
    // as far down as the text was, once the words have their heights
    function goTo(share: real): void {
        Qt.callLater(() => view.contentY = Math.round(Math.max(0, view.contentHeight - view.height) * share));
    }
    function scroll(by: real): void {
        view.contentY = Math.max(0, Math.min(Math.max(0, view.contentHeight - view.height), view.contentY + by));
    }

    Component.onCompleted: read()
    // (laid out anew at a rest in the typing, not at every letter)
    Connections {
        target: sheet.buffer.doc

        function onRevisionChanged(): void {
            settle.restart();
        }
    }
    Timer {
        id: settle

        interval: 200
        onTriggered: sheet.read()
    }

    Keys.onPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return;
        const line = Tokens.t(48), page = view.height * 0.9;
        const k = event.key;
        if (k === Qt.Key_Down || k === Qt.Key_J)
            scroll(line);
        else if (k === Qt.Key_Up || k === Qt.Key_K)
            scroll(-line);
        else if (k === Qt.Key_PageDown || (k === Qt.Key_Space && !(event.modifiers & Qt.ShiftModifier)))
            scroll(page);
        else if (k === Qt.Key_PageUp || k === Qt.Key_Space)
            scroll(-page);
        else if (k === Qt.Key_Home)
            view.contentY = 0;
        else if (k === Qt.Key_End)
            scroll(view.contentHeight);
        else if (k === Qt.Key_Escape && !buffer.pane.putAway())
            buffer.rendered = false;
        else if (k !== Qt.Key_Escape)
            return;
        event.accepted = true;
    }

    Flickable {
        id: view

        Coast {
            target: view
        }

        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: words.height + Tokens.t(40)
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: T.ScrollBar {
            width: Tokens.t(6)
            visible: size < 1
            contentItem: Rectangle {
                color: Colours.edgeStrong
            }
        }

        // a press beside the words
        TapHandler {
            onTapped: sheet.forceActiveFocus()
        }
        Markdown {
            id: words

            objectName: "editorPage"
            x: Tokens.t(24)
            y: Tokens.t(20)
            width: view.width - Tokens.t(48)
            text: sheet.text
            // (as DOCUMENT CONTROL: the user's own file, its HTML taken as
            // what it means and its pictures drawn from beside it, never
            // fetched)
            html: true
            folder: sheet.buffer.path.slice(0, sheet.buffer.path.lastIndexOf("/"))
            paths: true
            form: true
            px: Tokens.font.body
            scroller: view
            keeps: true
            onTicked: (box, on) => sheet.tick(box, on)
            onTapped: words => {
                if (words.selectedText === "")
                    sheet.forceActiveFocus();
            }
        }
    }

    // the one letter between the brackets, put in the text as typing would
    // be (the page may be a moment behind it: read first)
    function tick(box: int, on: bool): void {
        const was = buffer.edit.text;
        const now = MarkdownTasks.toggled(was, box, on, true);
        let i = 0;
        while (i < was.length && was[i] === now[i])
            i++;
        // (a file only read keeps its text: the box goes back)
        if (i < was.length && !buffer.edit.readOnly)
            buffer.doc.replaceRange(i, i + 1, now[i]);
        read();
        forceActiveFocus();
    }
}
