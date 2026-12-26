// modules/assistant/FileSheet.qml
import QtQuick
import qs.services

// The files to attach to the next message to Claude, folder by folder, with
// the file picker's own window at the top: a list in the conversation's
// place (PaneSheets), or a page of the low pane's menu (LowMenu).
Sheet {
    id: fileSheet

    readonly property var choices: [
        {
            label: "FILE PICKER…",
            icon: "folder_open",
            picker: true
        }
    ].concat(fileSheet.pane.browseDir === "/" ? [] : [
        {
            label: "..",
            icon: "arrow_upward",
            up: true
        }
    ], fileSheet.pane.browseList.map(n => ({
                label: n.replace(/\/$/, ""),
                icon: n.endsWith("/") ? "folder" : "draft",
                dir: n.endsWith("/")
            })))

    title: "ATTACH · " + fileSheet.pane.browseDir.replace(Assistant.home, "~")
    items: fileSheet.choices
    onPicked: index => {
        const it = fileSheet.choices[index];
        const dir = fileSheet.pane.browseDir;
        if (it.picker) {
            fileSheet.pane.askFiles();
        } else if (it.up) {
            fileSheet.pane.browse(dir.replace(/\/[^\/]*$/, "") || "/");
        } else if (it.dir) {
            fileSheet.pane.browse((dir === "/" ? "" : dir) + "/" + it.label);
        } else {
            fileSheet.pane.talk.attach((dir === "/" ? "" : dir) + "/" + it.label);
            fileSheet.pane.shutKeys();
        }
    }
}
