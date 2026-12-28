// modules/assistant/NameField.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The field a Claude Code tab is named in, over its name on a row (Sheet,
// SideTab): it has the keyboard as it comes, all of the name selected.
// Enter gives `named`, Escape `givenUp`. Made again over a name half typed
// (`typed`), it goes on from there.
Rectangle {
    id: box

    // the name it starts with
    property string from: ""
    // what was typed of the new one before, or null
    property var typed: null
    // whether it takes the keyboard as it comes
    property bool takes: true
    property bool up: false
    // what is in it, as it comes and at each change
    signal kept(string text)
    signal named(string name)
    signal givenUp

    color: Colours.display
    border.width: 1
    border.color: Colours.peach

    // (a press on its edge stays in it: under it the row's own click picks
    // the tab)
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onPressed: mouse => {
            field.forceActiveFocus();
            field.cursorPosition = mouse.x < field.x ? 0 : field.length;
        }
    }
    TextInput {
        id: field
        TextScroll {}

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
            text = box.typed ?? box.from;
            if (box.takes)
                forceActiveFocus();
            if (text === box.from)
                selectAll();
            box.up = true;
            box.kept(text);
        }
        onTextChanged: if (box.up)
            box.kept(text)
        onAccepted: box.named(text)
        Keys.onEscapePressed: box.givenUp()
    }
}
