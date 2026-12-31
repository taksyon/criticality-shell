// modules/assistant/FileSheet.qml
import QtQuick
import qs.config
import qs.services
import qs.components

// The files to attach to the next message to Claude: a small file picker in
// the conversation's place (PaneSheets), or a page of the low pane's menu
// (LowMenu). The folder on show along its top, folders first with their
// icons, a click or Enter going into one and a file's attaching it
// (components/DirPick.qml); the file picker's own window is the row at the
// head. What holds it hands the keys on as it does a Sheet's: `current`,
// `step`, `enter`.
Item {
    id: fileSheet

    required property PaneState pane
    // in something that says its title and has the way out of it (the low
    // pane's menu): the picker alone
    property bool bare: false
    readonly property string title: "ATTACH FILES"
    property alias current: picker.current
    readonly property real fullHeight: picker.y + picker.fullHeight
    readonly property alias picker: picker

    function step(by: int): void {
        picker.step(by);
    }
    function enter(): void {
        picker.enter();
    }

    anchors.fill: parent
    onVisibleChanged: picker.current = -1

    Txt {
        visible: !fileSheet.bare
        width: shut.x - Tokens.s(8)
        height: shut.height
        text: fileSheet.title
        label: true
        color: Colours.peach
        font.pixelSize: Tokens.font.tiny
    }
    Key {
        id: shut

        visible: !fileSheet.bare
        anchors.right: parent.right
        width: Tokens.s(30)
        height: Tokens.s(26)
        cut: Tokens.s(4)
        strong: true
        icon: "close"
        tip: "Put away (Escape)"
        iconSize: 16
        onClicked: {
            fileSheet.pane.sheet = "";
            fileSheet.pane.engage();
        }
    }

    DirPick {
        id: picker

        objectName: "attachPicker"
        y: fileSheet.bare ? 0 : shut.height + Tokens.s(8)
        width: parent.width
        height: parent.height - y
        path: fileSheet.pane.browseDir || "/"
        extras: [
            {
                label: "FILE PICKER…",
                icon: "folder_open"
            }
        ]
        onExtra: fileSheet.pane.askFiles()
        onWent: path => fileSheet.pane.browse(path)
        onPicked: path => {
            fileSheet.pane.talk.attach(path);
            fileSheet.pane.shutKeys();
        }
    }
}
