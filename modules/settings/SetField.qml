// modules/settings/SetField.qml
import QtQuick
import QtQuick.Templates as T
import qs.config
import qs.services
import qs.components

// A text field. `value` is what it holds when nobody is typing; `picked`
// is sent when the typing is done (Enter, or the field left).
T.TextField {
    id: root

    Keys.forwardTo: [fieldVim]

    VimField {
        id: fieldVim
        px: n => Tokens.t(n)
    }

    TextScroll {}

    property string value: ""
    property string hint: ""
    // a field to type into, not one that shows a setting: nothing is
    // pending in it
    property bool scratch: false
    // its Vim keys, for a user of it with a word to say in them (reset())
    property alias vim: fieldVim
    signal picked(string text)

    function sync(): void {
        if (!scratch && text !== value)
            text = value;
    }
    onValueChanged: sync()
    Component.onCompleted: sync()
    onEditingFinished: if (!scratch && text !== value)
        picked(text)
    Keys.onEscapePressed: event => {
        if (!scratch && text !== value)
            sync();
        else
            event.accepted = false;
    }

    implicitHeight: Tokens.t(26)
    implicitWidth: Tokens.t(220)
    leftPadding: Tokens.t(8)
    rightPadding: Tokens.t(8)
    color: enabled ? Colours.displayText : Colours.displayLabel
    selectionColor: Colours.coolant
    selectedTextColor: Colours.crust
    selectByMouse: true
    verticalAlignment: TextInput.AlignVCenter
    font.family: Tokens.font.mono
    font.pixelSize: Tokens.font.small
    renderType: Zoom.renderType(root)
    clip: true

    Txt {
        x: root.leftPadding
        width: root.width - root.leftPadding - root.rightPadding
        anchors.verticalCenter: parent.verticalCenter
        visible: root.text === "" && !root.preeditText
        text: root.hint
        color: Colours.displayLabel
        font.pixelSize: Tokens.font.small
        font.italic: true
        elide: Text.ElideRight
    }

    background: Rectangle {
        color: Colours.display
        border.width: 1
        border.color: root.activeFocus ? Colours.coolant : root.hovered ? Colours.edgeStrong : Colours.displayEdge

        // typed but not yet set
        Rectangle {
            visible: !root.scratch && root.text !== root.value
            anchors.right: parent.right
            width: 2
            height: parent.height
            color: Colours.hazard
        }
        FocusRing {
            on: root.activeFocus
        }
    }
}
