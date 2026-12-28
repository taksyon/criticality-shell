// modules/assistant/AttachmentChips.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// What goes with the next message to Claude: a chip for each attachment,
// its name to be typed over, and a key to leave it out.
Flow {
    id: chips

    required property PaneState pane

    width: parent.width
    spacing: Tokens.s(6)
    visible: chips.pane.talk.attachments.length > 0

    Repeater {
        model: chips.pane.talk.attachments

        Rectangle {
            id: chip

            required property var modelData
            required property int index

            width: Math.min(parent.width, chipRow.width + Tokens.s(14))
            height: Tokens.s(24)
            color: Colours.alpha(Colours.peach, 0.1)
            border.width: 1
            border.color: Colours.alpha(Colours.peach, 0.5)

            Row {
                id: chipRow

                x: Tokens.s(7)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s(6)

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: chip.modelData.kind === "image" ? "image" : chip.modelData.kind === "pdf" ? "picture_as_pdf" : "draft"
                    size: 12
                    color: Colours.peach
                }
                // its name; a click on it and it is typed over
                // (Enter, or a click elsewhere, keeps the new
                // one; Escape the old): what Claude is told the
                // file is called
                Item {
                    id: chipName

                    objectName: "chipName"
                    property bool editing: false

                    function begin(): void {
                        nameEdit.text = chip.modelData.name;
                        editing = true;
                        nameEdit.forceActiveFocus();
                        // (the name, not its ending)
                        const dot = nameEdit.text.lastIndexOf(".");
                        nameEdit.select(0, dot > 0 ? dot : nameEdit.length);
                    }
                    // (the attachments are made anew by a new
                    // name, and this chip with them: last thing)
                    function done(keep: bool, back: bool): void {
                        if (!editing)
                            return;
                        editing = false;
                        if (back)
                            chips.pane.engage();
                        if (keep)
                            chips.pane.talk.rename(chip.index, nameEdit.text);
                    }

                    anchors.verticalCenter: parent.verticalCenter
                    width: editing ? Tokens.s(200) : nameShown.width
                    height: nameShown.implicitHeight

                    Txt {
                        id: nameShown

                        visible: !chipName.editing
                        width: Math.min(implicitWidth, Tokens.s(200))
                        elide: Text.ElideMiddle
                        text: chip.modelData.name
                        color: nameArea.containsMouse ? Colours.bright : Colours.text
                        font.pixelSize: Tokens.font.tiny
                    }
                    MouseArea {
                        id: nameArea

                        anchors.fill: parent
                        anchors.margins: -Tokens.s(4)
                        enabled: !chipName.editing
                        hoverEnabled: true
                        cursorShape: Qt.IBeamCursor
                        onClicked: {
                            Sounds.play("tick");
                            chipName.begin();
                        }
                    }
                    TextInput {
                        id: nameEdit
                        TextScroll {}

                        Keys.forwardTo: [nameEditVim]

                        VimField {
                            id: nameEditVim
                        }

                        visible: chipName.editing
                        anchors.fill: parent
                        clip: true
                        verticalAlignment: TextInput.AlignVCenter
                        color: Colours.bright
                        selectionColor: Colours.alpha(Colours.peach, 0.4)
                        selectedTextColor: Colours.bright
                        font.family: Tokens.font.mono
                        font.pixelSize: Tokens.font.tiny
                        font.weight: Font.Medium
                        renderType: Zoom.renderType(nameEdit)
                        selectByMouse: true
                        maximumLength: 120
                        onAccepted: chipName.done(true, true)
                        Keys.onEscapePressed: chipName.done(false, true)
                        // (`focus`, not `activeFocus`: the keys
                        // gone to something else on the pane,
                        // not the whole surface without them
                        // for a moment)
                        onFocusChanged: if (!focus)
                            chipName.done(true, false)
                    }
                    Connections {
                        target: chips.pane

                        function onShownChanged(): void {
                            if (!chips.pane.shown)
                                chipName.done(true, false);
                        }
                    }
                }
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "close"
                    size: 12
                    color: chipShut.containsMouse ? Colours.accent : Colours.label

                    MouseArea {
                        id: chipShut

                        anchors.fill: parent
                        anchors.margins: -Tokens.s(5)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sounds.play("dismiss");
                            chips.pane.talk.detach(chip.index);
                            chips.pane.engage();
                        }
                    }
                }
            }
        }
    }
}
