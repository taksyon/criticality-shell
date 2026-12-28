// modules/reader/ReaderPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Criticality
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// DOCUMENT CONTROL: a Markdown file, laid out as the assistant lays out
// its replies (components/Markdown.qml), under a header with the file's
// name and its keys. EDIT (Ctrl+E) swaps the page for its plain text on
// the display glass, to type in, and READ lays out what was typed; SAVE
// (Ctrl+S) writes it to the file whole, REVERT drops it for the file's
// own text. The path line under the header opens another file (Enter).
// Escape does nothing here: the window shuts by its own close or IPC.
Item {
    id: root

    readonly property string name: Reader.path === "" ? "" : Reader.path.slice(Reader.path.lastIndexOf("/") + 1)
    readonly property color lamp: Reader.fault !== "" ? Colours.accent : Reader.dirty ? Colours.hazard : Colours.coolant

    function toggleEdit(): void {
        if (Reader.path === "")
            return;
        Sounds.play("tick");
        Reader.edit(!Reader.editing);
        // (the keys go with what is on show: Ctrl+E must find the pane
        // again once the box is out of sight)
        if (Reader.editing)
            box.forceActiveFocus();
        else
            root.forceActiveFocus();
    }
    function revert(): void {
        if (!Reader.dirty)
            return;
        Sounds.play("tick");
        Reader.revert();
    }

    // Ctrl+S and Ctrl+E, from the pane or the edit box
    function keyed(event: KeyEvent): void {
        if (!(event.modifiers & Qt.ControlModifier))
            return;
        if (event.key === Qt.Key_S) {
            Reader.save();
            event.accepted = true;
        } else if (event.key === Qt.Key_E) {
            root.toggleEdit();
            event.accepted = true;
        }
    }

    // what comes back with the window after a restart (AppWindow.shows)
    function leaves(): var {
        return {
            read: readAt.at,
            edit: editAt.at
        };
    }
    function takes(c: var): void {
        readAt.go(Number(c.read));
        editAt.go(Number(c.edit));
    }
    ScrollBack {
        id: readAt

        target: reading
    }
    ScrollBack {
        id: editAt

        target: editing
    }

    focus: true
    Keys.onPressed: event => root.keyed(event)
    Component.onCompleted: Reader.pane = root
    Component.onDestruction: if (Reader.pane === root)
        Reader.pane = null

    // ---- header ------------------------------------------------------
    Item {
        id: header

        x: Tokens.t(20)
        y: Tokens.t(16)
        width: parent.width - Tokens.t(40)
        height: Tokens.t(44)

        Rectangle {
            width: Tokens.t(4)
            height: parent.height
            color: root.lamp
        }
        Column {
            x: Tokens.t(14)
            width: keys.x - x - Tokens.t(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(3)

            Txt {
                width: parent.width
                elide: Text.ElideRight
                text: root.name !== "" ? root.name : "DOCUMENT CONTROL"
                color: Colours.bright
                font.pixelSize: Tokens.font.large
                font.weight: Font.Bold
                font.letterSpacing: Tokens.font.trackingWide
            }
            Txt {
                objectName: "readerStatus"
                width: parent.width
                elide: Text.ElideRight
                text: Reader.path === "" ? "NO FILE" : ["DOCUMENT CONTROL", Reader.editing ? "EDIT" : "READ", Reader.fault !== "" ? Reader.fault.toUpperCase() : Reader.refused !== "" ? "UNSAVED: SAVE OR REVERT BEFORE ANOTHER FILE" : Reader.warned ? "CHANGED ELSEWHERE: SAVE AGAIN WRITES OVER IT, REVERT TAKES IT" : Reader.overtaken ? "UNSAVED, AND THE FILE WAS CHANGED ELSEWHERE" : Reader.dirty ? "UNSAVED" : Reader.missing ? "NEW FILE" : "ON FILE"].join("  ·  ")
                label: true
                color: root.lamp
                font.pixelSize: Tokens.font.tiny
            }
        }
        Row {
            id: keys

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.t(8)

            SetButton {
                objectName: "readerEdit"
                enabled: Reader.path !== ""
                glyph: Reader.editing ? "visibility" : "edit_note"
                text: Reader.editing ? "READ" : "EDIT"
                tip: "Ctrl+E"
                onClicked: root.toggleEdit()
            }
            SetButton {
                objectName: "readerRevert"
                enabled: Reader.dirty
                glyph: "undo"
                text: "REVERT"
                tone: Colours.hazard
                tip: "Drop what was typed: the file's own text again"
                onClicked: root.revert()
            }
            SetButton {
                objectName: "readerSave"
                enabled: Reader.dirty
                glyph: "save"
                text: "SAVE"
                tone: Colours.hazard
                tip: "Ctrl+S"
                onClicked: Reader.save()
            }
        }
    }

    // ---- the path ----------------------------------------------------
    SetField {
        id: where

        objectName: "readerPath"
        x: header.x
        y: header.y + header.height + Tokens.t(12)
        width: header.width - browse.width - Tokens.t(6)
        value: Reader.path
        hint: "Path to a Markdown file (Enter opens it)"
        // Enter alone opens: a path half typed is not opened by a click
        // elsewhere (it waits, marked, and Escape takes it back)
        onAccepted: {
            Reader.show(text);
            if (Reader.refused === "")
                sync();
        }
    }
    BrowseKey {
        id: browse

        objectName: "readerBrowse"
        anchors.right: header.right
        y: where.y
        height: where.height
        want: ({
                caller: "reader",
                title: "Open a page",
                path: Reader.path,
                kinds: ["md", "markdown", "txt"],
                kindsName: "Markdown and text"
            })
        onGot: answer => Reader.show(answer.path)
    }

    // ---- the page ----------------------------------------------------
    Rectangle {
        id: page

        x: header.x
        y: where.y + where.height + Tokens.t(12)
        width: header.width
        height: parent.height - y - Tokens.t(20)
        color: Reader.editing ? Colours.display : Colours.mantle
        border.width: 1
        border.color: Reader.editing ? Colours.displayEdge : Colours.edge

        // a rule down the page's edge in the lamp's colour
        Rectangle {
            width: Tokens.t(2)
            height: parent.height
            color: root.lamp
            opacity: 0.7
        }
        CornerTicks {
            atTop: true
            color: Reader.editing ? Colours.displayEdge : Colours.edgeStrong
        }

        Txt {
            anchors.centerIn: parent
            width: parent.width - Tokens.t(40)
            // (not in the moment between a file asked for and read)
            visible: Reader.path === "" || (Reader.read && !Reader.editing && Reader.draft === "")
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: Reader.path === "" ? "NO DOCUMENT LOADED\nType a path above, or open a .md file with DOCUMENT CONTROL from Fuel handling" : Reader.fault !== "" ? "NOT READ\n" + Reader.fault : Reader.missing ? "NO SUCH FILE YET\nEDIT (Ctrl+E) to write it, SAVE (Ctrl+S) to make it" : "AN EMPTY FILE\nEDIT (Ctrl+E) to write in it"
            label: true
            color: Colours.engraving
            font.pixelSize: Tokens.font.small
        }

        // read: the file laid out
        Flickable {
            id: reading

            Coast {
                target: reading
            }

            anchors.fill: parent
            anchors.margins: 1
            visible: Reader.path !== "" && !Reader.editing
            clip: true
            contentWidth: width
            contentHeight: md.height + Tokens.t(40)
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: T.ScrollBar {
                width: Tokens.t(6)
                // (no bar down a page that is all on show)
                visible: size < 1
                contentItem: Rectangle {
                    color: Colours.edgeStrong
                }
            }

            Markdown {
                id: md

                objectName: "readerPage"
                x: Tokens.t(24)
                y: Tokens.t(20)
                width: reading.width - Tokens.t(48)
                // (what was typed, saved or not; nothing while unseen)
                text: reading.visible ? Reader.draft : ""
                // (the user's own file: its HTML is taken, and its pictures
                // drawn from beside it)
                html: true
                folder: Reader.path.slice(0, Reader.path.lastIndexOf("/"))
                face: Tokens.font.mono
                px: Tokens.font.body
                scroller: reading
                // (into the draft, as typing would be: SAVE writes it)
                keeps: true
                onTicked: (box, on) => {
                    Reader.draft = MarkdownTasks.toggled(Reader.draft, box, on, true);
                    root.forceActiveFocus();
                }
                onTapped: words => {
                    if (words.selectedText === "")
                        root.forceActiveFocus();
                }
            }
        }

        // edit: the file's plain text, on the glass
        Flickable {
            id: editing

            Coast {
                target: editing
            }

            anchors.fill: parent
            anchors.margins: 1
            visible: Reader.editing
            clip: true
            contentWidth: width
            contentHeight: box.height + Tokens.t(32)
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: T.ScrollBar {
                width: Tokens.t(6)
                // (no bar down a page that is all on show)
                visible: size < 1
                contentItem: Rectangle {
                    color: Colours.displayEdge
                }
            }

            function follow(r: rect): void {
                const top = box.y + r.y;
                if (top < contentY)
                    contentY = top;
                else if (top + r.height > contentY + height)
                    contentY = top + r.height - height;
            }

            TextEdit {
                id: box

                objectName: "readerBox"

                Keys.forwardTo: [boxVim]

                VimField {
                    id: boxVim

                    px: n => Tokens.t(n)
                }

                x: Tokens.t(16)
                y: Tokens.t(16)
                width: editing.width - Tokens.t(32)
                height: Math.max(implicitHeight, editing.height - Tokens.t(32))
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                color: Zoom.ink(box, Colours.displayText)
                selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
                selectedTextColor: Colours.displayText
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.body
                renderType: Zoom.renderType(box)
                selectByMouse: true
                persistentSelection: true
                // The box holds the draft while it is on show: filled as
                // edit mode comes on (and in a new window that opens in
                // it), and again when the draft changes under it (the
                // file read anew, REVERT). A fill is not typing: only
                // what you type goes back to the draft.
                property bool filling: false
                function fill(): void {
                    if (!Reader.editing || text === Reader.draft)
                        return;
                    filling = true;
                    text = Reader.draft;
                    filling = false;
                }

                onCursorRectangleChanged: editing.follow(cursorRectangle)
                onTextChanged: if (Reader.editing && !filling && text !== Reader.draft)
                    Reader.draft = text
                Keys.onPressed: event => root.keyed(event)
                Component.onCompleted: fill()

                Connections {
                    target: Reader

                    function onEditingChanged(): void {
                        box.fill();
                    }
                    function onDraftChanged(): void {
                        box.fill();
                    }
                }
            }
        }
    }
}
