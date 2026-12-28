// modules/tools/ScratchWindow.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// The scratch pad: a text turned to or from base64 and URL encoding, or a
// piece of JSON laid out or packed (Instruments.convert). What goes in is
// typed or pasted above, a key turns it, and what comes out is below, to
// copy or to send back up for another turn.
AppWindow {
    id: win

    property string note: ""
    property string did: ""

    title: "Scratch pad"
    shapePlate: panel.plate
    implicitWidth: Tokens.s(680)
    implicitHeight: Tokens.s(640)
    minimumSize: Qt.size(Tokens.s(460), Tokens.s(420))

    onClosed: Instruments.scratchOpen = false

    function turn(op: string): void {
        const r = Instruments.convert(op, input.text);
        note = r.error;
        did = r.error === "" ? op : "";
        if (r.error === "")
            output.text = r.text;
        else
            Sounds.play("toast-error");
    }

    component Field: Rectangle {
        color: Colours.crust
        border.color: Colours.edge
        clip: true
    }
    component Legend: Txt {
        label: true
        color: Colours.label
        font.pixelSize: Tokens.font.tiny
        font.letterSpacing: Tokens.font.tracking
    }

    Item {
        anchors.fill: parent
        focus: true

        Panel {
            id: panel

            anchors.fill: parent
            anchors.margins: Tokens.s(10)
            title: "SCRATCH PAD"
            tag: "BASE64 · URL · JSON"
            accent: Colours.peach

            Column {
                id: col

                readonly property real boxHeight: Math.max(Tokens.s(80), (win.stageHeight - Tokens.s(280) - ops.height) / 2)

                width: parent.width
                spacing: Tokens.s(8)

                Legend {
                    text: "IN · " + input.length + " CHARS"
                }
                Field {
                    width: parent.width
                    height: col.boxHeight

                    TextReach {
                        field: input
                    }
                    Flickable {
                        id: inFlick

                        Coast {
                            target: inFlick
                        }

                        anchors.fill: parent
                        anchors.margins: Tokens.s(8)
                        contentHeight: input.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        TextEdit {
                            id: input

                            objectName: "scratchIn"

                            Keys.forwardTo: [inputVim]

                            VimField {
                                id: inputVim
                            }

                            width: parent.width
                            height: Math.max(implicitHeight, inFlick.height)
                            focus: true
                            selectByMouse: true
                            wrapMode: TextEdit.WrapAnywhere
                            textFormat: TextEdit.PlainText
                            color: Colours.text
                            selectionColor: Colours.coolant
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                        }
                    }
                    Txt {
                        visible: input.text === ""
                        x: Tokens.s(8)
                        y: Tokens.s(8)
                        text: "TYPE OR PASTE A TEXT, THEN PRESS A KEY BELOW"
                        label: true
                        color: Colours.engraving
                        font.pixelSize: Tokens.font.small
                    }
                }

                // the turns; onto a second line when the window is narrow
                Flow {
                    id: ops

                    width: parent.width
                    spacing: Tokens.s(8)

                    Repeater {
                        model: Instruments.scratchOps

                        Key {
                            required property var modelData

                            objectName: "scratch-" + modelData[0]
                            width: Tokens.s(132)
                            text: modelData[1]
                            lit: win.did === modelData[0]
                            lamp: Colours.peach
                            enabled: input.text !== ""
                            onClicked: win.turn(modelData[0])
                        }
                    }
                }

                Legend {
                    text: win.note !== "" ? win.note : "OUT · " + output.length + " CHARS"
                    color: win.note !== "" ? Colours.red : Colours.label
                    width: parent.width
                    elide: Text.ElideRight
                }
                Field {
                    width: parent.width
                    height: col.boxHeight

                    Flickable {
                        id: outFlick

                        Coast {
                            target: outFlick
                        }

                        anchors.fill: parent
                        anchors.margins: Tokens.s(8)
                        contentHeight: output.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        TextEdit {
                            id: output

                            objectName: "scratchOut"
                            width: parent.width
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.WrapAnywhere
                            textFormat: TextEdit.PlainText
                            color: Colours.text
                            selectionColor: Colours.coolant
                            font.family: Tokens.font.mono
                            font.pixelSize: Tokens.font.body
                        }
                    }
                }

                Row {
                    anchors.right: parent.right
                    spacing: Tokens.s(8)

                    Key {
                        width: Tokens.s(96)
                        text: "PASTE"
                        onClicked: {
                            input.selectAll();
                            input.paste();
                            input.forceActiveFocus();
                        }
                    }
                    Key {
                        width: Tokens.s(96)
                        text: "CLEAR"
                        onClicked: {
                            input.text = output.text = win.note = win.did = "";
                            input.forceActiveFocus();
                        }
                    }
                    // what came out goes back in, for another turn
                    Key {
                        objectName: "scratchAgain"
                        width: Tokens.s(120)
                        text: "OUT TO IN"
                        enabled: output.text !== ""
                        onClicked: {
                            input.text = output.text;
                            output.text = win.did = "";
                            input.forceActiveFocus();
                        }
                    }
                    Key {
                        width: Tokens.s(96)
                        text: "COPY"
                        enabled: output.text !== ""
                        onClicked: Instruments.copy(output.text)
                    }
                    Key {
                        width: Tokens.s(96)
                        text: "CLOSE"
                        onClicked: Instruments.scratchOpen = false
                    }
                }
            }
        }
    }
}
