// modules/reader/ReaderPane.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// DOCUMENT CONTROL: a Markdown file, laid out as the assistant lays out
// its replies (components/Markdown.qml), under a header with the file's
// name and its keys. EDIT (Ctrl+E) swaps the page for the file's plain
// text on the display glass, to type in; SAVE (Ctrl+S) writes it back
// whole. The path line under the header opens another file (Enter).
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
        if (Reader.editing)
            box.forceActiveFocus();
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
                text: Reader.path === "" ? "NO FILE" : ["DOCUMENT CONTROL", Reader.editing ? "EDIT" : "READ", Reader.fault !== "" ? Reader.fault.toUpperCase() : Reader.dirty ? "UNSAVED" : "ON FILE"].join("  ·  ")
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
                objectName: "readerSave"
                enabled: Reader.path !== "" && (Reader.dirty || Reader.fault !== "")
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

        x: header.x
        y: header.y + header.height + Tokens.t(12)
        width: header.width
        value: Reader.path
        hint: "Path to a Markdown file (Enter opens it)"
        onPicked: t => Reader.show(t)
        Keys.onReturnPressed: Reader.show(text)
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
            visible: Reader.path === ""
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: "NO DOCUMENT LOADED\nType a path above, or open a .md file with DOCUMENT CONTROL from Fuel handling"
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
                text: reading.visible ? Reader.text : ""
                face: Tokens.font.mono
                px: Tokens.font.body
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
                x: Tokens.t(16)
                y: Tokens.t(16)
                width: editing.width - Tokens.t(32)
                height: Math.max(implicitHeight, editing.height - Tokens.t(32))
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                color: Colours.displayText
                selectionColor: Colours.alpha(Colours.displayCoolant, 0.35)
                selectedTextColor: Colours.displayText
                font.family: Tokens.font.mono
                font.pixelSize: Tokens.font.body
                renderType: TextEdit.NativeRendering
                selectByMouse: true
                persistentSelection: true
                onCursorRectangleChanged: editing.follow(cursorRectangle)
                onTextChanged: if (Reader.editing)
                    Reader.draft = text
                Keys.onPressed: event => root.keyed(event)

                Connections {
                    target: Reader

                    function onEditingChanged(): void {
                        if (Reader.editing)
                            box.text = Reader.draft;
                    }
                }
            }
        }
    }
}
