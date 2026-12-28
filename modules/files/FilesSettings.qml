// modules/files/FilesSettings.qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.modules.settings

// The file manager's own settings (Settings… in its EDIT menu, Ctrl+comma):
// every `files.` key the settings window has, with that window's controls
// (FieldRow), its words (Schema) and its hand on shell.json (Store), so a
// change is written at once and the two never differ. Ctrl+Z takes one
// back. Made as it opens and gone as it shuts.
FilesSheet {
    id: root

    // what a row asks of the window it is in
    property string pointKey: ""
    property string focusKey: ""
    property string flashKey: ""
    readonly property var fonts: Qt.fontFamilies()
    function hint(item: Item, fd: var, hover: var): void {
        if (item) {
            tip.want = false;
            tip.fd = fd;
            tip.source = hover;
            tip.parent = item;
            tip.text = fd.tip + "\n" + fd.k;
            tip.want = true;
        } else if (tip.fd === fd)
            tip.want = false;
    }
    function menu(fd: var, item: Item, x: real, y: real): void {
        tip.want = false;
        rowMenu.fd = fd;
        rowMenu.popup(item, x, y);
    }

    // the groups of the schema with a files. key in them, and only those
    readonly property var groups: plan.sections.reduce((all, s) => all.concat(...s.pages.map(p => p.groups ?? [])), []).map(g => ({
                title: g.title,
                fields: g.fields.filter(fd => fd.k.startsWith("files."))
            })).filter(g => g.fields.length > 0)

    objectName: "filesSettings"
    title: "SETTINGS"
    about: book.broken !== "" ? "shell.json can't be read: " + book.broken : book.readOnly ? "shell.json can't be written here: these are only to read" : "A change is live, and kept in shell.json, at once."
    Keys.onPressed: event => {
        const ctrl = event.modifiers & Qt.ControlModifier;
        if (ctrl && event.key === Qt.Key_Z) {
            if (event.modifiers & Qt.ShiftModifier)
                book.redo();
            else
                book.undo();
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_Comma) {
            closed();
            event.accepted = true;
        }
    }

    Schema {
        id: plan
    }
    Store {
        id: book

        visible: false
        schema: plan
    }
    SetTip {
        id: tip

        property var fd: null
    }
    SetMenu {
        id: rowMenu

        property var fd: null
        readonly property bool hosted: !!fd && book.hosted(fd.k)

        T.Action {
            text: "Reset to default"
            enabled: !!rowMenu.fd && !book.isDefault(rowMenu.fd.k) && !book.readOnly
            onTriggered: book.reset(rowMenu.fd.k)
        }
        T.Action {
            text: rowMenu.hosted ? "Back to the shared value" : "Only on this machine (" + book.host + ")"
            enabled: !!rowMenu.fd && !book.readOnly && book.host !== ""
            onTriggered: rowMenu.hosted ? book.shared(rowMenu.fd.k) : book.hostOnly(rowMenu.fd.k)
        }
        SetMenuSeparator {}
        T.Action {
            text: "Copy key"
            onTriggered: Quickshell.clipboardText = rowMenu.fd.k
        }
    }

    Repeater {
        model: root.groups

        SetGroup {
            id: group

            required property var modelData

            width: parent.width
            title: modelData.title

            contentItem: Column {
                spacing: Tokens.t(6)

                Repeater {
                    model: group.modelData.fields

                    FieldRow {
                        required property var modelData

                        objectName: "setting " + modelData.k
                        width: parent.width
                        fd: modelData
                        store: book
                        ui: root
                    }
                }
            }
        }
    }
    SetButton {
        glyph: "tune"
        text: "ALL OF THE SHELL'S SETTINGS"
        onClicked: ShellState.showSettings("panels")
    }
}
