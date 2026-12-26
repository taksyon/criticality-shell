// services/FilePick.qml
import QtQuick

// One request to the file picker (services/FilePicker.qml makes it from
// what ask() was given, and modules/picker/PickerWindow.qml shows it). It is
// answered once, whatever happens: what comes after the first take() or
// cancel() does nothing.
QtObject {
    id: root

    required property int ticket
    // its window's among those out: the lowest free as it was asked for
    property int number: 1
    // who asks ("darkroom", "portal:org.gimp.GIMP"): the last folder is
    // remembered by it
    property string caller: ""
    // "open" one file | "many" files | "folder" | "save"
    property string mode: "open"
    property string title: ""
    // what the key that takes it says
    property string accept: ""
    // a line under the title: which app is asking, or what for
    property string about: ""
    // where it opens, and the file the cursor is on there
    property string folder: ""
    property string cursor: ""
    // save: the name in the field at first, and the ending a name typed
    // without one is given (".png"); `forced`, the ending it gets whatever
    // it was typed with (the writer writes nothing else). A file picked in
    // the list keeps its own name
    property string name: ""
    property string ending: ""
    property bool forced: false
    // folder and many: take several folders
    property bool many: mode === "many"
    // [{ name, kinds: ["*.png", "image/*"] }], and the one in force
    property var filters: []
    property int filter: 0
    // more to answer with it, as the file chooser portal has them:
    // [{ id, label, options: [[id, label]], value }], no options for a switch
    // ("true" or "false")
    property var choices: []

    // the asker: gone (a window shut, a row of a list thrown away), nobody
    // waits for the answer, and the request is cancelled. (A property of
    // an object's type goes back to null by itself as the object goes.)
    property QtObject owner: null
    property bool owned: false
    onOwnerChanged: if (owned && !owner)
        cancel()

    property bool settled: false
    signal answered(var answer)

    // the paths picked; `replace`, the user said yes to the file there
    function take(paths: var, replace: bool, chosen: var): void {
        settle({
            ok: true,
            path: paths[0] ?? "",
            paths: paths,
            replace: replace,
            filter: filters[filter] ?? null,
            choices: chosen ?? []
        });
    }
    function cancel(): void {
        settle({
            ok: false,
            path: "",
            paths: [],
            replace: false,
            filter: null,
            choices: []
        });
    }
    function settle(answer: var): void {
        if (settled)
            return;
        settled = true;
        answered(answer);
    }
}
