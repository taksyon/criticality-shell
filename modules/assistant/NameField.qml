// modules/assistant/NameField.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The field a Claude Code tab is named in, over its name on a row (Sheet,
// SideTab): it has the keyboard as it comes, all of the name selected.
// Enter gives `named`, Escape `givenUp`.
Rectangle {
    id: box

    // the name it starts with
    property string from: ""
    signal named(string name)
    signal givenUp

    color: Colours.display
    border.width: 1
    border.color: Colours.peach

    // (a press on its edge stays in it: under it the row's own click picks
    // the tab)
    MouseArea {
        anchors.fill: parent
        onPressed: mouse => {
            field.forceActiveFocus();
            field.cursorPosition = mouse.x < field.x ? 0 : field.length;
        }
    }
    TextInput {
        id: field

        objectName: "sheetNameField"

        Keys.forwardTo: [fieldVim]

        VimField {
            id: fieldVim
        }

        anchors.fill: parent
        anchors.leftMargin: Tokens.s(4)
        anchors.rightMargin: Tokens.s(4)
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        maximumLength: Assistant.labelLength
        color: Colours.displayText
        selectionColor: Colours.peach
        selectedTextColor: Colours.crust
        selectByMouse: true
        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.small
        renderType: Zoom.renderType(field)
        Component.onCompleted: {
            text = box.from;
            forceActiveFocus();
            selectAll();
        }
        onAccepted: box.named(text)
        Keys.onEscapePressed: box.givenUp()
    }
}
