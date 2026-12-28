// modules/tools/HashWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The checksum window: the MD5, SHA-1, SHA-256 and SHA-512 sums of a text
// typed or pasted here, or of a file (its path typed, or the file dropped
// on the window), each with a COPY key, and a line for the sum it should
// have: the lamp beside it names the one it matches. The sums themselves
// are Instruments' (sumText, sumFile).
AppWindow {
    id: win

    readonly property bool onFile: Instruments.hashMode === "file"
    readonly property bool have: Object.keys(Instruments.hashSums).length > 0
    readonly property string match: (Instruments.hashSums, Instruments.sumMatch(expected.text))

    title: "Checksum"
    shapePlate: panel.plate
    implicitWidth: Tokens.s(640)
    implicitHeight: Tokens.s(620)
    minimumSize: Qt.size(Tokens.s(420), Tokens.s(420))

    onClosed: Instruments.closeHash()
    Component.onCompleted: {
        pathLine.text = Instruments.hashPath;
        textBox.text = Instruments.hashText;
    }

    function setMode(mode: string): void {
        if (mode === "file")
            Instruments.sumFile(pathLine.text);
        else
            Instruments.sumText(textBox.text);
        (mode === "file" ? pathLine : textBox).forceActiveFocus();
    }

    // sums asked for from outside (IPC, a drop) show in the fields
    Connections {
        target: Instruments

        function onHashPathChanged(): void {
            if (pathLine.text !== Instruments.hashPath)
                pathLine.text = Instruments.hashPath;
        }
        function onHashTextChanged(): void {
            if (textBox.text !== Instruments.hashText)
                textBox.text = Instruments.hashText;
        }
    }

    // typing is summed once it has stopped a moment
    Timer {
        id: later

        interval: 300
        onTriggered: win.onFile ? Instruments.sumFile(pathLine.text) : Instruments.sumText(textBox.text)
    }

    component Field: Rectangle {
        color: Colours.crust
        border.color: Colours.edge
        clip: true
    }

    Item {
        anchors.fill: parent
        focus: true

        Panel {
            id: panel

            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: "CHECKSUM"
            tag: Instruments.hashBusy ? "SUMMING" : win.onFile ? "OF A FILE" : "OF A TEXT"
            accent: Colours.coolant

            Column {
                id: col

                width: parent.width
                spacing: Tokens.s(10)

                Row {
                    spacing: Tokens.s(8)

                    Key {
                        objectName: "hashTextKey"
                        width: Tokens.s(96)
                        text: "TEXT"
                        latch: true
                        lit: !win.onFile
                        lamp: Colours.coolant
                        onClicked: win.setMode("text")
                    }
                    Key {
                        objectName: "hashFileKey"
                        width: Tokens.s(96)
                        text: "FILE"
                        latch: true
                        lit: win.onFile
                        lamp: Colours.coolant
                        onClicked: win.setMode("file")
                    }
                    Key {
                        visible: !win.onFile
                        width: Tokens.s(96)
                        text: "PASTE"
                        onClicked: {
                            textBox.selectAll();
                            textBox.paste();
                        }
                    }
                    Key {
                        objectName: "hashBrowse"
                        visible: win.onFile
                        width: Tokens.s(110)
                        text: "BROWSE"
                        onClicked: FilePicker.ask({
                            caller: "checksum",
                            owner: win,
                            title: "Checksum of a file",
                            path: Instruments.hashPath
                        }, answer => {
                            if (answer.ok)
                                Instruments.sumFile(answer.path);
                        })
                    }
                }

                // the text
                Field {
                    visible: !win.onFile
                    width: parent.width
                    height: Tokens.s(120)

                    TextReach {
                        field: textBox
                    }
                    Flickable {
                        id: textFlick

                        Coast {
                            target: textFlick
                        }

                        anchors.fill: parent
                        anchors.margins: Tokens.s(8)
                        contentHeight: textBox.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        TextEdit {
                            id: textBox

                            objectName: "hashText"

                            Keys.forwardTo: [textBoxVim]

                            VimField {
                                id: textBoxVim
                            }

                            width: parent.width
                            height: Math.max(implicitHeight, textFlick.height)
                            focus: true
                            selectByMouse: true
                            wrapMode: TextEdit.WrapAnywhere
                            textFormat: TextEdit.PlainText
                            color: Colours.text
                            selectionColor: Colours.coolant
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                            onTextChanged: if (!win.onFile && text !== Instruments.hashText)
                                later.restart()
                        }
                    }

                    Txt {
                        visible: textBox.text === ""
                        x: Tokens.s(8)
                        y: Tokens.s(8)
                        text: "TYPE OR PASTE A TEXT · OR DROP A FILE HERE"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.small
                    }
                }

                // the file's path
                Field {
                    visible: win.onFile
                    width: parent.width
                    height: pathLine.implicitHeight + Tokens.s(16)

                    TextReach {
                        field: pathLine
                    }
                    TextInput {
                        id: pathLine
                        TextScroll {}

                        objectName: "hashPath"

                        Keys.forwardTo: [pathLineVim]

                        VimField {
                            id: pathLineVim
                        }

                        anchors.fill: parent
                        anchors.margins: Tokens.s(8)
                        clip: true
                        selectByMouse: true
                        color: Colours.text
                        selectionColor: Colours.coolant
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.body
                        onTextEdited: later.restart()
                        onAccepted: {
                            later.stop();
                            Instruments.sumFile(text);
                        }
                    }

                    Txt {
                        visible: pathLine.text === ""
                        x: Tokens.s(8)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "A FILE'S PATH · OR DROP THE FILE HERE"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.small
                    }
                }

                Txt {
                    visible: text !== ""
                    text: Instruments.hashBusy ? "SUMMING…" : Instruments.hashNote
                    label: true
                    color: Instruments.hashBusy ? Colours.label : Colours.hazard
                    font.pixelSize: Tokens.font.small
                }

                // the sums
                Repeater {
                    model: Instruments.hashKinds

                    Item {
                        id: line

                        required property var modelData
                        readonly property string sum: Instruments.hashSums[modelData[0]] ?? ""
                        readonly property bool matched: win.match === modelData[1]

                        width: col.width
                        height: Math.max(copyKey.height, sumText.implicitHeight + Tokens.s(12))

                        Txt {
                            id: kind

                            width: Tokens.s(100)
                            anchors.verticalCenter: parent.verticalCenter
                            text: line.modelData[1]
                            label: true
                            color: line.matched ? Colours.uranium : Colours.label
                            font.pixelSize: Tokens.font.small
                        }

                        Field {
                            anchors.left: kind.right
                            anchors.right: copyKey.left
                            anchors.rightMargin: Tokens.s(8)
                            height: parent.height
                            border.color: line.matched ? Colours.uranium : Colours.edge

                            TextEdit {
                                id: sumText

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.margins: Tokens.s(8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: line.sum || "—"
                                readOnly: true
                                selectByMouse: true
                                wrapMode: TextEdit.WrapAnywhere
                                color: line.sum ? Colours.text : Colours.engraving
                                selectionColor: Colours.coolant
                                font.family: Tokens.font.mono
                                font.pixelSize: Tokens.font.small
                            }
                        }

                        Key {
                            id: copyKey

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: Tokens.s(76)
                            text: "COPY"
                            enabled: line.sum !== ""
                            onClicked: Instruments.copy(line.sum)
                        }
                    }
                }

                // the sum it should have
                Item {
                    width: parent.width
                    height: expected.implicitHeight + Tokens.s(16)

                    Txt {
                        id: wantLabel

                        width: Tokens.s(100)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "EXPECT"
                        label: true
                        color: Colours.label
                        font.pixelSize: Tokens.font.small
                    }

                    Field {
                        anchors.left: wantLabel.right
                        anchors.right: verdict.left
                        anchors.rightMargin: Tokens.s(8)
                        height: parent.height

                        TextReach {
                            field: expected
                        }
                        TextInput {
                            id: expected
                            TextScroll {}

                            objectName: "hashExpected"

                            Keys.forwardTo: [expectedVim]

                            VimField {
                                id: expectedVim
                            }

                            anchors.fill: parent
                            anchors.margins: Tokens.s(8)
                            clip: true
                            selectByMouse: true
                            color: Colours.text
                            selectionColor: Colours.coolant
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.small
                        }

                        Txt {
                            visible: expected.text === ""
                            x: Tokens.s(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "PASTE THE SUM IT SHOULD HAVE"
                            label: true
                            color: Colours.engraving
                            font.pixelSize: Tokens.font.small
                        }
                    }

                    Txt {
                        id: verdict

                        objectName: "hashVerdict"
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.s(150)
                        horizontalAlignment: Text.AlignRight
                        text: expected.text.trim() === "" || !win.have ? "" : win.match !== "" ? "MATCHES " + win.match : "NO MATCH"
                        label: true
                        color: win.match !== "" ? Colours.uranium : Colours.red
                        font.pixelSize: Tokens.font.small
                    }
                }

                Row {
                    anchors.right: parent.right
                    spacing: Tokens.s(8)

                    Key {
                        width: Tokens.s(96)
                        text: "CLOSE"
                        onClicked: Instruments.closeHash()
                    }
                }
            }
        }

        // a file let go on the window is the one summed
        DropArea {
            anchors.fill: parent
            onDropped: drop => {
                const url = (drop.urls ?? []).map(u => String(u)).find(u => u.startsWith("file://"));
                if (url) {
                    drop.accept();
                    Instruments.sumFile(url);
                } else if (drop.hasText) {
                    drop.accept();
                    Instruments.sumText(drop.text);
                }
            }
        }
    }
}
