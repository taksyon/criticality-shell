// modules/settings/BrowseKey.qml
import QtQuick
import qs.config
import qs.services

// A key beside a field that takes a path: it asks the file picker
// (services/FilePicker.qml) instead. `want` is what it asks for, read as it
// is pressed; the key itself is the asker, so a request goes with it. `got`
// is sent with the answer, never for a cancel.
SetButton {
    id: root

    property var want: ({})
    signal got(var answer)

    glyph: "folder_open"
    implicitWidth: Tokens.t(34)
    tip: want.mode === "folder" ? "Pick the folder" : "Pick the file"
    onClicked: FilePicker.ask(Object.assign({
        owner: root
    }, want), answer => {
        if (answer.ok)
            root.got(answer);
    })
}
